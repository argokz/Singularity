import type { FastifyInstance } from "fastify";
import { afterEach, describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { NewsStore } from "../src/db.js";
import { TASK_RECAP } from "../src/prompts.js";
import { RECAP_CAPTION_MAX } from "../src/story.js";
import { RateLimiter } from "../src/rateLimit.js";
import { DEVICE, type Responder, fakeClaude, json } from "./helpers.js";

let app: FastifyInstance | undefined;
let store: NewsStore | undefined;
afterEach(async () => {
  await app?.close();
  store?.close();
  app = undefined;
});

function makeApp(responder: Responder) {
  const fake = fakeClaude(responder);
  store = new NewsStore(":memory:");
  app = buildApp({
    claude: fake.claude,
    store,
    limiter: new RateLimiter({ perMinute: 100, perDay: 1000 }),
    timeoutMs: 12_000,
    model: "claude-sonnet-5-5",
    logLevel: "silent",
  });
  return { app, calls: fake.calls };
}

const today = () => new Date().toISOString().slice(0, 10);
const post = (a: FastifyInstance, url: string, payload: unknown, headers: Record<string, string> = DEVICE) =>
  a.inject({ method: "POST", url, payload: payload as object, headers });

describe("POST /v1/recap", () => {
  it("возвращает сюжет на сейчас и ровно три панели с допустимой картинкой", async () => {
    const { app, calls } = makeApp(() =>
      json({
        story_so_far: "Ирина ждёт отчёт. Соперник ОМЕГА копит обиду.",
        panels: [
          { art_key: "scene_garage", caption: "День 1", speaker: "Кира", line: "Носки с котиками — это маркетинг!" },
          { art_key: "scene_moon", caption: "День 7", speaker: "ОМЕГА", line: "Я ещё вернусь." },
          { art_key: "scene_office", caption: "Скоро", speaker: "ИИ", line: "Что-то назревает…" },
          { art_key: "scene_office", caption: "лишняя", speaker: "x", line: "y" },
        ],
      }),
    );
    const res = await post(app, "/v1/recap", {
      era: "garage",
      cycle: 2,
      story_so_far: "Начало.",
      recent_events: ["Кира: задание провалено"],
      art_keys: ["scene_garage", "scene_office"],
    });
    const body = res.json();
    expect(body.fallback).toBe(false);
    expect(body.panels).toHaveLength(3);
    expect(body.panels[1].art_key).toBe("scene_garage"); // неизвестная картинка заменена
    expect(calls[0]!.params.messages[0]!.content as string).toContain("Начало.");
  });

  it("подпись кадра не длиннее того, что клиент показывает целиком", async () => {
    const long = "Гараж в Шымкенте гудит: команда растёт, а соперники уже поглядывают на наш гараж и серверы ".repeat(2);
    const { app } = makeApp(() =>
      json({
        story_so_far: "Сюжет.",
        panels: [1, 2, 3].map(() => ({ art_key: "scene_garage", caption: long, speaker: "ИИ", line: "Реплика." })),
      }),
    );
    const res = await post(app, "/v1/recap", {
      era: "garage",
      cycle: 1,
      story_so_far: "",
      recent_events: ["событие"],
      art_keys: ["scene_garage"],
    });
    const body = res.json();
    expect(RECAP_CAPTION_MAX).toBe(90);
    for (const p of body.panels) expect(p.caption.length).toBeLessThanOrEqual(RECAP_CAPTION_MAX);
    // промпт просит короче потолка — с запасом на перенос строк
    expect(TASK_RECAP).toContain("caption: подпись рассказчика вверху панели, до 70 символов");
  });
});

describe("POST /v1/hub", () => {
  it("оставляет только реплики постоянных героев", async () => {
    const { app } = makeApp(() =>
      json({
        title: "Опять гараж",
        lines: [
          { speaker: "Марк", text: "Долги — это тоже инвестиции. Почти." },
          { speaker: "Незнакомец", text: "Я здесь случайно." },
          { speaker: "Кот Байт", text: "Мяу. Я предупреждал." },
          { speaker: "Ирина", text: "Автобусы всё равно ходят. Давай ещё раз?" },
        ],
      }),
    );
    const res = await post(app, "/v1/hub", {
      runs: 3,
      last_run: { won: false, era: "startup", loss_reason: "bankrupt", days: 80, title: "Сага о долгах" },
      fragment: { title: "Запись №1", text: "Первый сервер купили на чужое имя." },
    });
    const body = res.json();
    expect(body.fallback).toBe(false);
    expect(body.lines.map((l: { speaker: string }) => l.speaker)).toEqual(["Марк", "Кот Байт", "Ирина"]);
  });
});

describe("«Мир дня»", () => {
  it("хранит лучший результат игрока и считает место", async () => {
    const { app } = makeApp(() => json({}));
    const first = await post(app, "/v1/daily/score", { date: today(), name: "АЛИСА", score: 120, era: "startup", days: 60 });
    // клиент принимает только ответы с fallback: false — без него таблица не обновится
    expect(first.json().fallback).toBe(false);
    expect(first.json().top[0].name).toBe("АЛИСА");
    await post(app, "/v1/daily/score", { date: today(), name: "АЛИСА", score: 90, era: "garage", days: 30 }); // хуже — не заменяет
    await post(app, "/v1/daily/score", { date: today(), name: "БИТ", score: 200 }, { "x-device-id": "another-device-1" });
    const res = await app.inject({ url: `/v1/daily/top?date=${today()}`, headers: DEVICE });
    const body = res.json();
    expect(body.top.map((e: { name: string; score: number }) => [e.name, e.score])).toEqual([
      ["БИТ", 200],
      ["АЛИСА", 120],
    ]);
    expect(body.me).toEqual({ rank: 2, score: 120 });
  });

  it("не принимает дату не из сегодняшнего дня и прячет недопустимое имя", async () => {
    const { app } = makeApp(() => json({}));
    const old = await post(app, "/v1/daily/score", { date: "2020-01-01", name: "Старый", score: 10 });
    expect(old.statusCode).toBe(400);
    await post(app, "/v1/daily/score", { date: today(), name: "т-е-р-а-к-т", score: 10 });
    const top = (await app.inject({ url: "/v1/daily/top", headers: DEVICE })).json().top;
    expect(top[0].name).toBe("Безымянный ИИ");
  });
});
