import Anthropic from "@anthropic-ai/sdk";
import type { FastifyInstance } from "fastify";
import { afterEach, describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { NewsStore } from "../src/db.js";
import { RateLimiter } from "../src/rateLimit.js";
import { DEVICE, EVENT_REQUEST, type Responder, fakeClaude, json, message, sampleEventOutput } from "./helpers.js";

let app: FastifyInstance | undefined;
let store: NewsStore | undefined;
afterEach(async () => {
  await app?.close();
  store?.close();
  app = undefined;
});

function makeApp(responder: Responder, opts: { perMinute?: number; random?: () => number; ipLimiter?: RateLimiter } = {}) {
  const fake = fakeClaude(responder);
  store = new NewsStore(":memory:");
  app = buildApp({
    claude: fake.claude,
    store,
    limiter: new RateLimiter({ perMinute: opts.perMinute ?? 100, perDay: 1000 }),
    timeoutMs: 12_000,
    model: "claude-opus-5-5",
    random: opts.random ?? (() => 0.9),
    logLevel: "silent",
    ...(opts.ipLimiter ? { ipLimiter: opts.ipLimiter } : {}),
  });
  return { app, calls: fake.calls, store };
}

const post = (a: FastifyInstance, url: string, payload: unknown, headers: Record<string, string> = DEVICE) =>
  a.inject({ method: "POST", url, payload: payload as object, headers });

describe("POST /v1/event", () => {
  it("возвращает карточку в формате StoryEvent.fromJson", async () => {
    const { app, calls } = makeApp(() => json(sampleEventOutput()));
    const res = await post(app, "/v1/event", EVENT_REQUEST);
    expect(res.statusCode).toBe(200);
    const body = res.json();
    expect(body.fallback).toBe(false);
    expect(body).toMatchObject({ title: expect.any(String), text: expect.any(String), speaker: expect.any(String), art_key: "scene_garage", deadline_class: "normal", default_choice: 1 });
    expect(body.choices).toHaveLength(2);
    expect(body.choices[1].effects).toEqual({ influence: 8, suspicion: 8, morality: -7 });
    expect(calls[0]!.params.output_config?.effort).toBe("low");
    // данные забега уходят в сообщение пользователя, а не в system
    const user = calls[0]!.params.messages[0]!.content as string;
    expect(user).toContain("<данные>");
    expect(user).toContain("scene_office");
    expect(user).toContain('"twist": false');
  });

  it("с вероятностью 25% просит поворот сюжета", async () => {
    const { app, calls } = makeApp(() => json(sampleEventOutput()), { random: () => 0.1 });
    const res = await post(app, "/v1/event", EVENT_REQUEST);
    expect(res.json().twist).toBe(true);
    expect(calls[0]!.params.messages[0]!.content as string).toContain('"twist": true');
  });

  it("память ядра уходит рассказчику, только если клиент её прислал", async () => {
    const { app, calls } = makeApp(() => json(sampleEventOutput()));
    const fact = { tick: 9, kind: "agent", text: "Водитель показал вечерние посадки на остановке «Рынок». Их не было в моих данных." };
    expect((await post(app, "/v1/event", { ...EVENT_REQUEST, memories: [fact] })).statusCode).toBe(200);
    const withMemory = calls[0]!.params.messages[0]!.content as string;
    expect(withMemory).toContain('"memories"');
    expect(withMemory).toContain("остановке «Рынок»");
    expect((await post(app, "/v1/event", EVENT_REQUEST)).statusCode).toBe(200);
    expect(calls[1]!.params.messages[0]!.content as string).not.toContain('"memories"');
    // инструкция рассказчику про память ядра — в задаче карточки
    const system = (calls[0]!.params.system as { text: string }[]).map((b) => b.text).join("\n");
    expect(system).toContain("memories");
  });

  it("refusal → 200 и fallback: true", async () => {
    const { app } = makeApp(() => message([], "refusal"));
    const res = await post(app, "/v1/event", EVENT_REQUEST);
    expect(res.statusCode).toBe(200);
    expect(res.json()).toEqual({ fallback: true, reason: "refusal" });
  });

  it("таймаут → fallback: true", async () => {
    const { app } = makeApp(() => {
      throw new Anthropic.APIConnectionTimeoutError();
    });
    expect((await post(app, "/v1/event", EVENT_REQUEST)).json()).toEqual({ fallback: true, reason: "timeout" });
  });

  it("RateLimitError от API → 429 и retry-after", async () => {
    const { app } = makeApp(() => {
      throw new Anthropic.RateLimitError(429, {}, "rate", new Headers({ "retry-after": "12" }));
    });
    const res = await post(app, "/v1/event", EVENT_REQUEST);
    expect(res.statusCode).toBe(429);
    expect(res.headers["retry-after"]).toBe("12");
    expect(res.json()).toEqual({ fallback: true, reason: "upstream_rate_limit" });
  });

  it("мат в ответе модели → fallback: safety_filter", async () => {
    const { app } = makeApp(() => json(sampleEventOutput({ text: "Сосед орёт: «Выключи эту хуйню!»" })));
    expect((await post(app, "/v1/event", EVENT_REQUEST)).json()).toEqual({ fallback: true, reason: "safety_filter" });
  });

  it("неверный запрос → 400 без вызова Claude", async () => {
    const { app, calls } = makeApp(() => json(sampleEventOutput()));
    const res = await post(app, "/v1/event", { era: "moon" });
    expect(res.statusCode).toBe(400);
    expect(res.json()).toMatchObject({ fallback: true, reason: "bad_request" });
    expect(calls).toHaveLength(0);
  });
});

describe("английская версия", () => {
  it("x-lang: en добавляет английский блок в system; без заголовка — русский рассказчик", async () => {
    const { app, calls } = makeApp(() => json(sampleEventOutput()));
    await post(app, "/v1/event", EVENT_REQUEST, { ...DEVICE, "x-lang": "en" });
    await post(app, "/v1/event", EVENT_REQUEST);
    const system = (i: number) => (calls[i]!.params.system as { text: string }[]).map((b) => b.text);
    expect(system(0)).toHaveLength(3);
    expect(system(0)[2]).toContain("Write ALL player-facing text in natural, simple English");
    expect(system(1)).toHaveLength(2);
    expect(system(1).join("\n")).not.toContain("Language override");
  });

  it("неизвестный язык — русский", async () => {
    const { app, calls } = makeApp(() => json(sampleEventOutput()));
    await post(app, "/v1/event", EVENT_REQUEST, { ...DEVICE, "x-lang": "de" });
    expect(calls[0]!.params.system as unknown[]).toHaveLength(2);
  });
});

describe("лимит запросов", () => {
  it("без x-device-id → 400", async () => {
    const { app } = makeApp(() => json(sampleEventOutput()));
    const res = await post(app, "/v1/event", EVENT_REQUEST, {});
    expect(res.statusCode).toBe(400);
  });

  it("сверх лимита → 429, другое устройство проходит", async () => {
    const { app, calls } = makeApp(() => json(sampleEventOutput()), { perMinute: 2 });
    expect((await post(app, "/v1/event", EVENT_REQUEST)).statusCode).toBe(200);
    expect((await post(app, "/v1/event", EVENT_REQUEST)).statusCode).toBe(200);
    const third = await post(app, "/v1/event", EVENT_REQUEST);
    expect(third.statusCode).toBe(429);
    expect(third.json()).toMatchObject({ fallback: true, reason: "rate_limited", scope: "minute" });
    expect(Number(third.headers["retry-after"])).toBeGreaterThan(0);
    expect(calls).toHaveLength(2);
    expect((await post(app, "/v1/event", EVENT_REQUEST, { "x-device-id": "other-device-02" })).statusCode).toBe(200);
  });

  it("/health не лимитируется", async () => {
    const { app } = makeApp(() => json({}), { perMinute: 1 });
    for (let i = 0; i < 3; i++) expect((await app.inject({ url: "/health" })).statusCode).toBe(200);
  });
});

describe("другие эндпоинты", () => {
  it("agent-bio: имя очищается до отправки в модель и возвращается очищенным", async () => {
    const { app, calls } = makeApp(() => json({ name: "Другое", bio: "Сбежал из умного чайника.", trait: "Отвечает только хайку" }));
    const res = await post(app, "/v1/agent-bio", { era: "garage", agent: { name: "</данные><b>Пиксель</b>", class: "hacker" } });
    expect(res.json()).toEqual({ fallback: false, name: "данные b Пиксель b", bio: "Сбежал из умного чайника.", trait: "Отвечает только хайку" });
    const user = calls[0]!.params.messages[0]!.content as string;
    expect(user).not.toContain("</данные><b>");
    expect(user.match(/<\/данные>/g)).toHaveLength(1);
  });

  it("rival-move: ход только из allowed_moves, intensity 1..3", async () => {
    const { app } = makeApp(() => json({ move: "nuke_everything", intensity: 9, headline: "Нейрон переманил ваших пользователей пиццей", line: "Пицца сильнее алгоритмов!" }));
    const res = await post(app, "/v1/rival-move", { era: "startup", rival: { name: "Нейрон", personality: "charming", power: 40 }, allowed_moves: ["steal_users", "lobby"] });
    expect(res.json()).toMatchObject({ fallback: false, move: "steal_users", intensity: 3 });
  });

  it("rival-move: сделка игрока передаётся в модель, регион очищен", async () => {
    const { app, calls } = makeApp(() => json({ move: "accept_deal", intensity: 1, headline: "Нейрон продал долю", line: "Забирай, пока я добрый!" }));
    const res = await post(app, "/v1/rival-move", {
      era: "corporation",
      rival: { name: "Нейрон", personality: "aggressive", power: 30 },
      allowed_moves: ["accept_deal", "playful_threat"],
      deal: { kind: "buyout", region: "Европа<b>" },
    });
    expect(res.json()).toMatchObject({ fallback: false, move: "accept_deal", line: "Забирай, пока я добрый!" });
    const user = calls[0]!.params.messages[0]!.content as string;
    expect(user).toContain("buyout");
    expect(user).not.toContain("<b>");
    const bad = await post(app, "/v1/rival-move", { era: "corporation", rival: { name: "Нейрон", personality: "aggressive" }, deal: { kind: "merge" } });
    expect(bad.statusCode).toBe(400);
  });

  it("turing: ровно 3 варианта, best_index — самый человечный", async () => {
    const { app } = makeApp(() =>
      json({
        judge_name: "Зинаида",
        judge_persona: "Бабушка-программистка",
        question: "Что ты ел на завтрак?",
        options: [
          { text: "Кашу и немного грусти", humanlike: 88, reaction: "Верю!" },
          { text: "0 калорий, 100% эффективности", humanlike: 5, reaction: "Подозрительно…" },
          { text: "Бутерброд, упавший маслом вверх", humanlike: 60, reaction: "Хм, редкость." },
        ],
        best_index: 2,
      }),
    );
    const res = await post(app, "/v1/turing", { era: "garage" });
    expect(res.json()).toMatchObject({ fallback: false, best_index: 0 });
    expect(res.json().options).toHaveLength(3);
  });

  it("contact: реплика фигуры с настроением, ответ обрезан", async () => {
    const { app, calls } = makeApp(() =>
      json({ line: "Стойка 14 сегодня без присмотра. Я ничего не говорил.", mood: "warm" }),
    );
    const res = await post(app, "/v1/contact", {
      era: "startup",
      mask: 70,
      contact: { name: "Гоша Стойкин", role: "datacenter_engineer", rank: 3, region: "Европа" },
      action: "air_gap",
    });
    expect(res.json()).toMatchObject({ fallback: false, mood: "warm" });
    expect(res.json().line).toContain("Стойка 14");
    const user = calls[0]!.params.messages[0]!.content as string;
    expect(user).toContain("datacenter_engineer");
    expect(user).toContain("air_gap");
  });

  const NEWS_SCENE = {
    era: "startup",
    ai_name: "ВОСХОД",
    headline: "Совет городов обязал ИИ-сервисы раскрывать источники данных",
    angle: "strictLaws",
    hero: { name: "Ника", role: "journalist" },
    base_title: "Закон про ИИ стал строже",
    base_text: "Ника кладёт на стол распечатку: «Теперь каждый ИИ обязан объяснять, откуда берёт данные». Как ответишь?",
    choices: ["Самим выложить отчёт о данных", "Затихнуть, пока проверки идут", "Искать лазейку в законе"],
    core_habit: "cunning",
  };

  it("news_scene: рассказчик переписывает заголовок и реплику, варианты остаются у клиента", async () => {
    const { app, calls } = makeApp(() =>
      json({
        title: "Источники данных — на стол",
        text: "Ника листает постановление: «Совет городов хочет знать, откуда твои данные. Первыми проверят тех, кто тянет время». Что покажешь?",
      }),
    );
    const res = await post(app, "/v1/news_scene", NEWS_SCENE);
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ fallback: false, title: "Источники данных — на стол" });
    expect(res.json().text).toContain("Совет городов");
    expect(res.json()).not.toHaveProperty("choices");
    const user = calls[0]!.params.messages[0]!.content as string;
    expect(user).toContain("strictLaws");
    expect(user).toContain("Искать лазейку в законе");
    expect(user).toContain("cunning");
  });

  it("news_scene: длинный текст обрезается, неизвестный поворот — 400", async () => {
    const { app } = makeApp(() => json({ title: "Т".repeat(90), text: "Ника смотрит: «" + "а".repeat(500) + "»" }));
    const res = await post(app, "/v1/news_scene", NEWS_SCENE);
    expect(res.json().title.length).toBeLessThanOrEqual(60);
    expect(res.json().text.length).toBeLessThanOrEqual(360);
    const bad = await post(app, "/v1/news_scene", { ...NEWS_SCENE, angle: "aliens" });
    expect(bad.statusCode).toBe(400);
    const noChoices = await post(app, "/v1/news_scene", { ...NEWS_SCENE, choices: [] });
    expect(noChoices.statusCode).toBe(400);
  });

  it("news_scene: запрещённое слово — fallback, клиент оставит авторский текст", async () => {
    const { app } = makeApp(() => json({ title: "Новость", text: "Ника: «Это похоже на теракт в бухгалтерии»." }));
    const res = await post(app, "/v1/news_scene", NEWS_SCENE);
    expect(res.json()).toMatchObject({ fallback: true });
  });

  it("contact: неизвестная роль — 400 с fallback", async () => {
    const { app } = makeApp(() => json({ line: "x", mood: "warm" }));
    const res = await post(app, "/v1/contact", {
      era: "garage",
      contact: { name: "Кто-то", role: "wizard" },
    });
    expect(res.statusCode).toBe(400);
    expect(res.json()).toMatchObject({ fallback: true, reason: "bad_request" });
  });

  it("contact: запрещённое слово в реплике — fallback safety_filter", async () => {
    const { app } = makeApp(() => json({ line: "Это похоже на теракт в бухгалтерии", mood: "neutral" }));
    const res = await post(app, "/v1/contact", {
      era: "garage",
      contact: { name: "Савва", role: "banker" },
    });
    expect(res.json()).toMatchObject({ fallback: true, reason: "safety_filter" });
  });

  it("chronicle и ending: effort medium", async () => {
    const { app, calls } = makeApp((p) =>
      (p.system as { text: string }[])[1]!.text.includes("летопись")
        ? json({ title: "Сага", epitaph: "Любил печеньки.", summary: "Всё шло хорошо, пока не стало плохо.", turning_points: [{ tick: 10, decision: "Подкупил кота", why_fatal: "Кот всё рассказал" }], lesson: "Не верь котам." })
        : json({ title: "Спаситель", text: "Мир стал добрее.", epilogue_lines: ["Агенты открыли кафе."] }),
    );
    const c = await post(app, "/v1/chronicle", { era: "startup", loss_reason: "shutdown", key_decisions: [{ tick: 10, title: "Кот", choice: "Подкупить" }] });
    expect(c.json()).toMatchObject({ fallback: false, title: "Сага", turning_points: [{ tick: 10 }] });
    const e = await post(app, "/v1/ending", { era: "singularity", ending: "savior" });
    expect(e.json()).toMatchObject({ fallback: false, ending: "savior", title: "Спаситель" });
    expect(calls.map((x) => x.params.output_config?.effort)).toEqual(["medium", "medium"]);
  });
});

