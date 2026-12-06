import Anthropic from "@anthropic-ai/sdk";
import { describe, expect, it } from "vitest";
import { FALLBACK_BETA, classifyError, finalText, outputFormat } from "../src/claude.js";
import { LORE_AND_RULES, TASK_EVENT } from "../src/prompts.js";
import { AgentBioOutput } from "../src/schemas.js";
import { fakeClaude, json, message } from "./helpers.js";

const FORMAT = outputFormat(AgentBioOutput);
const req = { task: TASK_EVENT, user: "<данные>{}</данные>", format: FORMAT, effort: "low" as const, timeoutMs: 12_000 };
const good = { name: "Пиксель", bio: "Бывший бариста.", trait: "Боится принтеров" };

describe("Claude.structured: параметры запроса", () => {
  it("модель, beta-fallback, кэш системных промптов, effort и таймаут 12 с", async () => {
    const { claude, calls } = fakeClaude(() => json(good), "claude-opus-5-5");
    const res = await claude.structured(req);
    expect(res.ok).toBe(true);
    const { params, options } = calls[0]!;
    expect(params.model).toBe("claude-opus-5-5");
    expect(params.betas).toEqual([FALLBACK_BETA]);
    expect(params.fallbacks).toBe("default");
    expect(params.output_config?.effort).toBe("low");
    expect(params.output_config?.format?.type).toBe("json_schema");
    const system = params.system as { text: string; cache_control?: unknown }[];
    expect(system[0]!.text).toBe(LORE_AND_RULES);
    expect(system[0]!.cache_control).toEqual({ type: "ephemeral" });
    expect(system[1]!.text).toBe(TASK_EVENT);
    expect(system[1]!.cache_control).toEqual({ type: "ephemeral" });
    expect(options).toMatchObject({ timeout: 12_000, maxRetries: 0 });
    expect("thinking" in params).toBe(false); // Opus 5.5: адаптивное мышление по умолчанию
  });

  it("JSON Schema для structured outputs без лишних свойств", () => {
    expect(FORMAT.schema).toMatchObject({ type: "object", additionalProperties: false });
  });
});

describe("Claude: модели по видам запросов", () => {
  it("вид запроса выбирает свою модель, остальные — модель по умолчанию", async () => {
    const { claude, calls } = fakeClaude(() => json(good), "claude-opus-5-5", { agent_bio: "claude-sonnet-5-5" });
    await claude.structured({ ...req, kind: "agent_bio" });
    await claude.structured({ ...req, kind: "event" });
    expect(calls[0]!.params.model).toBe("claude-sonnet-5-5");
    expect(calls[1]!.params.model).toBe("claude-opus-5-5");
  });

  it("Haiku: без серверного fallback (параметр не поддерживается)", async () => {
    const { claude, calls } = fakeClaude(() => json(good), "claude-opus-5-5", { turing: "claude-haiku-5-5" });
    const res = await claude.structured({ ...req, kind: "turing" });
    expect(res.ok).toBe(true);
    expect(calls[0]!.params.model).toBe("claude-haiku-5-5");
    expect("fallbacks" in calls[0]!.params).toBe(false);
    expect("betas" in calls[0]!.params).toBe(false);
  });

  it("учёт токенов вызывается с видом и моделью", async () => {
    const seen: unknown[] = [];
    const { claude } = fakeClaude(() => json(good), "claude-opus-5-5", {}, (u) => seen.push(u));
    await claude.structured({ ...req, kind: "contact" });
    expect(seen).toHaveLength(1);
    expect(seen[0]).toMatchObject({ kind: "contact" });
  });
});

