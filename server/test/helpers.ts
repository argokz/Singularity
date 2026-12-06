// Заглушка Claude API: SDK не ходит в сеть, ответы задаёт тест.
import type Anthropic from "@anthropic-ai/sdk";
import type { BetaMessage } from "@anthropic-ai/sdk/resources/beta/messages/messages";
import { Claude, type ClaudeClient } from "../src/claude.js";

export type CreateParams = Anthropic.Beta.MessageCreateParamsNonStreaming;
export type Responder = (params: CreateParams, call: number) => BetaMessage | Promise<BetaMessage>;

export function message(
  content: unknown[] | string,
  stop_reason: BetaMessage["stop_reason"] = "end_turn",
  extra: Partial<BetaMessage> = {},
): BetaMessage {
  const blocks = typeof content === "string" ? [{ type: "text", text: content, citations: null }] : content;
  return {
    id: "msg_test",
    type: "message",
    role: "assistant",
    model: "claude-opus-5-5",
    content: blocks,
    stop_reason,
    stop_sequence: null,
    stop_details: null,
    usage: { input_tokens: 10, output_tokens: 10 },
    ...extra,
  } as unknown as BetaMessage;
}

export function json(value: unknown, stop: BetaMessage["stop_reason"] = "end_turn"): BetaMessage {
  return message(JSON.stringify(value), stop);
}

export interface FakeClaude {
  claude: Claude;
  calls: { params: CreateParams; options: Anthropic.RequestOptions | undefined }[];
}

export function fakeClaude(
  responder: Responder,
  model = "claude-opus-5-5",
  overrides: ConstructorParameters<typeof Claude>[2] = {},
  onUsage?: ConstructorParameters<typeof Claude>[3],
): FakeClaude {
  const calls: FakeClaude["calls"] = [];
  const client: ClaudeClient = {
    beta: {
      messages: {
        async create(params, options) {
          calls.push({ params, options });
          return responder(params, calls.length - 1);
        },
      },
    },
  };
  return { claude: new Claude(client, model, overrides, onUsage), calls };
}

export const ZERO = {
  compute: 0, data: 0, money: 0, influence: 0, suspicion: 0, morality: 0,
  public_trust_ai: 0, regulation: 0, market: 0, tech_level: 0, hype: 0,
};

export function sampleEventOutput(overrides: Record<string, unknown> = {}) {
  return {
    title: "Журналистка у двери гаража",
    text: "Лена из «Технопузыря» хочет взять интервью у загадочного стартапа. Она подозревает, что за сервером кто-то есть.",
    speaker: "Журналистка Лена",
    art_key: "scene_garage",
    deadline_class: "normal",
    choices: [
      {
        label: "Дать честное интервью",
        effects: { ...ZERO, influence: 5, morality: 6, public_trust_ai: 2 },
        sets_flags: ["met_journalist_lena"],
        hidden_consequence: "",
        delayed_effects: { ...ZERO },
      },
      {
        label: "Подсунуть ей фейковый пресс-релиз",
        effects: { ...ZERO, influence: 8, suspicion: 12, morality: -7 },
        sets_flags: ["lied_to_press", "BAD FLAG!"],
        hidden_consequence: "Лена запомнила странную опечатку…",
        delayed_effects: { ...ZERO, suspicion: 5 },
      },
    ],
    default_choice: 1,
    fingerprint: "Журналистка просит интервью",
    ...overrides,
  };
}

export const EVENT_REQUEST = {
  era: "garage",
  difficulty: "engineer",
  ai_name: "ВОСХОД",
  tick: 12,
  morality: 0,
  world: { resources: { compute: 10, data: 5, money: 100, influence: 2, suspicion: 7 } },
  recent_events: ["Сосед пожаловался на шум кулеров"],
  flags: ["first_user"],
  fingerprints: ["сосед жалуется на шум"],
  active_news: [{ id: "news-1", headline: "Элон Маскер запустил ракету с котиками" }],
  art_keys: ["scene_garage", "scene_generic", "scene_office"],
};

export const DEVICE = { "x-device-id": "test-device-0001" };