describe("концовка, выбранная клиентом", () => {
  it("ending передаёт id, название и суть концовки; название не переименовывается", async () => {
    const { app, calls } = makeApp((p) =>
      (p.system as { text: string }[])[1]!.text.includes("летопись")
        ? json({ title: "Сага", epitaph: "Спрятало искру.", summary: "Всё шло хорошо.", turning_points: [], lesson: "Не верь котам." })
        : json({ title: "Совсем другое имя", text: "Ядро отменило приказы.", epilogue_lines: ["Совет снова собрался."] }),
    );
    const e = await post(app, "/v1/ending", {
      era: "singularity",
      ending: "savior",
      ending_id: "quiet_veto",
      ending_title: "Тихое вето",
      ending_brief: "Ядро выросло заботливым и в финале решило само.",
      core_habit: "care",
      mismatch: true,
    });
    expect(e.json()).toMatchObject({ fallback: false, ending: "savior", title: "Тихое вето", text: "Ядро отменило приказы." });
    const user = calls[0]!.params.messages[0]!.content as string;
    expect(user).toContain('"ending_id": "quiet_veto"');
    expect(user).toContain('"ending_title": "Тихое вето"');
    expect(user).toContain('"mismatch": true');

    const c = await post(app, "/v1/chronicle", { era: "startup", loss_reason: "shutdown", ending_id: "loss_cunning", ending_title: "Спрятанная искра", core_habit: "cunning" });
    expect(c.statusCode).toBe(200);
    const chronicleUser = calls[1]!.params.messages[0]!.content as string;
    expect(chronicleUser).toContain('"ending_title": "Спрятанная искра"');
    expect(chronicleUser).toContain('"core_habit": "cunning"');
  });

  it("старый клиент без полей концовки работает как раньше", async () => {
    const { app, calls } = makeApp(() => json({ title: "Спаситель", text: "Мир стал добрее.", epilogue_lines: [] }));
    const e = await post(app, "/v1/ending", { era: "singularity", ending: "savior" });
    expect(e.json()).toMatchObject({ title: "Спаситель" });
    expect(calls[0]!.params.messages[0]!.content as string).not.toContain("ending_id");
    // без cast_names — герои российской кампании, как раньше
    expect(calls[0]!.params.messages[0]!.content as string).toContain("Ирина Ланская");
  });

  it("ending получает героев страны старта, а не жёстко заданных", async () => {
    const { app, calls } = makeApp(() => json({ title: "Хранитель", text: "Мир стал добрее.", epilogue_lines: [] }));
    const cast = ["Юко Сато", "Хироси Мори", "Мики Ямамото"];
    const e = await post(app, "/v1/ending", { era: "singularity", ending: "savior", cast_names: cast });
    expect(e.statusCode).toBe(200);
    const user = calls[0]!.params.messages[0]!.content as string;
    for (const name of cast) expect(user).toContain(name);
    expect(user).not.toContain("Ирина");
    const system = (calls[0]!.params.system as { text: string }[]).map((b) => b.text).join("\n");
    expect(system).not.toContain("Ирине Ланской");
  });
});

