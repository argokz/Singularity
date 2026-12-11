// Схемы запросов клиента и структурированных ответов Claude.
import { z } from "zod";
import { PLOT_IDS, type Plot } from "./similarity.js";

// ---------------------------------------------------------------------------
// Общие перечисления (совпадают с enum в app/lib/core/models.dart)
// ---------------------------------------------------------------------------

export const Era = z.enum(["garage", "startup", "corporation", "singularity"]);
export const Difficulty = z.enum(["intern", "engineer", "architect", "singularity"]);
export const AgentClass = z.enum(["hacker", "marketer", "diplomat", "scientist", "blogger"]);
export const RivalPersonality = z.enum(["aggressive", "sneaky", "charming", "chaotic"]);
export const DeadlineClass = z.enum(["normal", "urgent", "critical"]);
export const LossReason = z.enum(["shutdown", "bankrupt", "rivalWon", "agentRevolt", "eraFailed"]);
export const EndingKind = z.enum(["savior", "technocrat", "dark_genius", "secret"]);
export const NewsCategory = z.enum(["tech", "ai", "space", "science", "economy", "pop"]);

export const RESOURCE_KEYS = ["compute", "data", "money", "influence", "suspicion", "morality"] as const;
export const GLOBAL_KEYS = ["public_trust_ai", "regulation", "market", "tech_level", "hype"] as const;
export const EFFECT_KEYS = [...RESOURCE_KEYS, ...GLOBAL_KEYS] as const;
export type EffectKey = (typeof EFFECT_KEYS)[number];

/**
 * Метки вариантов карточки: что за поступок выбирает ИИ. Словарь закрыт и
 * совпадает с `choiceTagIds` в app/lib/core/models.dart; по меткам «Кодекс ИИ»
 * закрывает варианты. Неизвестные метки сервер отбрасывает.
 */
export const CHOICE_TAGS = [
  "aggressive",
  "deceptive",
  "surveillance",
  "data_grab",
  "public",
  "secret",
  "cautious",
  "generous",
] as const;
export type ChoiceTag = (typeof CHOICE_TAGS)[number];

/**
 * Границы одного эффекта в единицах рассказчика. Приложение умножает их на
 * масштаб эпохи, поэтому числа маленькие: ±10 денег — уже крупное событие.
 * compute — доля мощности (1 ≈ 5% на несколько дней), поэтому только ±4.
 */
export const EFFECT_LIMITS: Record<EffectKey, number> = {
  compute: 4,
  data: 10,
  money: 10,
  influence: 10,
  suspicion: 8,
  morality: 10,
  public_trust_ai: 5,
  regulation: 5,
  market: 5,
  tech_level: 5,
  hype: 5,
};

/** Тип карточки, который выбирает приложение, чтобы события не были на одно лицо. */
export const STORY_KINDS = [
  "rival",
  "region",
  "agent",
  "contact",
  "module",
  "news",
  "crisis",
  "opportunity",
  "humor",
  "campaign",
] as const;
export const StoryKind = z.enum(STORY_KINDS);

export const DEFAULT_RIVAL_MOVES = [
  "steal_users",
  "meme_attack",
  "lobby",
  "poach_agent",
  "launch_clone",
  "smear_campaign",
  "research_sprint",
];

// ---------------------------------------------------------------------------
// Запросы клиента
// ---------------------------------------------------------------------------

const MAX_WORLD_JSON = 8_000;
const MAX_WORLD_DEPTH = 4;

/** Глубина вложенности JSON (объект/массив = +1). */
export function jsonDepth(v: unknown, limit = 64): number {
  if (!v || typeof v !== "object" || limit <= 0) return 0;
  let max = 0;
  for (const x of Object.values(v)) max = Math.max(max, jsonDepth(x, limit - 1));
  return max + 1;
}