describe("Claude.structured: отказы и ошибки → fallback", () => {
  it("stop_reason refusal → reason refusal", async () => {
    const { claude } = fakeClaude(() => message([], "refusal"));
    expect(await claude.structured(req)).toMatchObject({ ok: false, reason: "refusal", status: 200 });
  });

  it("max_tokens → reason max_tokens", async () => {
    const { claude } = fakeClaude(() => message('{"bio": "обор', "max_tokens"));
    expect(await claude.structured(req)).toMatchObject({ ok: false, reason: "max_tokens" });
  });

  it("невалидный JSON или схема → invalid_output", async () => {
    const { claude } = fakeClaude(() => message("не JSON"));
    expect(await claude.structured(req)).toMatchObject({ ok: false, reason: "invalid_output" });
    const { claude: c2 } = fakeClaude(() => json({ bio: 1 }));
    expect(await c2.structured(req)).toMatchObject({ ok: false, reason: "invalid_output" });
  });

  it("таймаут SDK → reason timeout", async () => {
    const { claude } = fakeClaude(() => {
      throw new Anthropic.APIConnectionTimeoutError();
    });
    expect(await claude.structured(req)).toMatchObject({ ok: false, reason: "timeout", status: 200 });
  });

  it("RateLimitError → 429 с retry-after", async () => {
    const { claude } = fakeClaude(() => {
      throw new Anthropic.RateLimitError(429, { type: "error" }, "slow down", new Headers({ "retry-after": "7" }));
    });
    expect(await claude.structured(req)).toMatchObject({ ok: false, reason: "upstream_rate_limit", status: 429, retryAfter: "7" });
  });

  it("разбор ошибок по типам SDK", () => {
    const h = new Headers();
    expect(classifyError(new Anthropic.OverloadedError(529, {}, "overloaded", h))).toMatchObject({ reason: "upstream_overloaded", status: 503 });
    expect(classifyError(new Anthropic.AuthenticationError(401, {}, "bad key", h))).toMatchObject({ reason: "upstream_auth", status: 503 });
    expect(classifyError(new Anthropic.BadRequestError(400, {}, "bad", h))).toMatchObject({ reason: "upstream_error", status: 502 });
    expect(classifyError(new Anthropic.NotFoundError(404, {}, "no model", h))).toMatchObject({ reason: "upstream_error", status: 502 });
    expect(classifyError(new Anthropic.APIConnectionError({ message: "down" }))).toMatchObject({ reason: "connection", status: 503 });
    expect(classifyError(new Error("boom"))).toMatchObject({ reason: "upstream_error", status: 502 });
  });
});

describe("серверный fallback", () => {
  it("недописанный JSON до блока fallback игнорируется, берётся ответ запасной модели", async () => {
    const { claude } = fakeClaude(() =>
      message([
        { type: "text", text: '{"name": "Пикс', citations: null },
        { type: "fallback", from: { model: "claude-opus-5-5" }, to: { model: "claude-opus-5" }, trigger: { type: "refusal" } },
        { type: "text", text: JSON.stringify(good), citations: null },
      ]),
    );
    const res = await claude.structured(req);
    expect(res).toMatchObject({ ok: true, data: good, servedByFallbackModel: true });
  });

  it("finalText склеивает текст после последнего fallback", () => {
    const text = finalText([
      { type: "text", text: "a", citations: null },
      { type: "fallback" },
      { type: "text", text: "b", citations: null },
      { type: "text", text: "c", citations: null },
    ] as never);
    expect(text).toBe("bc");
  });

  it("pause_turn продолжается тем же запросом", async () => {
    const { claude, calls } = fakeClaude((_p, n) => (n === 0 ? message([{ type: "server_tool_use", id: "x", name: "web_search", input: {} }], "pause_turn") : json(good)));
    const res = await claude.structured(req);
    expect(res.ok).toBe(true);
    expect(calls).toHaveLength(2);
    expect(calls[1]!.params.messages.at(-1)!.role).toBe("assistant");
  });
});

describe("classifyError: редкие коды API", () => {
  it("408 → timeout, 409 → перегрузка, 413/422 → ошибка конфигурации", async () => {
    const { classifyError } = await import("../src/claude.js");
    const Anthropic = (await import("@anthropic-ai/sdk")).default;
    const mk = (status: number) => Anthropic.APIError.generate(status, { error: { message: "x" } }, "x", new Headers());
    expect(classifyError(mk(408)).reason).toBe("timeout");
    expect(classifyError(mk(409))).toMatchObject({ reason: "upstream_overloaded", status: 503 });
    expect(classifyError(mk(413))).toMatchObject({ reason: "upstream_error", status: 502 });
    expect(classifyError(mk(422))).toMatchObject({ reason: "upstream_error", status: 502 });
  });
});