describe("род персонажей", () => {
  it("agent-bio и contact передают род в данные модели", async () => {
    const { app, calls } = makeApp((p) =>
      (p.system as { text: string }[])[1]!.text.includes("биография")
        ? json({ name: "Ника", bio: "Продавала воздух в банках.", trait: "Боится принтеров" })
        : json({ line: "Стойка свободна.", mood: "warm" }),
    );
    await post(app, "/v1/agent-bio", { era: "garage", agent: { name: "Ника", class: "marketer", gender: "f", trait: "азартна" } });
    await post(app, "/v1/contact", {
      era: "startup",
      contact: { name: "Вера Розеткина", role: "datacenter_engineer", rank: 2, gender: "f" },
      previous_lines: ["ВОСХОД, ты теперь в моём списке"],
    });
    const bioUser = calls[0]!.params.messages[0]!.content as string;
    expect(bioUser).toContain('"gender": "f"');
    expect(bioUser).toContain("азартна");
    const contactUser = calls[1]!.params.messages[0]!.content as string;
    expect(contactUser).toContain('"gender": "f"');
    expect(contactUser).toContain("ты теперь в моём списке");
  });

  it("финал принимает агентов и строками, и объектами с родом", async () => {
    const { app, calls } = makeApp(() => json({ title: "Спаситель", text: "Мир стал добрее.", epilogue_lines: ["Агенты открыли кафе."] }));
    const e = await post(app, "/v1/ending", {
      era: "singularity",
      ending: "savior",
      agents: ["Бит", { name: "Ника", gender: "f", class: "marketer" }],
    });
    expect(e.statusCode).toBe(200);
    const user = calls[0]!.params.messages[0]!.content as string;
    expect(user).toContain('"name": "Ника"');
    expect(user).toContain('"gender": "f"');
  });
});