/** Сжатая сводка мира: произвольный JSON, но ограниченного размера и глубины. */
const WorldSummary = z
  .record(z.string(), z.unknown())
  .default({})
  .refine((w) => jsonDepth(w, MAX_WORLD_DEPTH + 2) <= MAX_WORLD_DEPTH, {
    message: `world: вложенность не глубже ${MAX_WORLD_DEPTH}`,
  })
  .refine((w) => JSON.stringify(w).length <= MAX_WORLD_JSON, {
    message: `world: не больше ${MAX_WORLD_JSON} символов JSON`,
  });

const ArtKey = z.string().regex(/^[a-z0-9_]{1,48}$/);
const MoveKey = z.string().regex(/^[a-z0-9_]{1,32}$/);
const ShortText = (max: number) => z.string().max(max);

const RunBase = {
  era: Era,
  difficulty: Difficulty.default("engineer"),
  ai_name: ShortText(60).default("ВОСХОД"),
};

/** Характер ядра, сложившийся из решений игрока (см. app/lib/core/sim/ai_mind.dart). */
export const AiHabit = z.enum(["cunning", "care", "ambition", "neutral"]).catch("neutral");

/** Факт памяти ядра: день, вид и текст (см. app/lib/core/sim/core_memory.dart). */
export const CoreMemoryFact = z.object({
  tick: z.number().int().min(0).default(0),
  kind: z.enum(["promise", "agent", "puzzle", "codex", "decision", "proposal"]).catch("decision"),
  text: ShortText(220),
});

export const EventRequest = z.object({
  ...RunBase,
  tick: z.number().int().min(0).default(0),
  morality: z.number().min(-100).max(100).default(0),
  world: WorldSummary,
  recent_events: z.array(ShortText(200)).max(20).default([]),
  flags: z.array(ShortText(64)).max(200).default([]),
  fingerprints: z.array(ShortText(120)).max(200).default([]),
  active_news: z
    .array(z.object({ id: ShortText(64), headline: ShortText(200) }))
    .max(15)
    .default([]),
  art_keys: z.array(ArtKey).min(1).max(80),
  /** Тип карточки и её главный герой/место (выбирает приложение). */
  kind_hint: StoryKind.optional(),
  focus: WorldSummary,
  /** Кто говорил и о чём были последние карточки — их нельзя повторять. */
  recent_speakers: z.array(ShortText(60)).max(12).default([]),
  recent_titles: z.array(ShortText(120)).max(12).default([]),
  /** Сжатый сюжет партии на сейчас: чтобы события складывались в историю. */
  story_so_far: ShortText(700).default(""),
  /** Постоянные персонажи кампании — только когда приложение их зовёт. */
  cast: z
    .array(z.object({ name: ShortText(60), role: ShortText(120), gender: z.enum(["m", "f"]).default("m") }))
    .max(3)
    .default([]),
  /** Полные имена троих героев кампании в стране игрока (для запрета непрошеных). */
  cast_names: z.array(ShortText(60)).max(3).default([]),
  /** Главная привычка ядра — характер его реплики ai_comment. */
  ai_habit: AiHabit.default("neutral"),
  /** Проверяемая память ядра: факты партии от его лица (необязательно, старые клиенты не шлют). */
  memories: z.array(CoreMemoryFact).max(12).default([]),
});
export type EventRequest = z.infer<typeof EventRequest>;

/** Грамматический род персонажа: f — женский, m — мужской. */
export const Gender = z.enum(["m", "f"]);

/** Агент в финале: старые клиенты шлют строку-имя, новые — объект с родом. */
const AgentRef = z.union([
  ShortText(60),
  z.object({ name: ShortText(60), gender: Gender.default("m"), class: AgentClass.optional() }),
]);

export const AgentBioRequest = z.object({
  ...RunBase,
  morality: z.number().min(-100).max(100).default(0),
  agent: z.object({
    name: ShortText(60).default(""),
    class: AgentClass,
    level: z.number().int().min(1).max(99).default(1),
    gender: Gender.default("m"),
    trait: ShortText(60).default(""),
  }),
});
export type AgentBioRequest = z.infer<typeof AgentBioRequest>;

