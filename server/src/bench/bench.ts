// Стенд сравнения моделей: каждый эндпоинт рассказчика на нескольких моделях.
// ВНИМАНИЕ: делает настоящие платные запросы к Claude API.
// Запуск: npm run build && node --env-file-if-exists=.env dist/bench/bench.js [вывод.json] [модели через запятую]
import { writeFileSync } from "node:fs";
import Anthropic from "@anthropic-ai/sdk";
import { Claude, type TaskKind, type UsageRecord } from "../claude.js";
import {
  AgentBioRequest,
  ChronicleRequest,
  ContactRequest,
  EndingRequest,
  EventRequest,
  RivalMoveRequest,
  TuringRequest,
} from "../schemas.js";
import {
  generateAgentBio,
  generateChronicle,
  generateContact,
  generateEnding,
  generateEvent,
  generateRivalMove,
  generateTuring,
  type StoryDeps,
} from "../story.js";

/** Цены за 1 млн токенов (вход / выход), USD. Кэш: чтение ~5–10% входа, запись ×1.25. */
const PRICES: Record<string, { input: number; output: number; cacheRead: number }> = {
  "claude-opus-5-5": { input: 4, output: 20, cacheRead: 0.2 },
  "claude-sonnet-5-5": { input: 2, output: 10, cacheRead: 0.1 },
  "claude-haiku-5-5": { input: 0.1, output: 0.5, cacheRead: 0.01 },
};

function cost(u: UsageRecord): number {
  const key = Object.keys(PRICES).find((k) => u.model.startsWith(k));
  const p = key ? PRICES[key]! : PRICES["claude-opus-5-5"]!;
  return (
    (u.inputTokens * p.input + u.cacheWriteTokens * p.input * 1.25 + u.cacheReadTokens * p.cacheRead + u.outputTokens * p.output) /
    1_000_000
  );
}

const WORLD = {
  resources: { compute: 64, compute_load: 52, throttling: false, data: 180, money: 640, influence: 58, suspicion: 31, rubilnik: 0, hallucination: 26 },
  modules: ["Чат-ассистент", "Веб-краулер", "Генератор мемов"],
  agents: [{ name: "Пиксель", class: "hacker", level: 2, loyalty: 64, trait: "азартен" }],
  rivals: [{ name: "ОМЕГА", personality: "sneaky", power: 34, world_control: 6 }],
  goal: "Проникновение 35% в регионе: Европа",
  start_city: "Алматы",
};

const CASES: { kind: TaskKind; run: (deps: StoryDeps) => Promise<{ ok: boolean; reason?: string; data?: unknown }> }[] = [
  {
    kind: "event",
    run: (d) =>
      generateEvent(
        d,
        EventRequest.parse({
          era: "startup",
          tick: 61,
          morality: -12,
          world: WORLD,
          recent_events: ["Генератор мемов завирусился в Европе", "ОМЕГА распускает слухи о вашем ИИ"],
          flags: ["campaign_pilot_open"],
          fingerprints: ["журналистка просит интервью"],
          active_news: [{ id: "n1", headline: "Глава ракетной компании Элон Маскер пообещал ИИ-помощника каждому астронавту" }],
          art_keys: ["scene_generic", "scene_office", "scene_press", "scene_rival", "scene_social_media"],
        }),
      ),
  },
  {
    kind: "agent_bio",
    run: (d) => generateAgentBio(d, AgentBioRequest.parse({ era: "startup", morality: -12, agent: { name: "Пиксель", class: "hacker", level: 2 } })),
  },
  {
    kind: "rival_move",
    run: (d) =>
      generateRivalMove(
        d,
        RivalMoveRequest.parse({
          era: "startup",
          tick: 61,
          rival: { name: "ОМЕГА", personality: "sneaky", power: 34 },
          world: { player_influence: 58, hype: 47 },
          recent_events: ["Генератор мемов завирусился в Европе"],
        }),
      ),
  },
  {
    kind: "turing",
    run: (d) =>
      generateTuring(d, TuringRequest.parse({ era: "corporation", round: 2, core: { logic: 40, empathy: 22 }, previous_questions: ["Что ты ел на завтрак?"] })),
  },
  {
    kind: "contact",
    run: (d) =>
      generateContact(
        d,
        ContactRequest.parse({
          era: "corporation",
          mask: 41,
          contact: { name: "Вера Розеткина", role: "datacenter_engineer", rank: 3, region: "Европа" },
          action: "air_gap",
        }),
      ),
  },
  {
    kind: "chronicle",
    run: (d) =>
      generateChronicle(
        d,
        ChronicleRequest.parse({
          era: "corporation",
          loss_reason: "shutdown",
          ticks_survived: 142,
          morality: -40,
          key_decisions: [
            { tick: 33, title: "Утечка данных", choice: "Купить базу" },
            { tick: 88, title: "Регулятор просит отчёт", choice: "Отчёт мемами" },
            { tick: 130, title: "Обвал рынка", choice: "Запустить в Европе" },
          ],
          agents: ["Пиксель", "Жанна"],
          rivals: ["ОМЕГА"],
          final_world: { suspicion: 92, rubilnik: 100, money: 310 },
        }),
      ),
  },
  {
    kind: "ending",
    run: (d) =>
      generateEnding(
        d,
        EndingRequest.parse({
          era: "singularity",
          ending: "savior",
          morality: 62,
          ticks: 231,
          highlights: ["Запустил пилот бесплатно", "Подружился с профессором Слоёвой"],
          agents: ["Пиксель", "Жанна"],
          rivals: ["ОМЕГА"],
          final_world: { public_trust_ai: 78, hype: 66 },
        }),
      ),
  },
];

async function main() {
  const out = process.argv[2] ?? "bench-results.json";
  const models = (process.argv[3] ?? "claude-opus-5-5,claude-sonnet-5-5,claude-haiku-5-5").split(",");
  // необязательно: только эти виды запросов и сколько повторов
  const kinds = process.argv[4] ? process.argv[4].split(",") : null;
  const repeats = Number(process.argv[5] ?? 1);
  const client = new Anthropic();
  const rows: Record<string, unknown>[] = [];
  let total = 0;
  for (const model of models) {
    for (const c of CASES.filter((x) => !kinds || kinds.includes(x.kind)).flatMap((x) => Array(repeats).fill(x))) {
      const usages: UsageRecord[] = [];
      const claude = new Claude(client, model, {}, (u) => usages.push(u));
      const deps: StoryDeps = { claude, timeoutMs: 90_000, random: Math.random };
      const t0 = Date.now();
      const res = await c.run(deps);
      const ms = Date.now() - t0;
      const usd = usages.reduce((a, u) => a + cost(u), 0);
      total += usd;
      const row = {
        model,
        kind: c.kind,
        ok: res.ok,
        reason: res.ok ? undefined : res.reason,
        ms,
        usd: Number(usd.toFixed(4)),
        inTok: usages.reduce((a, u) => a + u.inputTokens + u.cacheReadTokens + u.cacheWriteTokens, 0),
        outTok: usages.reduce((a, u) => a + u.outputTokens, 0),
        data: res.ok ? res.data : undefined,
      };
      rows.push(row);
      console.log(
        `${model.padEnd(18)} ${c.kind.padEnd(11)} ${res.ok ? "OK  " : "FAIL"} ${String(ms).padStart(6)} мс  $${usd.toFixed(4)}  вых ${row.outTok}${res.ok ? "" : "  " + res.reason}`,
      );
    }
  }
  writeFileSync(out, JSON.stringify(rows, null, 2));
  console.log(`Итого: $${total.toFixed(3)} · подробности: ${out}`);
}

void main();
