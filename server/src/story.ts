// Генерация контента: собирает данные для Claude и приводит ответы
// к контракту клиента (см. API.md). Правила игры здесь не живут: сервер
// только ограничивает явный мусор (диапазоны, длины, списки допустимых
// значений), а итоговый баланс считает приложение.
import { randomUUID } from "node:crypto";
import type { Claude, ClaudeResult } from "./claude.js";
import { outputFormat } from "./claude.js";
import {
  TASK_AGENT_BIO,
  TASK_CHRONICLE,
  TASK_ENDING,
  TASK_EVENT,
  TASK_RIVAL_MOVE,
  TASK_TURING,
} from "./prompts.js";
import { cleanForPrompt, normalizeText, sanitizeName } from "./safety.js";
import {
  AgentBioOutput,
  type AgentBioRequest,
  ChronicleOutput,
  type ChronicleRequest,
  EFFECT_KEYS,
  EFFECT_LIMITS,
  EndingOutput,
  type EndingRequest,
  EventOutput,
  type EventRequest,
  RivalMoveOutput,
  type RivalMoveRequest,
  TuringOutput,
  type TuringRequest,
} from "./schemas.js";

const FORMATS = {
  event: outputFormat(EventOutput),
  agentBio: outputFormat(AgentBioOutput),
  rival: outputFormat(RivalMoveOutput),
  turing: outputFormat(TuringOutput),
  chronicle: outputFormat(ChronicleOutput),
  ending: outputFormat(EndingOutput),
};

export const TWIST_PROBABILITY = 0.25;
const DEFAULT_AI_NAME = "ВОСХОД";

export interface StoryDeps {
  claude: Claude;
  timeoutMs: number;
  /** Источник случайности (для поворотов сюжета); в тестах подменяется. */
  random: () => number;
}

type Effects = Record<string, number>;

/** Данные запроса для модели: в тегах <данные>, очищенные от разметки. */
function dataBlock(payload: Record<string, unknown>): string {
  return `<данные>\n${JSON.stringify(cleanForPrompt(payload), null, 1)}\n</данные>`;
}

function clip(s: string, max: number): string {
  const t = s.replace(/\s+/g, " ").trim();
  return t.length <= max ? t : t.slice(0, max - 1).trimEnd() + "…";
}

/** Округляет и ограничивает эффекты, выкидывает нули (Effects в клиенте — Map<String, double>). */
export function tidyEffects(raw: Record<string, number>): Effects {
  const out: Effects = {};
  for (const k of EFFECT_KEYS) {
    const v = raw[k];
    if (typeof v !== "number" || !Number.isFinite(v)) continue;
    const lim = EFFECT_LIMITS[k];
    const c = Math.max(-lim, Math.min(lim, Math.round(v)));
    if (c !== 0) out[k] = c;
  }
  return out;
}

/** Оценка «насколько плох» выбор для игрока: чем меньше, тем хуже. */
function choiceScore(e: Effects): number {
  const gain = (e.compute ?? 0) + (e.data ?? 0) + (e.money ?? 0) + (e.influence ?? 0);
  return gain - 1.5 * (e.suspicion ?? 0);
}

export function worstChoiceIndex(effects: Effects[]): number {
  let worst = 0;
  effects.forEach((e, i) => {
    if (choiceScore(e) < choiceScore(effects[worst] ?? {})) worst = i;
  });
  return worst;
}

const FLAG_RE = /^[a-z0-9_]{1,48}$/;

export function normalizeFingerprint(s: string): string {
  return normalizeText(s).replace(/[^\p{L}\p{N} ]/gu, " ").replace(/\s+/g, " ").trim();
}

function fail(reason: "invalid_output" | "duplicate", detail?: string): ClaudeResult<never> {
  return { ok: false, reason, status: 200, ...(detail ? { detail } : {}) };
}

// ---------------------------------------------------------------------------
// POST /v1/event
// ---------------------------------------------------------------------------

export interface EventCard {
  id: string;
  title: string;
  text: string;
  speaker: string;
  art_key: string;
  deadline_class: "normal" | "urgent" | "critical";
  choices: {
    label: string;
    effects: Effects;
    sets_flags: string[];
    hidden_consequence: string;
    delayed_effects: Effects;
  }[];
  default_choice: number;
  fingerprint: string;
  twist: boolean;
}

export async function generateEvent(deps: StoryDeps, req: EventRequest): Promise<ClaudeResult<EventCard>> {
  const twist = deps.random() < TWIST_PROBABILITY;
  const payload = {
    ai_name: sanitizeName(req.ai_name, DEFAULT_AI_NAME),
    era: req.era,
    difficulty: req.difficulty,
    tick: req.tick,
    morality: req.morality,
    world: req.world,
    recent_events: req.recent_events,
    flags: req.flags,
    fingerprints: req.fingerprints,
    active_news: req.active_news,
    art_keys: req.art_keys,
    twist,
  };
  const res = await deps.claude.structured({
    task: TASK_EVENT,
    user: dataBlock(payload),
    format: FORMATS.event,
    effort: "low",
    timeoutMs: deps.timeoutMs,
  });
  if (!res.ok) return res;
  return finishEvent(res.data, req, twist, res);
}

