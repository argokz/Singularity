import { describe, expect, it } from "vitest";
import { LORE_AND_RULES, TASK_EVENT, TASK_TURING } from "../src/prompts.js";
import { EventOutput, EventRequest, TuringRequest } from "../src/schemas.js";
import {
  castProblem,
  finishEvent,
  focusSpeaker,
  generateEvent,
  generateTuring,
  personaGender,
  turingGenderProblem,
  withFocusSpeaker,
  wrongGenderPast,
} from "../src/story.js";
import { EVENT_REQUEST, fakeClaude, json, sampleEventOutput } from "./helpers.js";

const DEPS = { timeoutMs: 1000, random: () => 0.9 };

function round(question: string, texts: [string, string, string], reactions: [string, string, string] = ["Верю.", "Хм.", "Ну-ну."]) {
  return {
    judge_name: "Зинаида Петровна",
    judge_persona: "Бабушка-программистка",
    question,
    options: texts.map((text, i) => ({ text, humanlike: [80, 10, 50][i], reaction: reactions[i] })),
    best_index: 0,
  };
}

describe("personaGender: пол «человеческого образа» в «Тесте Тьюринга»", () => {
  it("явно женское или мужское имя ядра решает само", () => {
    expect(personaGender("Алиса", 1)).toBe("f");
    expect(personaGender("Алиса", 2)).toBe("f");
    expect(personaGender("Нейра", 7)).toBe("f");
    expect(personaGender("Alisa", 7)).toBe("f");
    expect(personaGender("Джарвис", 1)).toBe("m");
    expect(personaGender("Джарвис", 2)).toBe("m");
    expect(personaGender("Кибер-Вася", 3)).toBe("m");
    expect(personaGender("Никита", 3)).toBe("m");
    expect(personaGender("Илья", 3)).toBe("m");
  });

  it("имя капсом или без рода — хеш сида: стабильно в забеге, разное между забегами", () => {
    for (const seed of [1, 42, 99_999]) {
      expect(personaGender("ВОСХОД", seed)).toBe(personaGender("ВОСХОД", seed));
    }
    const seen = new Set(Array.from({ length: 40 }, (_, i) => personaGender("ВОСХОД", i)));
    expect(seen).toEqual(new Set(["f", "m"]));
    const unisex = new Set(Array.from({ length: 40 }, (_, i) => personaGender("Саша", i)));
    expect(unisex).toEqual(new Set(["f", "m"]));
    // без сида (старый клиент) — всё равно детерминированно
    expect(personaGender("ВОСХОД")).toBe(personaGender("ВОСХОД"));
  });
});

describe("wrongGenderPast: «я/ты» с формой не того рода", () => {
  it("женский образ: ловит мужские формы", () => {
    expect(wrongGenderPast("Я вчера опоздал на автобус", "я", "f")).toBe("Я вчера опоздал");
    expect(wrongGenderPast("Ну, я бы не стал так делать", "я", "f")).toBe("я бы не стал");
    expect(wrongGenderPast("Я, наверное, забыл ключи", "я", "f")).toBe("Я, наверное, забыл");
    expect(wrongGenderPast("А ты сам пробовал?", "ты", "f")).toBe("ты сам");
    expect(wrongGenderPast("Ты что, проспал?", "ты", "f")).toBe("Ты что, проспал");
    expect(wrongGenderPast("Я не мог уснуть", "я", "f")).toBe("Я не мог");
    expect(wrongGenderPast("Я так рад!", "я", "f")).toBe("Я так рад");
  });

  it("женский образ: женские формы и настоящее время в порядке", () => {
    expect(wrongGenderPast("Я вчера опоздала на автобус", "я", "f")).toBeNull();
    expect(wrongGenderPast("Я бы не стала так делать, сама виновата", "я", "f")).toBeNull();
    expect(wrongGenderPast("Ты стоишь в очереди, а перед тобой кот", "ты", "f")).toBeNull();
    expect(wrongGenderPast("Я пол мою по субботам", "я", "f")).toBeNull();
    expect(wrongGenderPast("Я один раз опоздала на поезд", "я", "f")).toBeNull();
    expect(wrongGenderPast("Ты один дома?", "ты", "f")).toBe("Ты один");
  });

  it("мужской образ: ловит женские формы", () => {
    expect(wrongGenderPast("Я съела всё печенье", "я", "m")).toBe("Я съела");
    expect(wrongGenderPast("Ты тоже рада?", "ты", "m")).toBe("Ты тоже рада");
    expect(wrongGenderPast("Ты так испугалась?", "ты", "m")).toBe("Ты так испугалась");
    expect(wrongGenderPast("Я съел всё печенье", "я", "m")).toBeNull();
    expect(wrongGenderPast("Я глава семьи по субботам", "я", "m")).toBeNull();
  });

  it("проверяет только нужное местоимение", () => {
    expect(wrongGenderPast("Ты опоздал", "я", "f")).toBeNull();
    expect(wrongGenderPast("Я опоздал", "ты", "f")).toBeNull();
    expect(wrongGenderPast("Тыква опоздал", "ты", "f")).toBeNull();
  });
});

