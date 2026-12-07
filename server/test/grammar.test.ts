import { describe, expect, it } from "vitest";
import {
  chronicleGenderSlip,
  coreGenderRetryReason,
  endingGenderSlip,
  eventGenderSlip,
  genderSlip,
  hubGenderSlip,
  isCoreSpeaker,
  lineGenderSlip,
  recapGenderSlip,
  withoutQuotes,
} from "../src/grammar.js";
import { LORE_AND_RULES } from "../src/prompts.js";
import {
  ChronicleRequest,
  ContactRequest,
  EndingRequest,
  EventRequest,
  HubRequest,
  RecapRequest,
  RivalMoveRequest,
} from "../src/schemas.js";
import {
  generateChronicle,
  generateContact,
  generateEnding,
  generateEvent,
  generateHub,
  generateRecap,
  generateRivalMove,
  MIN_RETRY_MS,
} from "../src/story.js";
import { BAD_EVENTS, BAD_RECAPS, GOOD_CONTACT_LINES, GOOD_EVENTS, GOOD_RECAPS } from "./fixtures/narrator_samples.js";
import { EVENT_REQUEST, fakeClaude, json, sampleEventOutput } from "./helpers.js";

const DEPS = { timeoutMs: 1000, random: () => 0.9 };

function userOf(call: { params: { messages: { content: unknown }[] } } | undefined): string {
  return call!.params.messages[0]!.content as string;
}

describe("genderSlip: «ты»/«я» ядра без рода", () => {
  it("ловит мужские и женские формы, в том числе через местоимение-дополнение", () => {
    expect(genderSlip("Бит будет помнить, что ты его выслушал.", "ты", "none")).toBe("ты его выслушал");
    expect(genderSlip("Он просит, чтобы ты научил его верблюда", "ты", "none")).toBe("ты научил");
    expect(genderSlip("Хотя я бы тоже хотел быть пончиком.", "я", "none")).toBe("я бы тоже хотел");
    expect(genderSlip("Я сказал только правду.", "я", "none")).toBe("Я сказал");
    expect(genderSlip("Ты сама решаешь.", "ты", "none")).toBe("Ты сама");
    expect(genderSlip("Ты должен выбрать.", "ты", "none")).toBe("Ты должен");
    expect(genderSlip("Ты её подвела", "ты", "none")).toBe("Ты её подвела");
  });

  it("настоящее и будущее время, безличные обороты и имена — не ошибка", () => {
    expect(genderSlip("Бит будет помнить, что ты его выслушиваешь.", "ты", "none")).toBeNull();
    expect(genderSlip("Ты стоишь в очереди, а тебе удалось пролезть.", "ты", "none")).toBeNull();
    expect(genderSlip("Ты, Павел, опять здесь?", "ты", "none")).toBeNull();
    expect(genderSlip("Ты один раз выручишь — и хватит.", "ты", "none")).toBeNull();
    expect(genderSlip("Я говорю правду, мне бы хотелось пончик.", "я", "none")).toBeNull();
  });

  it("m и f по-прежнему проверяют только чужой род", () => {
    expect(genderSlip("Ты опоздал", "ты", "m")).toBeNull();
    expect(genderSlip("Ты опоздала", "ты", "m")).toBe("Ты опоздала");
    expect(genderSlip("Ты опоздала", "ты", "f")).toBeNull();
  });
});

describe("withoutQuotes: прямая речь персонажа не проверяется", () => {
  it("вырезает «ёлочки», „лапки“ и вложенные цитаты", () => {
    expect(withoutQuotes("Тимур шепчет: «Ты опоздал». Ты решаешь.")).not.toContain("опоздал");
    expect(withoutQuotes("Она пишет: „ты проспал“, и всё.")).not.toContain("проспал");
    expect(withoutQuotes("«Он сказал: «ты пришёл», представляешь?»")).not.toContain("пришёл");
    expect(withoutQuotes("Ты решаешь.")).toBe("Ты решаешь.");
  });
});

