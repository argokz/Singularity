// HTTP-слой: Fastify, лимиты, проверка запросов и единый формат ответов.
import Fastify, { type FastifyInstance, type FastifyReply } from "fastify";
import type { z } from "zod";
import type { Claude, ClaudeResult } from "./claude.js";
import type { NewsStore } from "./db.js";
import { DEVICE_ID_RE, type RateLimiter } from "./rateLimit.js";
import type { ProofreadConfig, TrustProxy } from "./config.js";
import type { Voice } from "./voice.js";
import { findBanned, sanitizeName, scanDeep } from "./safety.js";
import {
  AgentBioRequest,
  ChronicleRequest,
  EndingRequest,
  EventRequest,
  RivalMoveRequest,
  TuringRequest,
  ContactRequest,
  DailyScoreRequest,
  HubRequest,
  RecapRequest,
  VoiceRequest,
} from "./schemas.js";
import {
  generateAgentBio,
  generateChronicle,
  generateEnding,
  generateEvent,
  generateRivalMove,
  generateTuring,
  generateContact,
  generateHub,
  generateRecap,
  type StoryDeps,
} from "./story.js";

export interface AppDeps {
  claude: Claude;
  store: NewsStore;
  limiter: RateLimiter;
  /** Второй лимит — по IP: x-device-id клиент придумывает сам, его легко менять. */
  ipLimiter?: RateLimiter;
  timeoutMs: number;
  /** Корректура текстов (по умолчанию выключена: тесты и старые сборки). */
  proofread?: ProofreadConfig;
  /**
   * Сколько клиент ждёт ответа рассказчика, мс (REQUEST_BUDGET_MS). Повторы из-за
   * рода и корректура не выходят за этот срок. Нет поля — срока нет (тесты).
   */
  requestBudgetMs?: number;
  model: string;
  random?: () => number;
  logLevel?: string;
  /** Озвучка реплик ядра (есть, только если задан OPENROUTER_API_KEY). */
  voice?: Voice;
  /** Отдельный, строгий лимит на озвучку: она платная. */
  voiceLimiter?: RateLimiter;
  /** Лимит озвучки по IP: смена x-device-id не даёт бесплатных фраз. */
  voiceIpLimiter?: RateLimiter;
  /**
   * Опция trustProxy в Fastify (по умолчанию false). ВНИМАНИЕ: true без
   * своего обратного прокси позволяет клиенту подделать IP заголовком
   * X-Forwarded-For и обойти все лимиты по IP.
   */
  trustProxy?: TrustProxy;
}

