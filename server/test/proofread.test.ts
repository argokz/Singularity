import Anthropic from "@anthropic-ai/sdk";
import { describe, expect, it } from "vitest";
import { DEFAULT_PROOFREAD_KINDS, parseProofread, PROOFREAD_KINDS } from "../src/config.js";
import { TASK_PROOFREAD } from "../src/prompts.js";
import { applyEdits, editDistance, proofreadTexts, rejectEdit } from "../src/proofread.js";
import { EventRequest, RecapRequest, TuringRequest } from "../src/schemas.js";
import { gendersOf, generateEvent, generateRecap, generateTuring } from "../src/story.js";
import { EVENT_REQUEST, fakeClaude, json, sampleEventOutput } from "./helpers.js";

const DEPS = { timeoutMs: 1000, random: () => 0.9 };
const ON = { kinds: [...DEFAULT_PROOFREAD_KINDS], timeoutMs: 4321 };

function systemText(params: { system?: unknown }): string {
  return (params.system as { text: string }[]).map((b) => b.text).join("\n");
}

/** Раунд из плейтеста: падеж в вопросе («в кармане старую зимнюю куртку»). */
const T8 = {
  judge_name: "Профессор Игнатий Вольф",
  judge_persona: "Старый лингвист, двадцать лет ловит ботов на мелочах.",
  question: "Ты нашла в кармане старую зимнюю куртку и забытую записку без подписи. Что в ней написано?",
  options: [
    { text: "Вероятность приятного содержания записки составляет 73%.", humanlike: 8, reaction: "Семьдесят три процента? Так считают только калькуляторы." },
    { text: "Там написано „купить молока“, и я смеюсь.", humanlike: 93, reaction: "Ха! Молоко, которое ждало с зимы." },
    { text: "Наверное, там список дел. Я бы удивилась.", humanlike: 55, reaction: "Хм, звучит прилично, но осторожно." },
  ],
  best_index: 1,
};

describe("rejectEdit / applyEdits: правки применяются только точечные", () => {
  const text = "Ты нашла в кармане старую зимнюю куртку и записку на 3 строки.";

  it("принимает исправление падежа", () => {
    const e = { key: "q", from: "в кармане старую зимнюю куртку", to: "в кармане старой зимней куртки" };
    expect(rejectEdit(text, e)).toBeNull();
    const r = applyEdits({ q: text }, [e]);
    expect(r.texts.q).toBe("Ты нашла в кармане старой зимней куртки и записку на 3 строки.");
    expect(r.applied).toHaveLength(1);
  });

  it("отбрасывает подозрительное", () => {
    expect(rejectEdit(text, { key: "q", from: "на 3 строки", to: "на 4 строки" })).toBe("меняются числа");
    expect(rejectEdit(text, { key: "q", from: "Ты нашла", to: "Марина нашла" })).toBe("новое имя");
    expect(rejectEdit(text, { key: "q", from: "куртку", to: "куртку" })).toBe("пустая правка");
    expect(rejectEdit(text, { key: "q", from: "в рюкзаке", to: "в рюкзаке старом" })).toBe("фрагмента нет в тексте");
    expect(rejectEdit("все и все", { key: "q", from: "все", to: "всё" })).toBe("фрагмент встречается не один раз");
    expect(rejectEdit(text, { key: "q", from: "старую зимнюю куртку", to: "новый летний плащ" })).toBe("переписан фрагмент");
    expect(rejectEdit(text, { key: "q", from: "куртку", to: "куртку и шарф и шапку" })).toBe("меняется число слов");
    expect(rejectEdit(text, { key: "q", from: "записку", to: "«записку»" })).toBe("меняются кавычки");
    expect(rejectEdit(undefined, { key: "x", from: "a", to: "b" })).toBe("нет такого ключа");
    // из живой проверки: обрывок слова в from дал «ванильюлью»
    const vanilla = "Теперь в дата-центрах пахнет ванилью. Твоё ядро заботливое.";
    expect(rejectEdit(vanilla, { key: "text", from: "пахнет вани", to: "пахнет ванилью" })).toBe("обрывок слова");
    expect(rejectEdit(vanilla, { key: "text", from: "анилью", to: "анилью!" })).toBe("обрывок слова");
    expect(applyEdits({ text: vanilla }, [{ key: "text", from: "пахнет вани", to: "пахнет ванилью" }]).texts.text).toBe(vanilla);
    expect(rejectEdit(vanilla, { key: "text", from: "ванилью.", to: "ванилью!" })).toBeNull();
  });

  it("не меняет смысл: отрицания, больше/меньше, значения числительных", () => {
    const t = "Павел помог, и денег стало больше. Двое агентов ушли к ним.";
    expect(rejectEdit(t, { key: "t", from: "Павел помог", to: "Павел не помог" })).toBe("меняется смысл");
    expect(rejectEdit(t, { key: "t", from: "стало больше", to: "стало меньше" })).toBe("меняется смысл");
    expect(rejectEdit(t, { key: "t", from: "Двое агентов", to: "Трое агентов" })).toBe("меняется смысл");
    // грамматика при том же значении проходит
    expect(rejectEdit("Нет двое агентов.", { key: "t", from: "двое агентов", to: "двух агентов" })).toBeNull();
    expect(rejectEdit("Всё пришли.", { key: "t", from: "Всё пришли", to: "Все пришли" })).toBeNull();
    expect(rejectEdit("Это не правильно.", { key: "t", from: "не правильно", to: "неправильно" })).toBeNull();
  });

  it("чужой ключ и лишние правки не применяются", () => {
    const r = applyEdits({ q: "один два" }, [
      { key: "zz", from: "один", to: "одна" },
      { key: "__proto__", from: "один", to: "одна" },
    ]);
    expect(r.texts).toEqual({ q: "один два" });
    expect(r.rejected.map((x) => x.why)).toEqual(["нет такого ключа", "нет такого ключа"]);
  });

  it("editDistance", () => {
    expect(editDistance("рассеянна", "рассеянная")).toBe(1);
    expect(editDistance("", "абв")).toBe(3);
  });
});