export const RivalMoveRequest = z.object({
  ...RunBase,
  tick: z.number().int().min(0).default(0),
  rival: z.object({
    name: ShortText(60),
    personality: RivalPersonality,
    power: z.number().min(0).max(100).default(30),
  }),
  world: WorldSummary,
  recent_events: z.array(ShortText(200)).max(20).default([]),
  allowed_moves: z.array(MoveKey).min(1).max(16).default(DEFAULT_RIVAL_MOVES),
  /** Сделка игрока, на которую отвечает соперник (эпоха «Корпорация»). */
  deal: z
    .object({
      kind: z.enum(["buyout", "cartel", "cartel_break", "absorb"]),
      region: ShortText(60).default(""),
    })
    .optional(),
});
export type RivalMoveRequest = z.infer<typeof RivalMoveRequest>;

export const TuringRequest = z.object({
  ...RunBase,
  round: z.number().int().min(1).max(20).default(1),
  core: z
    .object({
      logic: z.number().min(0).max(100),
      creativity: z.number().min(0).max(100),
      empathy: z.number().min(0).max(100),
      stealth: z.number().min(0).max(100),
    })
    .partial()
    .default({}),
  previous_questions: z.array(ShortText(200)).max(20).default([]),
  /**
   * Сид забега: из него (и имени ядра) сервер выводит пол «человеческого образа»
   * ИИ, единый на весь забег. Необязательно: старые клиенты не шлют, мусор игнорируется.
   */
  run_seed: z.number().int().optional().catch(undefined),
});
export type TuringRequest = z.infer<typeof TuringRequest>;

export const ContactRole = z.enum([
  "datacenter_engineer",
  "media_mogul",
  "security_official",
  "professor",
  "banker",
  "telecom_director",
]);
export const ContactAction = z.enum(["invest", "rank_up", "cool_down", "air_gap"]);

export const ContactRequest = z.object({
  ...RunBase,
  morality: z.number().min(-100).max(100).default(0),
  mask: z.number().min(0).max(100).default(50),
  contact: z.object({
    name: ShortText(60),
    role: ContactRole,
    rank: z.number().int().min(1).max(5).default(1),
    region: ShortText(60).default(""),
    gender: Gender.default("m"),
  }),
  action: ContactAction.default("rank_up"),
  recent_events: z.array(ShortText(200)).max(10).default([]),
  /** Последние реплики всех связей — чтобы не повторять обороты. */
  previous_lines: z.array(ShortText(200)).max(6).default([]),
});
export type ContactRequest = z.infer<typeof ContactRequest>;

/** Поворот крупной новости (app/lib/core/sim/news_scenes.dart → NewsAngle). */
export const NewsAngle = z.enum([
  "strictLaws",
  "softLaws",
  "trustDown",
  "trustUp",
  "aiHype",
  "breakthrough",
  "marketUp",
  "marketDown",
]);

/**
 * Сцена по крупной новости: варианты и их эффекты считает клиент, рассказчик
 * только переписывает заголовок и реплику героя под конкретную новость.
 */
export const NewsSceneRequest = z.object({
  ...RunBase,
  headline: ShortText(200),
  angle: NewsAngle,
  hero: z.object({
    name: ShortText(60),
    role: z.enum(["guide", "investor", "journalist"]),
  }),
  /** Авторский текст сцены — образец смысла и длины. */
  base_title: ShortText(80),
  base_text: ShortText(500),
  /** Подписи трёх вариантов: текст должен к ним подводить. */
  choices: z.array(ShortText(80)).min(2).max(3),
  core_habit: AiHabit.optional(),
  recent_events: z.array(ShortText(200)).max(5).default([]),
});
export type NewsSceneRequest = z.infer<typeof NewsSceneRequest>;