export function buildApp(deps: AppDeps): FastifyInstance {
  const app = Fastify({
    logger: { level: deps.logLevel ?? "info" },
    bodyLimit: 64 * 1024,
    trustProxy: deps.trustProxy ?? false,
  });

  const story: StoryDeps = {
    claude: deps.claude,
    timeoutMs: deps.timeoutMs,
    random: deps.random ?? Math.random,
    ...(deps.proofread ? { proofread: deps.proofread } : {}),
  };

  // Лимит по устройству для всех /v1/*
  app.addHook("onRequest", async (request, reply) => {
    if (!request.url.startsWith("/v1/")) return;
    const raw = request.headers["x-device-id"];
    const deviceId = Array.isArray(raw) ? raw[0] : raw;
    if (!deviceId || !DEVICE_ID_RE.test(deviceId)) {
      return reply.code(400).send({ fallback: true, reason: "bad_request", error: "Нужен заголовок x-device-id (8–64 символа: латиница, цифры, - и _)." });
    }
    const byIp = deps.ipLimiter?.hit(request.ip);
    const decision = byIp && !byIp.allowed ? byIp : deps.limiter.hit(deviceId);
    if (!decision.allowed) {
      return reply
        .code(429)
        .header("retry-after", String(decision.retryAfterSec))
        .send({ fallback: true, reason: "rate_limited", scope: decision.scope, retry_after: decision.retryAfterSec });
    }
  });

  app.setErrorHandler((err: { statusCode?: number; message?: string }, request, reply) => {
    const status = err.statusCode && err.statusCode >= 400 && err.statusCode < 500 ? err.statusCode : 500;
    if (status === 500) request.log.error(err, "unhandled error");
    const reason =
      status === 500 ? "server_error" : status === 413 ? "too_large" : status === 415 ? "unsupported_media_type" : "bad_request";
    return reply.code(status).send({ fallback: true, reason, error: status === 500 ? "Внутренняя ошибка сервера" : err.message });
  });

  /** Общая схема эндпоинта: проверка → Claude → фильтр → ответ. */
  function route<Req, Out extends object>(
    path: string,
    schema: z.ZodType<Req, unknown>,
    run: (body: Req, ctx: Pick<StoryDeps, "signal" | "log" | "deadline">) => Promise<ClaudeResult<Out>>,
  ) {
    app.post(path, async (request, reply) => {
      const parsed = schema.safeParse(request.body ?? {});
      if (!parsed.success) {
        return reply.code(400).send({
          fallback: true,
          reason: "bad_request",
          issues: parsed.error.issues.slice(0, 10).map((i) => ({ path: i.path.join("."), message: i.message })),
        });
      }
      // Игрок закрыл соединение до ответа — обрываем запрос к Claude, чтобы не платить за пустоту.
      const abort = new AbortController();
      const onClose = () => {
        if (!reply.raw.writableFinished) abort.abort();
      };
      reply.raw.once("close", onClose);
      try {
        const deadline = deps.requestBudgetMs ? Date.now() + deps.requestBudgetMs : undefined;
        const result = await run(parsed.data, {
          signal: abort.signal,
          log: request.log,
          ...(deadline !== undefined ? { deadline } : {}),
        });
        if (abort.signal.aborted) return reply;
        return send(reply, result, request.log);
      } finally {
        reply.raw.off("close", onClose);
      }
    });
  }

  function send<Out extends object>(
    reply: FastifyReply,
    result: ClaudeResult<Out>,
    log: FastifyInstance["log"],
  ) {
    if (!result.ok) {
      log.warn({ reason: result.reason, detail: result.detail }, "fallback");
      if (result.retryAfter) reply.header("retry-after", result.retryAfter);
      return reply.code(result.status).send({ fallback: true, reason: result.reason });
    }
    const banned = scanDeep(result.data);
    if (banned) {
      log.warn({ reason: "safety_filter" }, "fallback");
      return reply.code(200).send({ fallback: true, reason: "safety_filter" });
    }
    return reply.code(200).send({ fallback: false, ...result.data });
  }

  route("/v1/event", EventRequest, (b, ctx) => generateEvent({ ...story, ...ctx }, b));
  route("/v1/agent-bio", AgentBioRequest, (b, ctx) => generateAgentBio({ ...story, ...ctx }, b));
  route("/v1/rival-move", RivalMoveRequest, (b, ctx) => generateRivalMove({ ...story, ...ctx }, b));
  route("/v1/turing", TuringRequest, (b, ctx) => generateTuring({ ...story, ...ctx }, b));
  route("/v1/contact", ContactRequest, (b, ctx) => generateContact({ ...story, ...ctx }, b));
  route("/v1/chronicle", ChronicleRequest, (b, ctx) => generateChronicle({ ...story, ...ctx }, b));
  route("/v1/ending", EndingRequest, (b, ctx) => generateEnding({ ...story, ...ctx }, b));
  route("/v1/recap", RecapRequest, (b, ctx) => generateRecap({ ...story, ...ctx }, b));
  route("/v1/hub", HubRequest, (b, ctx) => generateHub({ ...story, ...ctx }, b));

  // «Мир дня»: таблица лидеров без Claude.
  const deviceOf = (raw: string | string[] | undefined) => (Array.isArray(raw) ? raw[0] : raw) ?? "";
  const today = (now = new Date()) => now.toISOString().slice(0, 10);
  const dateOk = (d: string) => {
    const t = Date.parse(`${d}T00:00:00Z`);
    return Number.isFinite(t) && Math.abs(t - Date.parse(`${today()}T00:00:00Z`)) <= 86_400_000;
  };

  app.post("/v1/daily/score", async (request, reply) => {
    const parsed = DailyScoreRequest.safeParse(request.body ?? {});
    if (!parsed.success || !dateOk(parsed.data.date)) {
      return reply.code(400).send({ fallback: true, reason: "bad_request" });
    }
    const b = parsed.data;
    const name = sanitizeName(b.name, "Безымянный ИИ");
    const device = deviceOf(request.headers["x-device-id"]);
    deps.store.saveDailyScore(b.date, device, { name: findBanned(name) ? "Безымянный ИИ" : name, score: b.score, era: b.era, days: b.days });
    return { fallback: false, date: b.date, me: deps.store.dailyRank(b.date, device), top: deps.store.dailyTop(b.date) };
  });

  app.get("/v1/daily/top", async (request) => {
    const q = request.query as { date?: string };
    const date = q.date && /^\d{4}-\d{2}-\d{2}$/.test(q.date) ? q.date : today();
    const device = deviceOf(request.headers["x-device-id"]);
    return { fallback: false, date, me: deps.store.dailyRank(date, device), top: deps.store.dailyTop(date) };
  });

  app.post("/v1/voice", async (request, reply) => {
    const parsed = VoiceRequest.safeParse(request.body ?? {});
    if (!parsed.success) return reply.code(400).send({ fallback: true, reason: "bad_request" });
    if (!deps.voice) return reply.code(503).send({ fallback: true, reason: "no_voice" });
    const device = deviceOf(request.headers["x-device-id"]);
    // сначала IP: если он исчерпан, лимит устройства не тратится
    const byIp = deps.voiceIpLimiter?.hit(request.ip);
    const decision = byIp && !byIp.allowed ? byIp : deps.voiceLimiter?.hit(device);
    if (decision && !decision.allowed) {
      return reply
        .code(429)
        .header("retry-after", String(decision.retryAfterSec))
        .send({ fallback: true, reason: "rate_limited", scope: decision.scope, retry_after: decision.retryAfterSec });
    }
    // текст озвучивается чужим голосом — тот же словарный фильтр, что и для ответов Claude
    if (findBanned(parsed.data.text)) {
      request.log.warn({ reason: "safety_filter" }, "voice fallback");
      return reply.code(200).send({ fallback: true, reason: "safety_filter" });
    }
    const audio = await deps.voice.speak(parsed.data.voice, parsed.data.text);
    if (!audio) return reply.code(502).send({ fallback: true, reason: "voice_failed" });
    return reply.header("content-type", "audio/mpeg").send(audio);
  });

  app.get("/v1/news", async () => deps.store.latest());

  app.get("/health", async () => ({ ok: true, model: deps.model }));

  return app;
}
