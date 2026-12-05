// Схемы запросов клиента и структурированных ответов Claude.
import { z } from "zod";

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

/** Разумные границы одного эффекта. Приложение всё равно ограничивает сам. */
export const EFFECT_LIMITS: Record<EffectKey, number> = {
  compute: 30,
  data: 30,
  money: 30,
  influence: 30,
  suspicion: 25,
  morality: 20,
  public_trust_ai: 10,
  regulation: 10,
  market: 10,
  tech_level: 10,
  hype: 10,
};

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

/** Сжатая сводка мира: произвольный JSON, но ограниченного размера. */
const WorldSummary = z
  .record(z.string(), z.unknown())
  .default({})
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
});
export type EventRequest = z.infer<typeof EventRequest>;

export const AgentBioRequest = z.object({
  ...RunBase,
  morality: z.number().min(-100).max(100).default(0),
  agent: z.object({
    name: ShortText(60).default(""),
    class: AgentClass,
    level: z.number().int().min(1).max(99).default(1),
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
});
export type TuringRequest = z.infer<typeof TuringRequest>;

export const ChronicleRequest = z.object({
  ...RunBase,
  loss_reason: LossReason,
  ticks_survived: z.number().int().min(0).default(0),
  morality: z.number().min(-100).max(100).default(0),
  key_decisions: z
    .array(z.object({ tick: z.number().int().default(-1), title: ShortText(120), choice: ShortText(120) }))
    .max(40)
    .default([]),
  agents: z.array(ShortText(60)).max(12).default([]),
  rivals: z.array(ShortText(60)).max(8).default([]),
  final_world: WorldSummary,
});
export type ChronicleRequest = z.infer<typeof ChronicleRequest>;

export const EndingRequest = z.object({
  ...RunBase,
  ending: EndingKind,
  morality: z.number().min(-100).max(100).default(0),
  ticks: z.number().int().min(0).default(0),
  highlights: z.array(ShortText(200)).max(20).default([]),
  agents: z.array(ShortText(60)).max(12).default([]),
  rivals: z.array(ShortText(60)).max(8).default([]),
  final_world: WorldSummary,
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
    }),
  ),
  default_choice: z.number().int(),
  fingerprint: z.string(),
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

export const EndingOutput = z.strictObject({
  title: z.string(),
  text: z.string(),
  epilogue_lines: z.array(z.string()),
});

export const NewsOutput = z.strictObject({
  items: z.array(
    z.strictObject({
      headline: z.string(),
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