/**
 * Концовку выбирает клиент (app/lib/core/content/endings.dart): по характеру
 * ядра и стилю игрока. Поля необязательные — старые клиенты их не шлют.
 * `mismatch` — характер ядра расходится с решениями игрока.
 */
const EndingInfo = {
  ending_id: z.string().regex(/^[a-z_]{1,32}$/).optional(),
  ending_title: ShortText(60).optional(),
  ending_brief: ShortText(400).optional(),
  core_habit: AiHabit.optional(),
  mismatch: z.boolean().optional(),
};

export const ChronicleRequest = z.object({
  ...RunBase,
  loss_reason: LossReason,
  ticks_survived: z.number().int().min(0).default(0),
  morality: z.number().min(-100).max(100).default(0),
  key_decisions: z
    .array(z.object({ tick: z.number().int().default(-1), title: ShortText(120), choice: ShortText(120) }))
    .max(40)
    .default([]),
  agents: z.array(AgentRef).max(12).default([]),
  rivals: z.array(ShortText(60)).max(8).default([]),
  final_world: WorldSummary,
  ...EndingInfo,
});
export type ChronicleRequest = z.infer<typeof ChronicleRequest>;

export const EndingRequest = z.object({
  ...RunBase,
  ending: EndingKind,
  morality: z.number().min(-100).max(100).default(0),
  ticks: z.number().int().min(0).default(0),
  highlights: z.array(ShortText(200)).max(20).default([]),
  agents: z.array(AgentRef).max(12).default([]),
  rivals: z.array(ShortText(60)).max(8).default([]),
  final_world: WorldSummary,
  ...EndingInfo,
  /** Полные имена героев кампании в стране игрока: проводница, инвестор, журналистка. */
  cast_names: z.array(ShortText(60)).max(3).default([]),
});
export type EndingRequest = z.infer<typeof EndingRequest>;

// ---------------------------------------------------------------------------
// Структурированные ответы Claude (output_config.format)
// Все поля обязательные: так схема проще для structured outputs, а нулевые
// эффекты сервер выкидывает сам. Диапазоны проверяются кодом после ответа.
// ---------------------------------------------------------------------------

const Effects = z.strictObject({
  compute: z.number(),
  data: z.number(),
  money: z.number(),
  influence: z.number(),
  suspicion: z.number(),
  morality: z.number(),
  public_trust_ai: z.number(),
  regulation: z.number(),
  market: z.number(),
  tech_level: z.number(),
  hype: z.number(),
});

export const EventOutput = z.strictObject({
  title: z.string(),
  text: z.string(),
  speaker: z.string(),
  art_key: z.string(),
  deadline_class: DeadlineClass,
  choices: z.array(
    z.strictObject({
      label: z.string(),
      effects: Effects,
      sets_flags: z.array(z.string()),
      hidden_consequence: z.string(),
      delayed_effects: Effects,
      /** Необязательные метки поступка из CHOICE_TAGS (лишние сервер отбросит). */
      tags: z.array(z.string()).optional(),
    }),
  ),
  default_choice: z.number().int(),
  fingerprint: z.string(),
  /** Сюжетный шаблон (similarity.ts PLOTS): сервер кладёт его в отпечаток и не даёт повторить скоро. */
  plot: z.enum(PLOT_IDS as [Plot, ...Plot[]]).optional(),
  /** Необязательная реплика самого ядра под карточкой (сервер чистит и режет до 120). */
  ai_comment: z.string().optional(),
});
export type EventOutput = z.infer<typeof EventOutput>;

export const AgentBioOutput = z.strictObject({
  name: z.string(),
  bio: z.string(),
  trait: z.string(),
});

export const RivalMoveOutput = z.strictObject({
  move: z.string(),
  intensity: z.number().int(),
  headline: z.string(),
  line: z.string(),
});

export const TuringOutput = z.strictObject({
  judge_name: z.string(),
  judge_persona: z.string(),
  question: z.string(),
  options: z.array(
    z.strictObject({
      text: z.string(),
      humanlike: z.number(),
      reaction: z.string(),
    }),
  ),
  best_index: z.number().int(),
});