describe("proofreadTexts", () => {
  it("та же модель, что у вида запроса, свой промпт, таймаут корректора", async () => {
    const { claude, calls } = fakeClaude(() => json({ edits: [] }), "claude-sonnet-5-5", { turing: "claude-sonnet-5-5-turing" });
    const r = await proofreadTexts({ claude, kind: "turing", timeoutMs: 777 }, { q: "Привет." }, { persona_gender: "f" });
    expect(r.applied).toEqual([]);
    expect(calls).toHaveLength(1);
    expect(calls[0]!.params.model).toBe("claude-sonnet-5-5-turing");
    expect(systemText(calls[0]!.params)).toContain(TASK_PROOFREAD);
    expect(calls[0]!.options?.timeout).toBe(777);
    const user = calls[0]!.params.messages[0]!.content as string;
    expect(user).toContain('"persona_gender": "f"');
    expect(user).toContain("Привет.");
  });

  it("таймаут, отказ или мусор — исходные тексты", async () => {
    const timeout = fakeClaude(() => {
      throw new Anthropic.APIConnectionTimeoutError();
    });
    const a = await proofreadTexts({ claude: timeout.claude, kind: "event", timeoutMs: 10 }, { q: "текст" });
    expect(a).toMatchObject({ texts: { q: "текст" }, failed: "timeout", applied: [] });

    const broken = fakeClaude(() => json({ nope: 1 }));
    const b = await proofreadTexts({ claude: broken.claude, kind: "event", timeoutMs: 10 }, { q: "текст" });
    expect(b).toMatchObject({ texts: { q: "текст" }, failed: "invalid_output" });
  });

  it("пустые тексты не отправляет", async () => {
    const { claude, calls } = fakeClaude(() => json({ edits: [] }));
    const r = await proofreadTexts({ claude, kind: "event", timeoutMs: 10 }, { q: " " });
    expect(calls).toHaveLength(0);
    expect(r.texts).toEqual({ q: " " });
  });
});