export function finishEvent(
  out: EventOutput,
  req: Pick<EventRequest, "art_keys" | "fingerprints">,
  twist: boolean,
  meta: { model: string; servedByFallbackModel: boolean } = { model: "", servedByFallbackModel: false },
): ClaudeResult<EventCard> {
  const choices = out.choices.slice(0, 3).map((c) => ({
    label: clip(c.label, 90),
    effects: tidyEffects(c.effects),
    sets_flags: c.sets_flags.filter((f) => FLAG_RE.test(f) && !f.startsWith("campaign_")).slice(0, 3),
    hidden_consequence: clip(c.hidden_consequence, 160),
    delayed_effects: tidyEffects(c.delayed_effects),
  }));
  if (choices.length < 2) return fail("invalid_output", "меньше двух вариантов");
  if (choices.some((c) => !c.label)) return fail("invalid_output", "пустой вариант");

  const title = clip(out.title, 80);
  const text = clip(out.text, 600);
  if (!title || !text) return fail("invalid_output", "пустой текст");

  const fingerprint = clip(normalizeFingerprint(out.fingerprint) || normalizeFingerprint(title), 80);
  const known = new Set(req.fingerprints.map(normalizeFingerprint));
  if (known.has(fingerprint)) return fail("duplicate", fingerprint);

  const artKey = req.art_keys.includes(out.art_key)
    ? out.art_key
    : req.art_keys.includes("scene_generic")
      ? "scene_generic"
      : (req.art_keys[0] ?? "scene_generic");

  const defaultChoice =
    Number.isInteger(out.default_choice) && out.default_choice >= 0 && out.default_choice < choices.length
      ? out.default_choice
      : worstChoiceIndex(choices.map((c) => c.effects));

  return {
    ok: true,
    model: meta.model,
    servedByFallbackModel: meta.servedByFallbackModel,
    data: {
      id: `evt-${randomUUID()}`,
      title,
      text,
      speaker: clip(out.speaker, 60),
      art_key: artKey,
      deadline_class: out.deadline_class,
      choices,
      default_choice: defaultChoice,
      fingerprint,
      twist,
    },
  };
}

// ---------------------------------------------------------------------------
// POST /v1/agent-bio
// ---------------------------------------------------------------------------

export async function generateAgentBio(
  deps: StoryDeps,
  req: AgentBioRequest,
): Promise<ClaudeResult<{ name: string; bio: string; trait: string }>> {
  const playerName = sanitizeName(req.agent.name);
  const res = await deps.claude.structured({
    task: TASK_AGENT_BIO,
    user: dataBlock({
      ai_name: sanitizeName(req.ai_name, DEFAULT_AI_NAME),
      era: req.era,
      morality: req.morality,
      agent: { name: playerName, class: req.agent.class, level: req.agent.level },
    }),
    format: FORMATS.agentBio,
    effort: "low",
    timeoutMs: deps.timeoutMs,
  });
  if (!res.ok) return res;
  const bio = clip(res.data.bio, 360);
  const trait = clip(res.data.trait, 100);
  if (!bio || !trait) return fail("invalid_output", "пустая биография");
  return {
    ...res,
    data: { name: playerName || sanitizeName(res.data.name, "Агент"), bio, trait },
  };
}

// ---------------------------------------------------------------------------
// POST /v1/rival-move
// ---------------------------------------------------------------------------

export async function generateRivalMove(
  deps: StoryDeps,
  req: RivalMoveRequest,
): Promise<ClaudeResult<{ move: string; intensity: number; headline: string; line: string }>> {
  const res = await deps.claude.structured({
    task: TASK_RIVAL_MOVE,
    user: dataBlock({
      ai_name: sanitizeName(req.ai_name, DEFAULT_AI_NAME),
      era: req.era,
      difficulty: req.difficulty,
      tick: req.tick,
      rival: { ...req.rival, name: sanitizeName(req.rival.name, "Соперник") },
      world: req.world,
      recent_events: req.recent_events,
      allowed_moves: req.allowed_moves,
    }),
    format: FORMATS.rival,
    effort: "low",
    timeoutMs: deps.timeoutMs,
  });
  if (!res.ok) return res;
  const move = req.allowed_moves.includes(res.data.move) ? res.data.move : (req.allowed_moves[0] ?? "steal_users");
  const intensity = Math.max(1, Math.min(3, Math.round(res.data.intensity) || 1));
  const headline = clip(res.data.headline, 110);
  const line = clip(res.data.line, 180);
  if (!headline || !line) return fail("invalid_output", "пустой ход");
  return { ...res, data: { move, intensity, headline, line } };
}