describe("turingGenderProblem", () => {
  it("«я» судьи в реакции не проверяется: его пол знает только модель", () => {
    const r = round("Что ты ешь на завтрак?", ["Кашу.", "Калории: 400.", "Ничего."], ["Я тоже опоздала!", "Хм.", "Ну-ну."]);
    expect(turingGenderProblem(r, "m")).toBeNull();
  });

  it("ловит «ты» в вопросе и реакции и «я» в вариантах", () => {
    expect(turingGenderProblem(round("Ты когда-нибудь опоздал на поезд?", ["Да.", "Нет.", "Ой."]), "f")).toBe("Ты когда-нибудь опоздал");
    expect(turingGenderProblem(round("Что на завтрак?", ["Кашу.", "Калории.", "Ничего."], ["Ты сама так решила?", "Хм.", "Ну."]), "m")).toBe("Ты сама");
    expect(turingGenderProblem(round("Что на завтрак?", ["Я съел кашу.", "Калории.", "Ничего."]), "f")).toBe("Я съел");
    expect(turingGenderProblem(round("Что на завтрак?", ["Я съела кашу.", "Калории.", "Ничего."]), "f")).toBeNull();
  });
});

describe("generateTuring: пол образа", () => {
  it("передаёт persona.gender, run_seed не обязателен, имя ядра модели не уходит", async () => {
    const { claude, calls } = fakeClaude(() => json(round("Что ты ешь на завтрак?", ["Кашу.", "Калории: 400.", "Ничего."])));
    const res = await generateTuring({ claude, ...DEPS }, TuringRequest.parse({ era: "garage", ai_name: "Алиса" }));
    expect(res.ok).toBe(true);
    expect(calls).toHaveLength(1);
    const user = calls[0]!.params.messages[0]!.content as string;
    expect(user).toContain('"gender": "f"');
    expect(user).not.toContain("Алиса");
    expect(user).not.toContain("retry_reason");
  });

  it("мусорный run_seed игнорируется, целый — принимается", () => {
    expect(TuringRequest.parse({ era: "garage", run_seed: "abc" }).run_seed).toBeUndefined();
    expect(TuringRequest.parse({ era: "garage", run_seed: 1.5 }).run_seed).toBeUndefined();
    expect(TuringRequest.parse({ era: "garage", run_seed: 77 }).run_seed).toBe(77);
  });

  it("при ошибке рода переспрашивает один раз и отдаёт вторую попытку", async () => {
    const { claude, calls } = fakeClaude((_p, call) =>
      json(
        call === 0
          ? round("Ты когда-нибудь опоздал на поезд?", ["Да.", "Нет.", "Ой."])
          : round("Ты когда-нибудь опаздывала на поезд?", ["Да, однажды проспала.", "Нет.", "Ой."]),
      ),
    );
    const res = await generateTuring({ claude, ...DEPS }, TuringRequest.parse({ era: "garage", ai_name: "Алиса" }));
    expect(calls).toHaveLength(2);
    expect(calls[1]!.params.messages[0]!.content as string).toContain("retry_reason");
    expect(calls[1]!.params.messages[0]!.content as string).toContain("Ты когда-нибудь опоздал");
    expect(res.ok && res.data.question).toBe("Ты когда-нибудь опаздывала на поезд?");
  });

  it("если вторая попытка упала, остаётся первая", async () => {
    const { claude, calls } = fakeClaude((_p, call) =>
      call === 0 ? json(round("Ты опоздал?", ["Да.", "Нет.", "Ой."])) : json({ broken: true }),
    );
    const res = await generateTuring({ claude, ...DEPS }, TuringRequest.parse({ era: "garage", ai_name: "Алиса" }));
    expect(calls.length).toBeGreaterThanOrEqual(2);
    expect(res.ok && res.data.question).toBe("Ты опоздал?");
  });
});

