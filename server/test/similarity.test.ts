import { afterEach, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import { buildApp } from "../src/app.js";
import { NewsStore } from "../src/db.js";
import { RateLimiter } from "../src/rateLimit.js";
import {
  findRepeat,
  PLOT_WINDOW,
  plotRepeatReason,
  recentPlots,
  stems,
  withPlot,
} from "../src/similarity.js";
import { DEVICE, EVENT_REQUEST, fakeClaude, json, sampleEventOutput } from "./helpers.js";

let app: FastifyInstance | undefined;
let store: NewsStore | undefined;
afterEach(async () => {
  await app?.close();
  store?.close();
  app = undefined;
  store = undefined;
});

describe("повторы по словам", () => {
  it("основы слов: окончания, ё, дефис, служебные слова", () => {
    expect([...stems("Облако гаснет к обеду")]).toEqual([...stems("облака гаснут в обед")]);
    expect(stems("ИИ и ядро ВОСХОД")).toEqual(new Set());
    expect(stems("Потоп в дата-центре").size).toBe(2);
    expect(stems("ёлка")).toEqual(stems("елки"));
  });

  it("ловит перефразированный заголовок, не трогает разные сюжеты", () => {
    // реальная пара из 30 карточек подряд одной партии
    const prev = ["провайдер облака забирает половину серверов", "Облако гаснет в обед"];
    expect(findRepeat({ title: "Облако гаснет к обеду", fingerprint: "профилактика хостинга и переезд серверов" }, prev)?.match).toBe(
      "Облако гаснет в обед",
    );
    expect(findRepeat({ title: "Кактус в совете директоров", fingerprint: "кактус наблюдатель на планерке" }, prev)).toBeNull();
    // одно общее слово — ещё не повтор
    expect(findRepeat({ title: "Потоп в дата-центре", fingerprint: "" }, ["Общий дата-центр"])).toBeNull();
  });
});

describe("сюжетные шаблоны", () => {
  it("шаблон — первое слово отпечатка; other и чужие слова не пишутся", () => {
    expect(withPlot("принтер просит отпуск", "objectalive")).toBe("objectalive принтер просит отпуск");
    expect(withPlot("что-то", "other")).toBe("что-то");
    expect(withPlot("что-то", "nonsense")).toBe("что-то");
    expect(withPlot("что-то", undefined)).toBe("что-то");
    expect(withPlot("contest contest выставка помощников", "contest")).toBe("contest выставка помощников");
    expect(withPlot("animal кот на клавиатуре", "other")).toBe("кот на клавиатуре");
  });

  it("недавние шаблоны — из последних отпечатков, по окну", () => {
    const fps = ["outage сбой облака", "старая тема без шаблона", "objectalive принтер в отпуске"];
    expect(recentPlots(fps)).toEqual(["objectalive", "outage"]);
    expect(plotRepeatReason("objectalive", fps)).toMatch(/уже был/);
    expect(plotRepeatReason("animal", fps)).toBeNull();
    expect(plotRepeatReason("other", fps)).toBeNull();
    // шаблон, ушедший за окно, снова можно
    const old = ["outage сбой", ...Array.from({ length: PLOT_WINDOW }, (_, i) => `animal кот ${i}`)];
    expect(plotRepeatReason("outage", old)).toBeNull();
  });
});

describe("POST /v1/event: повтор — одна попытка с подсказкой", () => {
  function makeApp(outputs: object[]) {
    const fake = fakeClaude((_p, call) => json(outputs[Math.min(call, outputs.length - 1)]));
    store = new NewsStore(":memory:");
    app = buildApp({
      claude: fake.claude,
      store,
      limiter: new RateLimiter({ perMinute: 100, perDay: 1000 }),
      timeoutMs: 12_000,
      model: "claude-opus-5-5",
      random: () => 0.9,
      logLevel: "silent",
    });
    return fake;
  }
  const post = (payload: object) => app!.inject({ method: "POST", url: "/v1/event", payload, headers: DEVICE });

  it("повтор шаблона: рассказчик пишет заново, в отпечатке новый шаблон", async () => {
    const fake = makeApp([
      sampleEventOutput({ title: "Скрепка просит выходной", fingerprint: "скрепка хочет выходной", plot: "objectalive" }),
      sampleEventOutput({ title: "Кот на клавиатуре", fingerprint: "кот печатает отчёт", plot: "animal" }),
    ]);
    const res = await post({ ...EVENT_REQUEST, fingerprints: ["objectalive принтер пишет записки про отпуск"] });
    expect(res.statusCode).toBe(200);
    expect(fake.calls).toHaveLength(2);
    expect(JSON.stringify(fake.calls[1]!.params.messages)).toContain("retry_reason");
    expect(res.json().title).toBe("Кот на клавиатуре");
    expect(res.json().fingerprint).toMatch(/^animal /);
  });

  it("повтор по словам: вторая попытка, если она уже не повтор", async () => {
    const fake = makeApp([
      sampleEventOutput({ title: "Облако гаснет к обеду", fingerprint: "срочный переезд серверов", plot: "other" }),
      sampleEventOutput({ title: "Парад самокатов", fingerprint: "парад самокатов в городке", plot: "festival" }),
    ]);
    const res = await post({ ...EVENT_REQUEST, recent_titles: ["Облако гаснет в обед"] });
    expect(fake.calls).toHaveLength(2);
    expect(res.json().title).toBe("Парад самокатов");
  });

  it("если и вторая попытка повтор — остаётся первая", async () => {
    const fake = makeApp([
      sampleEventOutput({ title: "Принтер снова в отпуске", fingerprint: "принтер отпуск", plot: "objectalive" }),
      sampleEventOutput({ title: "Тостер в отпуске", fingerprint: "тостер отпуск", plot: "objectalive" }),
    ]);
    const res = await post({ ...EVENT_REQUEST, fingerprints: ["objectalive принтер пишет записки про отпуск"] });
    expect(fake.calls).toHaveLength(2);
    expect(res.json().title).toBe("Принтер снова в отпуске");
  });

  it("новая тема — без повторной попытки", async () => {
    const fake = makeApp([sampleEventOutput({ plot: "animal" })]);
    const res = await post({ ...EVENT_REQUEST, fingerprints: ["outage сбой облака"] });
    expect(res.statusCode).toBe(200);
    expect(fake.calls).toHaveLength(1);
  });

  it("сцена личной истории «Связей» не проверяется на повтор", async () => {
    const fake = makeApp([sampleEventOutput({ plot: "objectalive" })]);
    await post({
      ...EVENT_REQUEST,
      kind_hint: "contact",
      focus: { name: "Савва", arc_scene: { step: 1, situation: "просьба" } },
      fingerprints: ["objectalive принтер в отпуске"],
    });
    expect(fake.calls).toHaveLength(1);
  });
});