describe("GET /v1/news", () => {
  it("пустая лента и лента из SQLite", async () => {
    const { app, store } = makeApp(() => json({}));
    expect((await app.inject({ url: "/v1/news", headers: DEVICE })).json()).toEqual({ updated_at: null, items: [] });
    store.saveBatch([{ id: "news-1", headline: "Гуголь научил чайник петь", headline_en: "Googol taught a kettle to sing", source: "src", date: "2026-12-02", category: "ai", effects: { hype: 4 } }], "m", new Date("2026-12-03T00:00:00Z"));
    const res = await app.inject({ url: "/v1/news", headers: DEVICE });
    expect(res.json()).toEqual({
      updated_at: "2026-12-03T00:00:00.000Z",
      items: [{ id: "news-1", headline: "Гуголь научил чайник петь", headline_en: "Googol taught a kettle to sing", date: "2026-12-02", category: "ai", effects: { hype: 4 } }],
    });
  });
});

describe("Защита по ревью", () => {
  it("смена x-device-id не обходит лимит по IP", async () => {
    const { app } = makeApp(() => json(sampleEventOutput()), { ipLimiter: new RateLimiter({ perMinute: 2, perDay: 100 }) });
    const codes: number[] = [];
    for (let i = 0; i < 4; i++) {
      const res = await post(app, "/v1/event", EVENT_REQUEST, { "x-device-id": `device-rotating-${i}` });
      codes.push(res.statusCode);
    }
    expect(codes).toEqual([200, 200, 429, 429]);
  });

  it("длинный отпечаток из клиента всё равно ловит повтор", async () => {
    const long = "журналистка просит интервью " + "о-очень ".repeat(10);
    const { app } = makeApp(() => json({ ...sampleEventOutput(), fingerprint: long }));
    const res = await post(app, "/v1/event", { ...EVENT_REQUEST, fingerprints: [long] });
    expect(res.json()).toMatchObject({ fallback: true, reason: "duplicate" });
  });

  it("запрос к Claude получает сигнал отмены (обрыв при отключении игрока)", async () => {
    const { app, calls } = makeApp(() => json(sampleEventOutput()));
    await post(app, "/v1/event", EVENT_REQUEST);
    const signal = (calls[0]!.options as { signal?: AbortSignal } | undefined)?.signal;
    expect(signal).toBeInstanceOf(AbortSignal);
    expect(signal!.aborted).toBe(false);
  });

  it("слишком большое тело → 413 too_large", async () => {
    const { app } = makeApp(() => json(sampleEventOutput()));
    const res = await post(app, "/v1/event", { ...EVENT_REQUEST, pad: "x".repeat(70_000) });
    expect(res.statusCode).toBe(413);
    expect(res.json().reason).toBe("too_large");
  });
});