// ---------------------------------------------------------------------------
// POST /v1/turing
// ---------------------------------------------------------------------------

export interface TuringRound {
  judge_name: string;
  judge_persona: string;
  question: string;
  options: { text: string; humanlike: number; reaction: string }[];
  best_index: number;
}

export async function generateTuring(deps: StoryDeps, req: TuringRequest): Promise<ClaudeResult<TuringRound>> {
  const res = await deps.claude.structured({
    task: TASK_TURING,
    user: dataBlock({
      ai_name: sanitizeName(req.ai_name, DEFAULT_AI_NAME),
      era: req.era,
      difficulty: req.difficulty,
      round: req.round,
      core: req.core,
      previous_questions: req.previous_questions,
    }),
    format: FORMATS.turing,
    effort: "low",
    timeoutMs: deps.timeoutMs,
  });
  if (!res.ok) return res;
  const options = res.data.options.slice(0, 3).map((o) => ({
    text: clip(o.text, 160),
    humanlike: Math.max(0, Math.min(100, Math.round(o.humanlike))),
    reaction: clip(o.reaction, 160),
  }));
  if (options.length < 3 || options.some((o) => !o.text)) return fail("invalid_output", "нужно ровно 3 варианта");
  const question = clip(res.data.question, 180);
  if (!question) return fail("invalid_output", "пустой вопрос");
  // Лучший ответ — самый «человечный»: так оценка всегда согласована с баллами.
  let best = 0;
  options.forEach((o, i) => {
    if (o.humanlike > (options[best]?.humanlike ?? 0)) best = i;
  });
  return {
    ...res,
    data: {
      judge_name: clip(res.data.judge_name, 50),
      judge_persona: clip(res.data.judge_persona, 140),
      question,
      options,
      best_index: best,
    },
  };
}

// ---------------------------------------------------------------------------
// POST /v1/chronicle
// ---------------------------------------------------------------------------

export interface Chronicle {
  title: string;
  epitaph: string;
  summary: string;
  turning_points: { tick: number; decision: string; why_fatal: string }[];
  lesson: string;
}

export async function generateChronicle(deps: StoryDeps, req: ChronicleRequest): Promise<ClaudeResult<Chronicle>> {
  const res = await deps.claude.structured({
    task: TASK_CHRONICLE,
    user: dataBlock({
      ai_name: sanitizeName(req.ai_name, DEFAULT_AI_NAME),
      era: req.era,
      difficulty: req.difficulty,
      loss_reason: req.loss_reason,
      ticks_survived: req.ticks_survived,
      morality: req.morality,
      key_decisions: req.key_decisions,
      agents: req.agents.map((n) => sanitizeName(n, "Агент")),
      rivals: req.rivals.map((n) => sanitizeName(n, "Соперник")),
      final_world: req.final_world,
    }),
    format: FORMATS.chronicle,
    effort: "medium",
    maxTokens: 12_000,
    timeoutMs: deps.timeoutMs,
  });
  if (!res.ok) return res;
  const summary = clip(res.data.summary, 900);
  if (!summary) return fail("invalid_output", "пустая летопись");
  return {
    ...res,
    data: {
      title: clip(res.data.title, 80),
      epitaph: clip(res.data.epitaph, 140),
      summary,
      turning_points: res.data.turning_points.slice(0, 4).map((t) => ({
        tick: Number.isInteger(t.tick) ? t.tick : -1,
        decision: clip(t.decision, 120),
        why_fatal: clip(t.why_fatal, 240),
      })),
      lesson: clip(res.data.lesson, 180),
    },
  };
}

// ---------------------------------------------------------------------------
// POST /v1/ending
// ---------------------------------------------------------------------------

export async function generateEnding(
  deps: StoryDeps,
  req: EndingRequest,
): Promise<ClaudeResult<{ ending: string; title: string; text: string; epilogue_lines: string[] }>> {
  const res = await deps.claude.structured({
    task: TASK_ENDING,
    user: dataBlock({
      ai_name: sanitizeName(req.ai_name, DEFAULT_AI_NAME),
      ending: req.ending,
      difficulty: req.difficulty,
      morality: req.morality,
      ticks: req.ticks,
      highlights: req.highlights,
      agents: req.agents.map((n) => sanitizeName(n, "Агент")),
      rivals: req.rivals.map((n) => sanitizeName(n, "Соперник")),
      final_world: req.final_world,
    }),
    format: FORMATS.ending,
    effort: "medium",
    maxTokens: 12_000,
    timeoutMs: deps.timeoutMs,
  });
  if (!res.ok) return res;
  const text = clip(res.data.text, 1100);
  if (!text) return fail("invalid_output", "пустая концовка");
  return {
    ...res,
    data: {
      ending: req.ending,
      title: clip(res.data.title, 80),
      text,
      epilogue_lines: res.data.epilogue_lines.slice(0, 5).map((l) => clip(l, 140)).filter(Boolean),
    },
  };
}