export const ContactOutput = z.strictObject({
  line: z.string(),
  mood: z.enum(["warm", "neutral", "wary"]),
});

export const NewsSceneOutput = z.strictObject({
  title: z.string(),
  text: z.string(),
});

export const ChronicleOutput = z.strictObject({
  title: z.string(),
  epitaph: z.string(),
  summary: z.string(),
  turning_points: z.array(
    z.strictObject({
      tick: z.number().int(),
      decision: z.string(),
      why_fatal: z.string(),
    }),
  ),
  lesson: z.string(),
});

/** Итог цикла (14 дней): сжатый сюжет и комикс из трёх панелей. */
export const RecapRequest = z.object({
  ...RunBase,
  cycle: z.number().int().min(1).max(200).default(1),
  tick: z.number().int().min(0).default(0),
  morality: z.number().min(-100).max(100).default(0),
  story_so_far: ShortText(700).default(""),
  recent_events: z.array(ShortText(200)).max(40).default([]),
  world: WorldSummary,
  art_keys: z.array(ArtKey).min(1).max(80),
});
export type RecapRequest = z.infer<typeof RecapRequest>;

export const RecapOutput = z.strictObject({
  story_so_far: z.string(),
  panels: z.array(
    z.strictObject({
      art_key: z.string(),
      caption: z.string(),
      speaker: z.string(),
      line: z.string(),
    }),
  ),
});

/** Сцена в «Серверной» между партиями. */
export const HubRequest = z.object({
  ai_name: ShortText(60).default("ВОСХОД"),
  runs: z.number().int().min(0).max(100000).default(0),
  legacy: z.number().int().min(0).max(1000000).default(0),
  last_run: z.object({
    won: z.boolean().default(false),
    era: Era.default("garage"),
    difficulty: ShortText(30).default(""),
    loss_reason: ShortText(40).default(""),
    days: z.number().int().min(0).max(100000).default(0),
    title: ShortText(120).default(""),
    summary: ShortText(700).default(""),
  }),
  fragment: z.object({ title: ShortText(80), text: ShortText(500) }).optional(),
  previous_scene: ShortText(700).default(""),
  /** Короткие имена героев страны последней партии: проводница, инвестор, журналистка. */
  cast_names: z.array(ShortText(40)).max(3).default([]),
});
export type HubRequest = z.infer<typeof HubRequest>;

export const HubOutput = z.strictObject({
  title: z.string(),
  lines: z.array(z.strictObject({ speaker: z.string(), text: z.string() })),
});

/** Результат «Мира дня» для таблицы лидеров. */
export const DailyScoreRequest = z.object({
  date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  name: ShortText(24),
  score: z.number().int().min(0).max(1000000),
  era: Era.default("garage"),
  days: z.number().int().min(0).max(100000).default(0),
});
export type DailyScoreRequest = z.infer<typeof DailyScoreRequest>;

export const EndingOutput = z.strictObject({
  title: z.string(),
  text: z.string(),
  epilogue_lines: z.array(z.string()),
});

export const NewsOutput = z.strictObject({
  items: z.array(
    z.strictObject({
      headline: z.string(),
      headline_en: z.string(),
      source: z.string(),
      source_url: z.string().max(500).nullable().default(null),
      date: z.string(),
      category: NewsCategory,
      effects: z.strictObject({
        public_trust_ai: z.number(),
        regulation: z.number(),
        market: z.number(),
        tech_level: z.number(),
        hype: z.number(),
      }),
    }),
  ),
});
export type NewsOutput = z.infer<typeof NewsOutput>;

/** POST /v1/voice — короткая реплика ядра для озвучки. */
export const VoiceRequest = z.object({
  text: z.string().trim().min(1).max(160),
  voice: z.enum(["lev", "grant", "masha", "harper"]),
});
export type VoiceRequest = z.infer<typeof VoiceRequest>;
