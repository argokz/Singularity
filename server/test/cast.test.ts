import { describe, expect, it } from "vitest";
import { castProblem, castRegex, hubSpeakers } from "../src/story.js";

const KZ = ["Динара Сейтказиева", "Ерлан Жумабаев", "Камила Абенова"];

describe("герои кампании по стране игрока", () => {
  it("узнаёт имена страны в любом падеже", () => {
    const re = castRegex(KZ);
    expect(re.test("Встреча с Динарой у остановки")).toBe(true);
    expect(re.test("Письмо от Ерлана Жумабаева")).toBe(true);
    expect(re.test("Камиле Абеновой не ответили")).toBe(true);
    expect(re.test("Ирина Ланская зовёт в пилот")).toBe(false);
    expect(re.test("Обычный день в гараже")).toBe(false);
  });

  it("непрошеный герой страны — проблема карточки, приглашённый — нет", () => {
    const out = { speaker: "Ерлан Жумабаев", title: "Сделка", text: "Деньги есть." };
    expect(castProblem(out, { recent_speakers: [], cast: [], cast_names: KZ })).toMatch(/без приглашения/);
    expect(castProblem(out, { recent_speakers: [], cast: [{ name: "Ерлан Жумабаев" }], cast_names: KZ })).toBeNull();
  });

  it("без имён от клиента действуют исходные герои", () => {
    const out = { speaker: "Марк Седов", title: "Сделка", text: "" };
    expect(castProblem(out, { recent_speakers: [], cast: [] })).toMatch(/без приглашения/);
  });

  it("корейские и японские короткие имена не дают ложных срабатываний", () => {
    const re = castRegex(["Пак Мин Ён", "Ли Джун Хо", "Ким Со Хи"]);
    expect(re.test("Линия метро открыта")).toBe(false);
  });

  it("в «Серверной» говорят герои страны последней партии", () => {
    expect(hubSpeakers(["Динара", "Ерлан", "Камила"])).toEqual(["Основатель", "Кот Байт", "Динара", "Ерлан", "Камила"]);
    expect(hubSpeakers([])).toContain("Ирина");
  });
});
