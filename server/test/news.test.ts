import Anthropic from "@anthropic-ai/sdk";
import { afterEach, describe, expect, it } from "vitest";
import { NewsStore } from "../src/db.js";
import { forbiddenTopic, newsId, prepareNews, realBrand, realPersonName } from "../src/news/filter.js";
import { refreshNews, startNewsScheduler } from "../src/news/refresh.js";
import { TASK_NEWS_PARODY, TASK_NEWS_RESEARCH } from "../src/prompts.js";
import { fakeClaude, json, message } from "./helpers.js";

const NOW = new Date("2026-12-03T12:00:00Z");
const fx = { public_trust_ai: 0, regulation: 0, market: 0, tech_level: 0, hype: 0 };
const item = (headline: string, extra: Record<string, unknown> = {}) => ({
  headline,
  headline_en: `EN: ${headline.length}`,
  source: "нейтральный пересказ",
  date: "2026-12-02",
  category: "tech" as const,
  effects: { ...fx, hype: 3 },
  ...extra,
});

describe("отсев запрещённых тем", () => {
  it.each([
    ["Война за чипы: армия дронов на фронте", "война"],
    ["Теракт в аэропорту", "теракт"],
    ["Землетрясение унесло жизни сотен людей", "землетряс"],
    ["В аварии погибли пассажиры", "погиб"],
    ["Умер знаменитый актёр", "умер"],
    ["Хакера арестовали за кражу криптовалюты", "арест"],
    ["Партийный съезд обсудил ИИ", "партийн"],
    ["Выборы в парламент: кандидаты обещают ИИ", "выборы"],
    ["Senate votes on AI bill", "senate"],
    ["Earthquake kills dozens", "earthquake"],
    ["War in the region escalates", "war"],
  ])("«%s» отсеивается", (headline) => {
    expect(forbiddenTopic(headline)).not.toBeNull();
  });

  it.each([
    "Корпорация Гуголь выпустила новую нейросеть",
    "Ракета Элона Маскера вывела на орбиту спутник с котиками",
    "Warner анонсировала сериал по видеоигре",
    "Предупреждение (warning) о новой уязвимости в браузерах",
    "Колонизация Марса: стартап показал теплицу",
    "Умеренный рост рынка видеокарт",
    "Премьера фильма про роботов собрала рекорд",
    "Выборка данных для обучения выросла вдвое",
    "Фронтенд-фреймворк обновился до версии 9",
    "Deadline for the space mission moved",
  ])("«%s» проходит", (headline) => {
    expect(forbiddenTopic(headline)).toBeNull();
  });

  it("настоящие имена ловятся, пародийные — нет", () => {
    expect(realPersonName("Илон Маск запустил ракету")).toBe("маск");
    expect(realPersonName("Elon Musk launches rocket")).toBe("musk");
    expect(realPersonName("Элон Маскер запустил ракету")).toBeNull();
    expect(realPersonName("Хакер в маске взломал холодильник")).toBeNull();
    expect(realPersonName("Сэм Альтмэн показал новую модель")).toBeNull();
  });

  it("ловит настоящие бренды, в том числе транслитом и с номером версии", () => {
    expect(realBrand("НАСА показало новый телескоп")).toBe("наса");
    expect(realBrand("Спотифай подвёл итоги года")).toBe("спотифай");
    expect(realBrand("Вышла модель Qwen4")).toBe("qwen");
    expect(realBrand("Корпорация Гуголь выпустила очки")).toBeNull();
    expect(realBrand("Космоагентство запустило зонд")).toBeNull();
  });
});

describe("prepareNews", () => {
  it("оставляет только безопасные новости, ограничивает эффекты и даёт стабильные id", () => {
    const { kept, dropped } = prepareNews(
      [
        item("Яблокорп показала очки, которые читают мысли котов", { effects: { ...fx, hype: 25, tech_level: -40, market: 2.4 } }),
        item("Взрыв на заводе: погибли рабочие"),
        item("Сэм Альтман пообещал AGI к пятнице"),
        item("Новый мем захватил интернет", { date: "вчера" }),
        item("Стартап продал воздух из серверной", { date: "2027-05-01" }),
        item("Яблокорп показала очки, которые читают мысли котов"),
        item("Блогер-бот назвал всех дебилами, блядь"),
      ],
      NOW,
    );
    expect(kept).toHaveLength(1);
    expect(kept[0]).toMatchObject({
      headline: "Яблокорп показала очки, которые читают мысли котов",
      effects: { hype: 10, tech_level: -10, market: 2 },
      date: "2026-12-02",
    });
    expect(kept[0]!.id).toBe(newsId("2026-12-02", kept[0]!.headline));
    const reasons = dropped.map((d) => d.reason.split(":")[0]);
    expect(reasons).toEqual(expect.arrayContaining(["topic", "real_name", "bad_date", "duplicate", "banned"]));
  });

  it("объединяет пересказы одного источника даже при разных датах и метках", () => {
    const { kept } = prepareNews([
      item("Гуголь показал танцующего робота", {
        source_url: "https://www.example.com/announcements/robot/?utm_source=feed",
      }),
      item("Робот станцевал на презентации", {
        date: "2026-12-01",
        source_url: "https://example.com/announcements/robot#demo",
      }),
    ], NOW);
    expect(kept).toHaveLength(1);
  });

  it("не больше 15 новостей", () => {
    const many = Array.from({ length: 20 }, (_, i) => item(`Робот номер ${i} научился жонглировать`));
    expect(prepareNews(many, NOW).kept).toHaveLength(15);
  });
});