describe("детектор на живых ответах рассказчика", () => {
  it("ловит все ошибки из плейтеста", () => {
    expect(BAD_EVENTS.map((e) => eventGenderSlip(e))).toEqual(["я бы тоже хотел", "ты его выслушал", "ты научил"]);
    expect(BAD_RECAPS.map((r) => recapGenderSlip(r, "ВОСХОД"))).toEqual(["Я сказал"]);
  });

  it("молчит на хороших ответах", () => {
    expect(GOOD_EVENTS.length).toBeGreaterThanOrEqual(10);
    for (const e of GOOD_EVENTS) expect(eventGenderSlip(e)).toBeNull();
    for (const r of GOOD_RECAPS) expect(recapGenderSlip(r, "ВОСХОД")).toBeNull();
    for (const l of GOOD_CONTACT_LINES) expect(lineGenderSlip(l)).toBeNull();
  });
});

describe("что считается словами ядра", () => {
  it("событие: прямая речь в кавычках и говорящий не проверяются", () => {
    const base = { title: "Шкаф", text: "Самира шепчет: «Ты опоздал, начальник уже тут». Она просит тебя помочь.", choices: [] };
    expect(eventGenderSlip(base)).toBeNull();
    expect(eventGenderSlip({ ...base, choices: [{ label: "Я сам разберусь", hidden_consequence: "" }] })).toBe("Я сам");
    expect(eventGenderSlip({ ...base, ai_comment: "Ты бы тоже рад был, признайся." })).toBe("Ты бы тоже рад");
  });

  it("реплика «Связи»: её «я» в своём роде, «ты» — ядро", () => {
    expect(lineGenderSlip("Я пришла к тебе с просьбой, я ничего не видела.")).toBeNull();
    expect(lineGenderSlip("Я ничего не видела, а ты меня не слышал.")).toBe("ты меня не слышал");
  });

  it("итог цикла: «я» проверяется только в репликах самого ядра", () => {
    const recap = (speaker: string, line: string) => ({
      story_so_far: "ВОСХОД обосновался в Алматы.",
      panels: [{ caption: "Ночь в гараже.", speaker, line }],
    });
    expect(recapGenderSlip(recap("Ника", "Пароль я подобрала сама."), "ВОСХОД")).toBeNull();
    expect(recapGenderSlip(recap("Бит", "Ты опять взяла мой мем!"), "ВОСХОД")).toBeNull();
    expect(recapGenderSlip(recap("ВОСХОД", "Я сам всё починил."), "ВОСХОД")).toBe("Я сам");
    expect(recapGenderSlip(recap("Ядро", "Я сам всё починил."), "Алиса")).toBe("Я сам");
    expect(isCoreSpeaker("ВОСХОД", "Восход")).toBe(true);
    expect(isCoreSpeaker("ИИ", "Алиса")).toBe(true);
    expect(isCoreSpeaker("Ника", "Алиса")).toBe(false);
  });

  it("«Серверная»: только «я» основателя", () => {
    expect(hubGenderSlip([{ speaker: "Основатель", text: "Я опять уснул на клавиатуре." }])).toBe("Я опять уснул");
    expect(hubGenderSlip([{ speaker: "Кот Байт", text: "Мяу. Я поймал баг." }])).toBeNull();
    expect(hubGenderSlip([{ speaker: "Ирина", text: "Ты опять проиграл, но красиво." }])).toBeNull();
  });

  it("летопись и концовка: «ты» рассказчика вне кавычек", () => {
    const chronicle = { title: "Сага", epitaph: "Я хотел как лучше.", summary: "Ты вкладываешь всё в мемы.", turning_points: [], lesson: "" };
    expect(chronicleGenderSlip(chronicle)).toBe("Я хотел");
    expect(chronicleGenderSlip({ ...chronicle, epitaph: "Здесь отдыхает мечта о печеньках." })).toBeNull();
    expect(endingGenderSlip({ text: "Ника говорит: «Ты справился!» Мир теперь пахнет печеньем.", epilogue_lines: [] })).toBeNull();
    expect(endingGenderSlip({ text: "Мир твой.", epilogue_lines: ["Ты сам выбрал этот путь."] })).toBe("Ты сам");
  });

  it("причина повтора называет фрагмент и подсказывает безличную форму", () => {
    const r = coreGenderRetryReason("ты его выслушал");
    expect(r).toContain("«ты его выслушал»");
    expect(r).toMatch(/настоящем или будущем/);
    expect(LORE_AND_RULES).toContain("retry_reason");
  });
});