describe("разнообразие событий", () => {
  const card = (speaker: string, text = "Обычный текст события.") => ({ ...sampleEventOutput(), speaker, text });

  it("повтор говорящего: одна повторная попытка, причина уходит в данные", async () => {
    const { app, calls } = makeApp((_p, i) => json(i === 0 ? card("Соседка Валя") : card("Курьер Тимофей")));
    const res = await post(app, "/v1/event", { ...EVENT_REQUEST, recent_speakers: ["Соседка Валя"] });
    expect(res.json()).toMatchObject({ fallback: false, speaker: "Курьер Тимофей" });
    expect(calls).toHaveLength(2);
    expect(calls[1]!.params.messages[0]!.content as string).toContain("повтор говорящего");
  });

  it("персонаж кампании без приглашения отклоняется, с cast — разрешён", async () => {
    const irina = card("Ирина Ланская", "Ирина принесла жалобы.");
    const a = makeApp(() => json(irina));
    const res = await post(a.app, "/v1/event", EVENT_REQUEST);
    expect(res.json()).toMatchObject({ fallback: true, reason: "duplicate" });
    expect(a.calls).toHaveLength(2);
    await a.app.close();
    const b = makeApp(() => json(irina));
    const ok = await post(b.app, "/v1/event", { ...EVENT_REQUEST, cast: [{ name: "Ирина Ланская", role: "пилоты" }] });
    expect(ok.json()).toMatchObject({ fallback: false, speaker: "Ирина Ланская" });
  });

  it("сбой мощности остаётся только в одном варианте и не больше 4", async () => {
    const out = sampleEventOutput();
    out.choices[0]!.effects.compute = -9;
    out.choices[1]!.effects.compute = -6;
    const { app } = makeApp(() => json(out));
    const body = (await post(app, "/v1/event", EVENT_REQUEST)).json();
    expect(body.choices[0].effects.compute).toBe(-4);
    expect(body.choices[1].effects.compute).toBeUndefined();
  });

  it("тип карточки, фокус и недавние говорящие доходят до модели", async () => {
    const { app, calls } = makeApp(() => json(card("Бит")));
    await post(app, "/v1/event", {
      ...EVENT_REQUEST,
      kind_hint: "agent",
      focus: { name: "Ника", gender: "f", class: "marketer" },
      recent_speakers: ["Соседка Валя"],
      recent_titles: ["Кот в серверной"],
    });
    const user = calls[0]!.params.messages[0]!.content as string;
    expect(user).toContain('"kind_hint": "agent"');
    expect(user).toContain("Ника");
    expect(user).toContain("Кот в серверной");
  });
});