describe("refreshNews (SDK замокан)", () => {
  let store: NewsStore;
  afterEach(() => store?.close());

  it("веб-поиск → пародии → фильтр → SQLite", async () => {
    store = new NewsStore(":memory:");
    const { claude, calls } = fakeClaude((params) => {
      if (params.tools?.length) return message("2026-12-02 | ИИ | Компания показала новую модель.");
      return json({
        items: [
          item("МетаКнига научила ИИ шутить про понедельники", { category: "ai", effects: { ...fx, hype: 6, tech_level: 3 } }),
          item("Теракт в метро"),
        ],
      });
    });
    const result = await refreshNews({ claude, store, model: "claude-opus-5-5", now: () => NOW });
    expect(result).toMatchObject({ ok: true, kept: 1 });

    expect(calls).toHaveLength(2);
    const [research, parody] = calls;
    expect(research!.params.tools).toEqual([{ type: "web_search_20260209", name: "web_search", max_uses: 8 }]);
    expect((research!.params.system as { text: string }[])[1]!.text).toBe(TASK_NEWS_RESEARCH);
    expect(research!.params.output_config?.format).toBeUndefined();
    expect(parody!.params.tools).toBeUndefined();
    expect((parody!.params.system as { text: string }[])[1]!.text).toBe(TASK_NEWS_PARODY);
    expect(parody!.params.output_config?.format?.type).toBe("json_schema");

    const feed = store.latest();
    expect(feed.updated_at).toBe(NOW.toISOString());
    expect(feed.items).toEqual([
      expect.objectContaining({ headline: "МетаКнига научила ИИ шутить про понедельники", category: "ai", effects: { hype: 6, tech_level: 3 } }),
    ]);
    expect(feed.items[0]).not.toHaveProperty("source");
  });

  it("если всё отсеялось или Claude отказал — старая лента не затирается", async () => {
    store = new NewsStore(":memory:");
    store.saveBatch([{ id: "news-old", headline: "Старая новость", source: "", date: "2026-12-01", category: "pop", effects: {} }], "m", NOW);

    const allBad = fakeClaude((p) => (p.tools?.length ? message("текст") : json({ items: [item("Война роботов")] })));
    expect(await refreshNews({ claude: allBad.claude, store, model: "m", now: () => NOW })).toMatchObject({ ok: false, stage: "filter" });

    const refused = fakeClaude(() => message([], "refusal"));
    expect(await refreshNews({ claude: refused.claude, store, model: "m", now: () => NOW })).toMatchObject({ ok: false, stage: "research", reason: "refusal" });

    expect(store.latest().items.map((n) => n.id)).toEqual(["news-old"]);
  });
});

describe("планировщик новостей: повтор после сбоя", () => {
  let store: NewsStore | undefined;
  afterEach(() => store?.close());
  const quiet = { info: () => {}, warn: () => {} };
  const until = async (cond: () => boolean) => {
    for (let i = 0; i < 200 && !cond(); i++) await new Promise((r) => setTimeout(r, 5));
  };

  it("сбой → повтор через паузу → лента обновлена", async () => {
    store = new NewsStore(":memory:");
    let researchCalls = 0;
    const { claude } = fakeClaude((p) => {
      if (p.tools?.length) {
        researchCalls++;
        if (researchCalls === 1) return message([], "refusal");
        return message("2026-12-02 | ИИ | Компания показала новую модель.");
      }
      // планировщик берёт настоящее «сегодня»: новость должна быть свежей
      const today = new Date().toISOString().slice(0, 10);
      return json({ items: [item("МетаКнига научила ИИ шутить про понедельники", { category: "ai", date: today, effects: { ...fx, hype: 6 } })] });
    });
    const stop = startNewsScheduler({ claude, store, model: "m" }, quiet, { retryDelaysMs: [10, 10] });
    await until(() => store!.latest().items.length > 0);
    stop();
    expect(researchCalls).toBe(2);
    expect(store.latest().items).toHaveLength(1);
  });

  it("ошибка ключа не повторяется", async () => {
    store = new NewsStore(":memory:");
    let calls = 0;
    const { claude } = fakeClaude(() => {
      calls++;
      throw new Anthropic.AuthenticationError(401, { error: { message: "bad key" } }, "bad key", new Headers());
    });
    const stop = startNewsScheduler({ claude, store, model: "m" }, quiet, { retryDelaysMs: [5, 5, 5] });
    await new Promise((r) => setTimeout(r, 60));
    stop();
    expect(calls).toBe(1);
  });
});

