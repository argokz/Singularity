import { describe, expect, it } from "vitest";
import { parsePartialJson, trimAtPath, trimPartialWord } from "../src/partialJson.js";

const full = JSON.stringify({
  judge_name: "Капитан \"Гриша\"",
  judge_persona: "Ходил в море\n30 лет",
  question: "Что ты ел на завтрак? \u{1F373}",
  options: [
    { text: "Кашу", humanlike: 70, reaction: "Ага" },
    { text: "Электричество", humanlike: 5, reaction: "Хм" },
  ],
  best_index: 0,
  ok: true,
  none: null,
});

describe("parsePartialJson", () => {
  it("на любом префиксе даёт значение, совместимое с полным ответом", () => {
    const whole = JSON.parse(full) as Record<string, unknown>;
    let last: unknown = undefined;
    for (let k = 0; k <= full.length; k++) {
      const r = parsePartialJson(full.slice(0, k));
      if (!r) continue;
      const v = r.value as Record<string, unknown>;
      expect(typeof v).toBe("object");
      // каждое законченное поле совпадает с итоговым
      for (const [key, val] of Object.entries(v)) {
        if (r.partialPath?.[0] === key) continue;
        if (key === "options") continue;
        expect(val).toEqual(whole[key]);
      }
      last = r.value;
    }
    expect(last).toEqual(whole);
  });

  it("недописанную строку-значение отдаёт с путём, ключ и число — отбрасывает", () => {
    expect(parsePartialJson('{"question":"Вы когда-ниб')).toEqual({
      value: { question: "Вы когда-ниб" },
      partialPath: ["question"],
    });
    expect(parsePartialJson('{"a":"x","que')?.value).toEqual({ a: "x" });
    expect(parsePartialJson('{"a":"x","n":12')?.value).toEqual({ a: "x" });
    expect(parsePartialJson('{"a":"x","n":12,')?.value).toEqual({ a: "x", n: 12 });
    expect(parsePartialJson('{"o":[{"text":"Ка')).toEqual({
      value: { o: [{ text: "Ка" }] },
      partialPath: ["o", 0, "text"],
    });
  });

  it("не рвёт экранирование посередине", () => {
    expect(parsePartialJson('{"q":"ab\\')?.value).toEqual({ q: "ab" });
    expect(parsePartialJson('{"q":"ab\\u04')?.value).toEqual({ q: "ab" });
    expect(parsePartialJson('{"q":"ab\\u0416c')?.value).toEqual({ q: "abЖc" });
    expect(parsePartialJson('{"q":"a\\"b')?.value).toEqual({ q: 'a"b' });
  });

  it("мусор и пустая строка — null", () => {
    expect(parsePartialJson("")).toBeNull();
    expect(parsePartialJson("  ")).toBeNull();
    expect(parsePartialJson("}")).toBeNull();
    expect(parsePartialJson("Конечно! {")).toBeNull();
  });
});

describe("trimPartialWord / trimAtPath", () => {
  it("убирает только оборванное слово", () => {
    expect(trimPartialWord("Вы когда-ниб")).toBe("Вы когда-");
    expect(trimPartialWord("Вы когда-нибудь ")).toBe("Вы когда-нибудь");
    expect(trimPartialWord("Слово")).toBe("");
    expect(trimAtPath({ o: [{ t: "раз два" }, { t: "три" }] }, ["o", 0, "t"])).toEqual({ o: [{ t: "раз" }, { t: "три" }] });
    expect(trimAtPath({ a: "раз два" }, null)).toEqual({ a: "раз два" });
  });
});