describe("корректура в эндпоинтах", () => {
  it("Тьюринг: правка падежа доходит до игрока, второй запрос — корректор", async () => {
    const { claude, calls } = fakeClaude((_p, call) =>
      json(
        call === 0
          ? T8
          : { edits: [{ key: "question", from: "в кармане старую зимнюю куртку", to: "в кармане старой зимней куртки" }] },
      ),
    );
    const res = await generateTuring({ claude, ...DEPS, proofread: ON }, TuringRequest.parse({ era: "garage", ai_name: "Алиса" }));
    expect(calls).toHaveLength(2);
    expect(systemText(calls[1]!.params)).toContain(TASK_PROOFREAD);
    expect(calls[1]!.params.model).toBe(calls[0]!.params.model);
    expect(res.ok && res.data.question).toBe(
      "Ты нашла в кармане старой зимней куртки и забытую записку без подписи. Что в ней написано?",
    );
    // всё остальное без изменений
    expect(res.ok && res.data.options.map((o) => o.humanlike)).toEqual([8, 93, 55]);
  });

  it("корректор выключен для вида — один запрос", async () => {
    const { claude, calls } = fakeClaude(() => json(T8));
    await generateTuring({ claude, ...DEPS, proofread: { kinds: ["event"], timeoutMs: 100 } }, TuringRequest.parse({ era: "garage", ai_name: "Алиса" }));
    expect(calls).toHaveLength(1);
  });

  it("событие: правит только тексты, эффекты и поля карточки не трогает; род героев уходит корректору", async () => {
    const out = sampleEventOutput({ text: "Мира, как всегда рассеянна, пришла в лабораторию с двумя носками." });
    const { claude, calls } = fakeClaude((_p, call) =>
      json(call === 0 ? out : { edits: [{ key: "text", from: "как всегда рассеянна,", to: "как всегда рассеянная," }, { key: "title", from: "Журналистка", to: "Журналист Пётр" }] }),
    );
    const req = EventRequest.parse({ ...EVENT_REQUEST, world: { agents: [{ name: "Мира", gender: "f" }] } });
    const res = await generateEvent({ claude, ...DEPS, proofread: ON }, req);
    expect(calls).toHaveLength(2);
    expect(calls[1]!.params.messages[0]!.content as string).toContain('"Мира": "f"');
    expect(res.ok && res.data.text).toBe("Мира, как всегда рассеянная, пришла в лабораторию с двумя носками.");
    expect(res.ok && res.data.title).toBe(out.title);
    expect(res.ok && res.data.choices[0]!.effects).toEqual({ influence: 5, morality: 6, public_trust_ai: 2 });
  });

  it("событие: таймаут корректора — карточка как есть", async () => {
    const out = sampleEventOutput();
    const { claude, calls } = fakeClaude((_p, call) => {
      if (call === 0) return json(out);
      throw new Anthropic.APIConnectionTimeoutError();
    });
    const res = await generateEvent({ claude, ...DEPS, proofread: ON }, EventRequest.parse(EVENT_REQUEST));
    expect(calls).toHaveLength(2);
    expect(calls[1]!.options?.timeout).toBe(4321);
    expect(res.ok && res.data.text).toBe(out.text);
  });

  it("итог цикла: правка в подписи панели", async () => {
    const recap = {
      story_so_far: "Бит и Ника в ссоре из-за мемами.",
      panels: [0, 1, 2].map((i) => ({ art_key: "scene_lab", caption: `Кадр ${i + 1}.`, speaker: "Ника", line: "Ну и ладно!" })),
    };
    const { claude } = fakeClaude((_p, call) =>
      json(call === 0 ? recap : { edits: [{ key: "story_so_far", from: "из-за мемами", to: "из-за мемов" }] }),
    );
    const res = await generateRecap({ claude, ...DEPS, proofread: ON }, RecapRequest.parse({ era: "startup", art_keys: ["scene_lab"] }));
    expect(res.ok && res.data.story_so_far).toBe("Бит и Ника в ссоре из-за мемов.");
    expect(res.ok && res.data.panels.map((p) => p.caption)).toEqual(["Кадр 1.", "Кадр 2.", "Кадр 3."]);
  });

  it("правка, которая вносит род ядра, отбрасывается целиком", async () => {
    const out = sampleEventOutput({ text: "Мира рада, что ты выслушиваешь её идею про носки." });
    const logs: unknown[] = [];
    const { claude } = fakeClaude((_p, call) =>
      json(call === 0 ? out : { edits: [{ key: "text", from: "ты выслушиваешь", to: "ты выслушал" }] }),
    );
    const res = await generateEvent(
      { claude, ...DEPS, proofread: ON, log: { info: (o, m) => logs.push([m, o]) } },
      EventRequest.parse(EVENT_REQUEST),
    );
    expect(res.ok && res.data.text).toBe(out.text);
    expect(logs).toContainEqual(["proofread_discarded", expect.objectContaining({ slip: "ты выслушал" })]);
  });

  it("gendersOf собирает род из агентов, героев и focus", () => {
    expect(gendersOf([{ name: "Ника", gender: "f" }, { name: "Бит" }], { name: "Тимур", gender: "m" }, "мусор")).toEqual({
      Ника: "f",
      Тимур: "m",
    });
  });
});

describe("PROOFREAD", () => {
  it("по умолчанию — event, turing, recap, ending", () => {
    expect(parseProofread(undefined)).toEqual(["event", "turing", "recap", "ending"]);
    expect(parseProofread("on")).toEqual(["event", "turing", "recap", "ending"]);
    expect(parseProofread("off")).toEqual([]);
    expect(parseProofread("0")).toEqual([]);
    expect(parseProofread("all")).toEqual([...PROOFREAD_KINDS]);
    expect(parseProofread("turing, ending, news_parody")).toEqual(["turing", "ending"]);
  });
});