describe("говорящий карточек agent и contact — герой из focus", () => {
  const agentReq = { ...EVENT_REQUEST, kind_hint: "agent", focus: { name: "Ника", gender: "f", class: "hacker" } };

  it("focusSpeaker только для agent и contact", () => {
    expect(focusSpeaker(agentReq)).toBe("Ника");
    expect(focusSpeaker({ kind_hint: "contact", focus: { name: "Арман Сеитов" } })).toBe("Арман Сеитов");
    expect(focusSpeaker({ kind_hint: "region", focus: { region: "Европа" } })).toBeNull();
    expect(focusSpeaker({ kind_hint: "agent", focus: {} })).toBeNull();
    expect(focusSpeaker({ focus: { name: "Ника" } })).toBeNull();
  });

  it("чужой говорящий заменяется именем героя, «Хакер Ника» остаётся", () => {
    expect(withFocusSpeaker("Курьер Фикрет", "Ника")).toBe("Ника");
    expect(withFocusSpeaker("Хакер Ника", "Ника")).toBe("Хакер Ника");
    expect(withFocusSpeaker("Агент Ника", "Ника")).toBe("Агент Ника");
    expect(withFocusSpeaker("Никанор", "Ника")).toBe("Ника");
    expect(withFocusSpeaker("Курьер Пончик на самокате", "Арман Сеитов")).toBe("Арман Сеитов");
    expect(withFocusSpeaker("Охранник Бо", null)).toBe("Охранник Бо");
  });

  it("finishEvent ставит героя в speaker, у других типов не трогает", () => {
    const out = EventOutput.parse(sampleEventOutput({ speaker: "Курьер Фикрет" }));
    const agent = finishEvent(out, EventRequest.parse(agentReq), false);
    expect(agent.ok && agent.data.speaker).toBe("Ника");
    const region = finishEvent(out, EventRequest.parse({ ...EVENT_REQUEST, kind_hint: "region", focus: { region: "Европа" } }), false);
    expect(region.ok && region.data.speaker).toBe("Курьер Фикрет");
  });

  it("недавно говоривший герой focus — не повтор", () => {
    const out = { speaker: "Хакер Ника", title: "Идея", text: "Ника придумала." };
    expect(castProblem(out, { recent_speakers: ["Хакер Ника"], cast: [], kind_hint: "agent", focus: { name: "Ника" } })).toBeNull();
    expect(castProblem(out, { recent_speakers: ["Хакер Ника"], cast: [], kind_hint: "region", focus: {} })).toMatch(/повтор/);
  });

  it("generateEvent не тратит повторную попытку на повтор героя focus", async () => {
    const { claude, calls } = fakeClaude(() => json(sampleEventOutput({ speaker: "Курьер Фикрет" })));
    const res = await generateEvent(
      { claude, ...DEPS },
      EventRequest.parse({ ...agentReq, recent_speakers: ["Ника", "Курьер Фикрет"] }),
    );
    expect(calls).toHaveLength(1);
    expect(res.ok && res.data.speaker).toBe("Ника");
  });
});

describe("промпты рассказчика", () => {
  it("Тьюринг: пол образа вместо «род неизвестен», одна точка зрения в вопросе", () => {
    expect(TASK_TURING).toContain("persona.gender");
    expect(TASK_TURING).not.toContain("Род ИИ игрока неизвестен");
    expect(TASK_TURING).toContain("а не «Ты стоишь в очереди… а передо мной…»");
    expect(TASK_TURING).toContain("retry_reason");
    // общее правило для рассказчика остаётся
    expect(LORE_AND_RULES).toContain("не пиши в прошедшем времени с родовым окончанием");
  });

  it("регионы с «на/с», азарт без азартных игр, говорящий agent/contact", () => {
    expect(LORE_AND_RULES).toContain("«с Ближнего Востока»");
    expect(LORE_AND_RULES).toContain("Не «в Ближнем Востоке» и не «из Ближнего Востока»");
    expect(LORE_AND_RULES).toContain("никаких казино, рулетки, ставок");
    expect(LORE_AND_RULES).toContain("Не своди регион к штампам");
    expect(TASK_EVENT).toContain("Для agent и contact speaker — сам герой из focus");
  });
});
