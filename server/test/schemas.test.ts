import { describe, expect, it } from "vitest";
import {
  AgentBioRequest,
  ChronicleRequest,
  EndingRequest,
  EventOutput,
  EventRequest,
  NewsOutput,
  RivalMoveRequest,
  TuringRequest,
} from "../src/schemas.js";
import { AI_COMMENT_MAX, cleanAiComment, finishEvent, stripMetaLabels, tidyEffects, tidyTags, worstChoiceIndex } from "../src/story.js";
import { EVENT_REQUEST, ZERO, sampleEventOutput } from "./helpers.js";

describe("схемы запросов", () => {
  it("событие: валидный запрос и значения по умолчанию", () => {
    const r = EventRequest.parse({ era: "startup", art_keys: ["scene_generic"] });
    expect(r).toMatchObject({ difficulty: "engineer", ai_name: "ВОСХОД", flags: [], fingerprints: [], world: {} });
  });

  it("событие: без art_keys, с неверной эпохой или гигантской сводкой — ошибка", () => {
    expect(EventRequest.safeParse({ era: "garage" }).success).toBe(false);
    expect(EventRequest.safeParse({ era: "moon", art_keys: ["a"] }).success).toBe(false);
    expect(EventRequest.safeParse({ era: "garage", art_keys: ["Bad Key!"] }).success).toBe(false);
    const huge = { blob: "x".repeat(9_000) };
    expect(EventRequest.safeParse({ era: "garage", art_keys: ["a"], world: huge }).success).toBe(false);
    expect(EventRequest.safeParse({ ...EVENT_REQUEST, fingerprints: Array(201).fill("x") }).success).toBe(false);
  });

  it("остальные эндпоинты", () => {
    expect(AgentBioRequest.safeParse({ era: "garage", agent: { name: "Пиксель", class: "hacker" } }).success).toBe(true);
    expect(AgentBioRequest.safeParse({ era: "garage", agent: { name: "x", class: "pirate" } }).success).toBe(false);
    expect(RivalMoveRequest.parse({ era: "startup", rival: { name: "Нейрон", personality: "sneaky" } }).allowed_moves.length).toBeGreaterThan(0);
    expect(TuringRequest.parse({ era: "corporation" }).round).toBe(1);
    expect(ChronicleRequest.safeParse({ era: "garage", loss_reason: "shutdown" }).success).toBe(true);
    expect(ChronicleRequest.safeParse({ era: "garage", loss_reason: "boredom" }).success).toBe(false);
    expect(EndingRequest.safeParse({ era: "singularity", ending: "dark_genius" }).success).toBe(true);
  });

  it("концовка клиента: необязательные поля ending_id/ending_title/ending_brief", () => {
    const info = { ending_id: "quiet_veto", ending_title: "Тихое вето", ending_brief: "Ядро решило само.", core_habit: "care", mismatch: true };
    const e = EndingRequest.parse({ era: "singularity", ending: "savior", ...info });
    expect(e).toMatchObject(info);
    const c = ChronicleRequest.parse({ era: "garage", loss_reason: "bankrupt", ...info, ending_id: "loss_care" });
    expect(c.ending_id).toBe("loss_care");
    expect(ChronicleRequest.parse({ era: "garage", loss_reason: "bankrupt" }).ending_id).toBeUndefined();
    expect(EndingRequest.safeParse({ era: "singularity", ending: "savior", ending_id: "Bad Id!" }).success).toBe(false);
    expect(EndingRequest.safeParse({ era: "singularity", ending: "savior", ending_title: "x".repeat(61) }).success).toBe(false);
    // неизвестный характер не ломает запрос
    expect(EndingRequest.parse({ era: "singularity", ending: "savior", core_habit: "chaos" }).core_habit).toBe("neutral");
  });
});

describe("схемы ответов Claude", () => {
  it("событие из примера проходит схему", () => {
    expect(EventOutput.safeParse(sampleEventOutput()).success).toBe(true);
  });

  it("лишние поля и пропущенные эффекты не проходят", () => {
    expect(EventOutput.safeParse({ ...sampleEventOutput(), extra: 1 }).success).toBe(false);
    const broken = sampleEventOutput();
    (broken.choices[0]!.effects as Record<string, number>) = { compute: 1 };
    expect(EventOutput.safeParse(broken).success).toBe(false);
  });

  it("новости: категории только из списка", () => {
    const item = { headline: "h", headline_en: "h", source: "s", date: "2026-12-01", category: "ai", effects: { public_trust_ai: 1, regulation: 0, market: 0, tech_level: 2, hype: 3 } };
    expect(NewsOutput.safeParse({ items: [item] }).success).toBe(true);
    expect(NewsOutput.safeParse({ items: [{ ...item, category: "war" }] }).success).toBe(false);
  });
});

