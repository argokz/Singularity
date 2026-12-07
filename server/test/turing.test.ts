import { describe, expect, it } from "vitest";
import { LORE_AND_RULES, TASK_TURING } from "../src/prompts.js";
import { TuringRequest } from "../src/schemas.js";
import { generateTuring, judgeSpeech } from "../src/story.js";
import { fakeClaude, json } from "./helpers.js";

describe("judgeSpeech: реакция судьи — только прямая речь", () => {
  it("снимает «Имя действие: «…»» из плейтеста", () => {
    expect(judgeSpeech("Зинаида смеётся: «Вот! Сначала стесняется, потом просит добавки. Настоящий человек!»", "Зинаида Петровна"))
      .toBe("Вот! Сначала стесняется, потом просит добавки. Настоящий человек!");
  });

  it("снимает подпись с полным именем и с тире", () => {
    expect(judgeSpeech("Зинаида Петровна: «Верю!»", "Зинаида Петровна")).toBe("Верю!");
    expect(judgeSpeech("Гриша — Не верю ни одному роботу.", "Капитан Гриша")).toBe("Не верю ни одному роботу.");
    expect(judgeSpeech("Лиза хихикает: Ха, попался!", "Лиза, 12 лет")).toBe("Ха, попался!");
    expect(judgeSpeech("Лиза хихикает: ха, попался!", "Лиза, 12 лет")).toBe("Ха, попался!");
    expect(judgeSpeech("Зинаида Петровна (смеётся): «Вот!»", "Зинаида Петровна")).toBe("Вот!");
  });

  it("снимает кавычки вокруг всей фразы", () => {
    expect(judgeSpeech("«Хм. Ну допустим.»", "Доцент Кнопкин")).toBe("Хм. Ну допустим.");
    expect(judgeSpeech('"Слишком гладко."', "Доцент Кнопкин")).toBe("Слишком гладко.");
    expect(judgeSpeech("„Верю“", "Доцент Кнопкин")).toBe("Верю");
  });

  it("внутренние цитаты становятся „лапками“, текст не теряется", () => {
    expect(judgeSpeech("Мой внук тоже говорит «ну такое».", "Зинаида Петровна")).toBe("Мой внук тоже говорит „ну такое“.");
    // две цитаты подряд — это не обёртка всей фразы
    expect(judgeSpeech("«Да» и «нет» — вот и весь ответ?", "Доцент Кнопкин")).toBe("„Да“ и „нет“ — вот и весь ответ?");
    // двоеточие внутри речи без имени судьи не трогаем
    expect(judgeSpeech("Внук сказал бы: «ого»", "Зинаида Петровна")).toBe("Внук сказал бы: „ого“");
  });

  it("слово, которое лишь начинается с имени, не считается подписью", () => {
    expect(judgeSpeech("Лизавета бы сказала: да.", "Лиза, 12 лет")).toBe("Лизавета бы сказала: да.");
  });

  it("если после чистки ничего не осталось, возвращает исходный текст", () => {
    expect(judgeSpeech("«»", "Лиза")).toBe("«»");
  });
});

describe("generateTuring", () => {
  it("чистит реакции судьи в ответе", async () => {
    const { claude } = fakeClaude(() =>
      json({
        judge_name: "Зинаида Петровна",
        judge_persona: "Бабушка-программистка",
        question: "Есть будешь?",
        options: [
          { text: "Да, спасибо!", humanlike: 90, reaction: "Зинаида смеётся: «Вот! Настоящий человек!»" },
          { text: "Голоден на 87%.", humanlike: 5, reaction: "«Так-так… Слишком гладко.»" },
          { text: "Ну, если не сложно.", humanlike: 60, reaction: "Хм. Ну допустим." },
        ],
        best_index: 0,
      }),
    );
    const res = await generateTuring({ claude, timeoutMs: 1000, random: () => 0.5 }, TuringRequest.parse({ era: "garage" }));
    expect(res.ok).toBe(true);
    if (!res.ok) return;
    expect(res.data.options.map((o) => o.reaction)).toEqual([
      "Вот! Настоящий человек!",
      "Так-так… Слишком гладко.",
      "Хм. Ну допустим.",
    ]);
  });
});

describe("промпты", () => {
  it("Тьюринг просит только прямую речь судьи", () => {
    expect(TASK_TURING).toContain("только прямая речь судьи");
    expect(TASK_TURING).toContain("без имени в начале");
    expect(TASK_TURING).toContain("без кавычек вокруг");
  });

  it("рассказчик проверяет согласование составных названий", () => {
    expect(LORE_AND_RULES).toContain("согласуй с главным словом по роду и числу");
    expect(LORE_AND_RULES).toContain("а не «местный мастерской-кружок»");
  });
});