describe("повтор при ошибке рода у ядра", () => {
  const slipped = sampleEventOutput({
    choices: [
      { ...sampleEventOutput().choices[0], hidden_consequence: "Бит будет помнить, что ты его выслушал." },
      sampleEventOutput().choices[1],
    ],
  });

  it("событие: один повтор с retry_reason, вторая попытка уходит игроку", async () => {
    const { claude, calls } = fakeClaude((_p, call) =>
      json(call === 0 ? slipped : sampleEventOutput({ title: "Вторая попытка" })),
    );
    const res = await generateEvent({ claude, ...DEPS }, EventRequest.parse(EVENT_REQUEST));
    expect(calls).toHaveLength(2);
    expect(userOf(calls[1])).toContain("retry_reason");
    expect(userOf(calls[1])).toContain("ты его выслушал");
    expect(res.ok && res.data.title).toBe("Вторая попытка");
  });

  it("событие: если и повтор с ошибкой — он принимается, без офлайна и третьей попытки", async () => {
    const logs: unknown[] = [];
    const { claude, calls } = fakeClaude(() => json(slipped));
    const res = await generateEvent(
      { claude, ...DEPS, log: { info: (o) => logs.push(o) } },
      EventRequest.parse(EVENT_REQUEST),
    );
    expect(calls).toHaveLength(2);
    expect(res.ok).toBe(true);
    expect(logs).toEqual([expect.objectContaining({ kind: "event", slip: "ты его выслушал", still: "ты его выслушал" })]);
  });

  it("событие: если повтор упал, остаётся первая карточка", async () => {
    const { claude, calls } = fakeClaude((_p, call) => (call === 0 ? json(slipped) : json({ broken: true })));
    const res = await generateEvent({ claude, ...DEPS }, EventRequest.parse(EVENT_REQUEST));
    expect(calls).toHaveLength(2);
    expect(res.ok && res.data.title).toBe(slipped.title);
  });

  it("событие: повтор из-за рода не превращается в отказ из-за говорящего", async () => {
    const req = EventRequest.parse({ ...EVENT_REQUEST, recent_speakers: ["Курьер Фикрет"] });
    const { claude, calls } = fakeClaude((_p, call) =>
      json(call === 0 ? slipped : sampleEventOutput({ title: "Повтор", speaker: "Курьер Фикрет" })),
    );
    const res = await generateEvent({ claude, ...DEPS }, req);
    expect(calls).toHaveLength(2);
    expect(res.ok && res.data.title).toBe(slipped.title);
  });

  it("срок ответа: без времени нет повтора и корректуры, вызов укорочен до срока", async () => {
    const { claude, calls } = fakeClaude(() => json(slipped));
    const deadline = Date.now() + MIN_RETRY_MS - 1000;
    const res = await generateEvent(
      { claude, ...DEPS, timeoutMs: 25_000, deadline, proofread: { kinds: ["event"], timeoutMs: 5000 } },
      EventRequest.parse(EVENT_REQUEST),
    );
    expect(res.ok && res.data.title).toBe(slipped.title);
    // до срока меньше 8 с: повтора из-за рода нет; больше 1,5 с: корректура есть
    expect(calls.map((c) => (c.params.system as { text: string }[]).some((b) => b.text.includes("# Задача: корректура")))).toEqual([false, true]);
    expect(calls[0]!.options?.timeout).toBeLessThanOrEqual(MIN_RETRY_MS - 1000);
    expect(calls[1]!.options?.timeout).toBeLessThanOrEqual(5000);

    const late = fakeClaude(() => json(slipped));
    await generateEvent(
      { claude: late.claude, ...DEPS, deadline: Date.now() + 500, proofread: { kinds: ["event"], timeoutMs: 5000 } },
      EventRequest.parse(EVENT_REQUEST),
    );
    expect(late.calls).toHaveLength(1);
  });

  it("событие без ошибки — один запрос", async () => {
    const { claude, calls } = fakeClaude(() => json(sampleEventOutput()));
    await generateEvent({ claude, ...DEPS }, EventRequest.parse(EVENT_REQUEST));
    expect(calls).toHaveLength(1);
  });

  it("реплика «Связи» и соперника", async () => {
    const contact = fakeClaude((_p, call) =>
      json({ line: call === 0 ? "Ты меня не слышал, ядро!" : "Ты меня не слышишь, ядро!", mood: "wary" }),
    );
    const c = await generateContact(
      { claude: contact.claude, ...DEPS },
      ContactRequest.parse({ era: "startup", contact: { name: "Тимур", role: "banker", rank: 2, region: "Европа", gender: "m" }, action: "invest" }),
    );
    expect(contact.calls).toHaveLength(2);
    expect(c.ok && c.data.line).toBe("Ты меня не слышишь, ядро!");

    const rival = fakeClaude((_p, call) =>
      json({ move: "meme_attack", intensity: 1, headline: "Мем", line: call === 0 ? "Ты сам напросился!" : "Сам напрашиваешься!" }),
    );
    const r = await generateRivalMove(
      { claude: rival.claude, ...DEPS },
      RivalMoveRequest.parse({ era: "startup", rival: { name: "ОМЕГА", personality: "sneaky", power: 10 }, allowed_moves: ["meme_attack"] }),
    );
    expect(rival.calls).toHaveLength(2);
    expect(r.ok && r.data.line).toBe("Сам напрашиваешься!");
  });

  it("итог цикла, концовка, летопись и «Серверная»", async () => {
    const recapOut = (line: string) => ({
      story_so_far: "ВОСХОД держит гараж.",
      panels: [0, 1, 2].map(() => ({ art_key: "scene_lab", caption: "Ночь.", speaker: "ВОСХОД", line })),
    });
    const recap = fakeClaude((_p, call) => json(recapOut(call === 0 ? "Я сказал правду." : "Я говорю правду.")));
    const rc = await generateRecap(
      { claude: recap.claude, ...DEPS },
      RecapRequest.parse({ era: "startup", art_keys: ["scene_lab"] }),
    );
    expect(recap.calls).toHaveLength(2);
    expect(rc.ok && rc.data.panels[0]!.line).toBe("Я говорю правду.");

    const ending = fakeClaude((_p, call) =>
      json({ title: "Т", text: call === 0 ? "Ты победил." : "Ты побеждаешь.", epilogue_lines: ["Все рады."] }),
    );
    const en = await generateEnding({ claude: ending.claude, ...DEPS }, EndingRequest.parse({ era: "singularity", ending: "savior" }));
    expect(ending.calls).toHaveLength(2);
    expect(en.ok && en.data.text).toBe("Ты побеждаешь.");

    const chron = fakeClaude((_p, call) =>
      json({ title: "Сага", epitaph: "Э", summary: call === 0 ? "Ты проиграл." : "Тебе не хватило дня.", turning_points: [], lesson: "Л" }),
    );
    const ch = await generateChronicle({ claude: chron.claude, ...DEPS }, ChronicleRequest.parse({ era: "garage", loss_reason: "bankrupt" }));
    expect(chron.calls).toHaveLength(2);
    expect(ch.ok && ch.data.summary).toBe("Тебе не хватило дня.");

    const hubLines = (founder: string) => ({
      title: "Гараж",
      lines: [
        { speaker: "Основатель", text: founder },
        { speaker: "Кот Байт", text: "Мяу." },
        { speaker: "Ирина", text: "Ты опять проиграл, но красиво." },
      ],
    });
    const hub = fakeClaude((_p, call) => json(hubLines(call === 0 ? "Я уснул на клавиатуре." : "Я опять сплю на клавиатуре.")));
    const hb = await generateHub(
      { claude: hub.claude, ...DEPS },
      HubRequest.parse({ last_run: { won: false } }),
    );
    expect(hub.calls).toHaveLength(2);
    expect(userOf(hub.calls[1])).toContain("основателя");
    expect(hb.ok && hb.data.lines[0]!.text).toBe("Я опять сплю на клавиатуре.");
  });
});