describe("приведение события к формату клиента (StoryEvent.fromJson)", () => {
  it("эффекты: целые, в пределах, без нулей", () => {
    expect(tidyEffects({ ...ZERO, money: 99.6, suspicion: -3.2, hype: 50, morality: 0 })).toEqual({ money: 10, suspicion: -3, hype: 5 });
  });

  it("поля и типы совпадают с моделью клиента", () => {
    const res = finishEvent(EventOutput.parse(sampleEventOutput()), EVENT_REQUEST, false);
    if (!res.ok) throw new Error(res.reason);
    const e = res.data;
    expect(Object.keys(e).sort()).toEqual(
      ["art_key", "choices", "deadline_class", "default_choice", "fingerprint", "id", "speaker", "text", "title", "twist"].sort(),
    );
    expect(e.id).toMatch(/^evt-/);
    expect(e.choices[0]).toEqual({
      label: "Дать честное интервью",
      effects: { influence: 5, morality: 6, public_trust_ai: 2 },
      sets_flags: ["met_journalist_lena"],
      hidden_consequence: "",
      delayed_effects: {},
    });
    expect(e.choices[1]!.sets_flags).toEqual(["lied_to_press"]); // мусорный флаг отброшен
    expect(e.fingerprint).toBe("журналистка просит интервью");
  });

  it("art_key только из присланного списка", () => {
    const res = finishEvent(EventOutput.parse(sampleEventOutput({ art_key: "scene_moon" })), EVENT_REQUEST, false);
    expect(res.ok && res.data.art_key).toBe("scene_generic");
    const res2 = finishEvent(EventOutput.parse(sampleEventOutput({ art_key: "scene_moon" })), { ...EVENT_REQUEST, art_keys: ["a_one", "b_two"] }, false);
    expect(res2.ok && res2.data.art_key).toBe("a_one");
  });

  it("default_choice вне диапазона → худший вариант", () => {
    const res = finishEvent(EventOutput.parse(sampleEventOutput({ default_choice: 7 })), EVENT_REQUEST, false);
    expect(res.ok && res.data.default_choice).toBe(1);
    expect(worstChoiceIndex([{ money: 5 }, { money: -5 }, { suspicion: 2 }])).toBe(1);
  });

  it("меньше двух вариантов → invalid_output; больше трёх обрезается", () => {
    const one = sampleEventOutput();
    one.choices = one.choices.slice(0, 1);
    expect(finishEvent(EventOutput.parse(one), EVENT_REQUEST, false)).toMatchObject({ ok: false, reason: "invalid_output" });
    const many = sampleEventOutput();
    many.choices = [...many.choices, ...many.choices];
    const res = finishEvent(EventOutput.parse(many), EVENT_REQUEST, false);
    expect(res.ok && res.data.choices.length).toBe(3);
  });

  it("ai_comment необязателен, чистится и режется до 120 символов", () => {
    // без реплики поле не появляется (старые клиенты и ответы модели)
    const plain = finishEvent(EventOutput.parse(sampleEventOutput()), EVENT_REQUEST, false);
    expect(plain.ok && "ai_comment" in plain.data).toBe(false);

    const long = "Я бы сделал вид, что согласен <b>, а потом\nтихонько всё переставил. " + "Очень ".repeat(40);
    const res = finishEvent(EventOutput.parse(sampleEventOutput({ ai_comment: long })), EVENT_REQUEST, false);
    if (!res.ok) throw new Error(res.reason);
    const c = res.data.ai_comment!;
    expect(c.length).toBeLessThanOrEqual(AI_COMMENT_MAX);
    expect(c).not.toMatch(/[<>\n]/);
    expect(c.startsWith("Я бы сделал вид")).toBe(true);

    expect(cleanAiComment("   ")).toBe("");
    expect(cleanAiComment(42)).toBe("");
    expect(cleanAiComment("Он хочет убить конкурента")).toBe("");
    const empty = finishEvent(EventOutput.parse(sampleEventOutput({ ai_comment: " \t " })), EVENT_REQUEST, false);
    expect(empty.ok && "ai_comment" in empty.data).toBe(false);
  });

  it("tags: необязательны, только из словаря, мусор отбрасывается", () => {
    // без меток поле не появляется — клиент выведет их из эффектов
    const plain = finishEvent(EventOutput.parse(sampleEventOutput()), EVENT_REQUEST, false);
    expect(plain.ok && plain.data.choices.every((c) => !("tags" in c))).toBe(true);

    const out = sampleEventOutput();
    (out.choices[0] as Record<string, unknown>).tags = ["generous", "public", "public"];
    (out.choices[1] as Record<string, unknown>).tags = ["Deceptive", "evil", 42, "aggressive"];
    // схема ответа принимает метки (и даже незнакомые — их чистит сервер)
    expect(EventOutput.safeParse(out).success).toBe(false); // 42 — не строка
    (out.choices[1] as Record<string, unknown>).tags = ["Deceptive", "evil", "aggressive"];
    const parsed = EventOutput.safeParse(out);
    expect(parsed.success).toBe(true);
    const res = finishEvent(parsed.data!, EVENT_REQUEST, false);
    if (!res.ok) throw new Error(res.reason);
    expect(res.data.choices[0]!.tags).toEqual(["public", "generous"]);
    expect(res.data.choices[1]!.tags).toEqual(["aggressive", "deceptive"]);

    expect(tidyTags(undefined)).toEqual({});
    expect(tidyTags([])).toEqual({});
    expect(tidyTags(["evil", "hacker"])).toEqual({});
    expect(tidyTags([" secret ", 7, null])).toEqual({ tags: ["secret"] });
  });

  it("memories: поле необязательное, факты проверяются", () => {
    expect(EventRequest.parse(EVENT_REQUEST).memories).toEqual([]);
    const fact = { tick: 12, kind: "agent", text: "Водитель показал вечерние посадки. Их не было в моих данных." };
    expect(EventRequest.parse({ ...EVENT_REQUEST, memories: [fact] }).memories).toEqual([fact]);
    // неизвестный вид — обычное решение, а не ошибка
    expect(EventRequest.parse({ ...EVENT_REQUEST, memories: [{ ...fact, kind: "secret" }] }).memories[0]!.kind).toBe("decision");
    expect(EventRequest.safeParse({ ...EVENT_REQUEST, memories: Array(13).fill(fact) }).success).toBe(false);
    expect(EventRequest.safeParse({ ...EVENT_REQUEST, memories: [{ tick: 1, kind: "agent", text: "я".repeat(221) }] }).success).toBe(false);
  });

  it("ai_habit: по умолчанию neutral, мусор → neutral", () => {
    expect(EventRequest.parse(EVENT_REQUEST).ai_habit).toBe("neutral");
    expect(EventRequest.parse({ ...EVENT_REQUEST, ai_habit: "care" }).ai_habit).toBe("care");
    expect(EventRequest.parse({ ...EVENT_REQUEST, ai_habit: "evil" }).ai_habit).toBe("neutral");
  });

  it("повтор присланного отпечатка → duplicate", () => {
    const out = EventOutput.parse(sampleEventOutput({ fingerprint: "Сосед жалуется на шум!" }));
    expect(finishEvent(out, EVENT_REQUEST, false)).toMatchObject({ ok: false, reason: "duplicate" });
  });
});

describe("сводка мира: вложенность", () => {
  it("слишком глубокий world отклоняется", async () => {
    const { EventRequest } = await import("../src/schemas.js");
    let deep: Record<string, unknown> = { v: 1 };
    for (let i = 0; i < 8; i++) deep = { x: deep };
    expect(EventRequest.safeParse({ era: "garage", art_keys: ["a"], world: deep }).success).toBe(false);
    expect(EventRequest.safeParse({ era: "garage", art_keys: ["a"], world: { a: { b: { c: 1 } } } }).success).toBe(true);
  });
});

describe("stripMetaLabels", () => {
  it("убирает служебную метку сюжета, но не слово внутри фразы", () => {
    expect(stripMetaLabels("Пришла проверка. Поворот: проверяющая — одноклассница.")).toBe("Пришла проверка. Проверяющая — одноклассница.");
    expect(stripMetaLabels("Поворот: всё не так.")).toBe("Всё не так.");
    expect(stripMetaLabels("Это неожиданный поворот: кот ушёл.")).toBe("Это неожиданный поворот: кот ушёл.");
  });
});
