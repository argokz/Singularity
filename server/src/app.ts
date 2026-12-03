// HTTP-слой: Fastify, лимиты, проверка запросов и единый формат ответов.
import Fastify, { type FastifyInstance, type FastifyReply } from "fastify";
import type { z } from "zod";
import type { Claude, ClaudeResult } from "./claude.js";
import type { NewsStore } from "./db.js";
import { DEVICE_ID_RE, type RateLimiter } from "./rateLimit.js";
import { scanDeep } from "./safety.js";
import {
  AgentBioRequest,
  ChronicleRequest,
  EndingRequest,
  EventRequest,
  RivalMoveRequest,
  TuringRequest,
} from "./schemas.js";
import {
  generateAgentBio,
  generateChronicle,
  generateEnding,
  generateEvent,
  generateRivalMove,
  generateTuring,
  type StoryDeps,
} from "./story.js";

export interface AppDeps {
  claude: Claude;
  store: NewsStore;
  limiter: RateLimiter;
  timeoutMs: number;
  model: string;
  random?: () => number;
  logLevel?: string;
}

export function buildApp(deps: AppDeps): FastifyInstance {
  const app = Fastify({
    logger: { level: deps.logLevel ?? "info" },
    bodyLimit: 64 * 1024,
  });

  const story: StoryDeps = { claude: deps.claude, timeoutMs: deps.timeoutMs, random: deps.random ?? Math.random };

  // Лимит по устройству для всех /v1/*
  app.addHook("onRequest", async (request, reply) => {
    if (!request.url.startsWith("/v1/")) return;
    const raw = request.headers["x-device-id"];
    const deviceId = Array.isArray(raw) ? raw[0] : raw;
    if (!deviceId || !DEVICE_ID_RE.test(deviceId)) {
      return reply.code(400).send({ fallback: true, reason: "bad_request", error: "Нужен заголовок x-device-id (8–64 символа: латиница, цифры, - и _)." });
    }
    const decision = deps.limiter.hit(deviceId);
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
    return reply.code(status).send({ fallback: true, reason: status === 500 ? "server_error" : "bad_request", error: err.message });
  });

  /** Общая схема эндпоинта: проверка → Claude → фильтр → ответ. */
  function route<Req, Out extends object>(
    path: string,
    schema: z.ZodType<Req, unknown>,
    run: (body: Req) => Promise<ClaudeResult<Out>>,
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
      const result = await run(parsed.data);
      return send(reply, result, request.log);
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

  route("/v1/event", EventRequest, (b) => generateEvent(story, b));
  route("/v1/agent-bio", AgentBioRequest, (b) => generateAgentBio(story, b));
  route("/v1/rival-move", RivalMoveRequest, (b) => generateRivalMove(story, b));
  route("/v1/turing", TuringRequest, (b) => generateTuring(story, b));
  route("/v1/chronicle", ChronicleRequest, (b) => generateChronicle(story, b));
  route("/v1/ending", EndingRequest, (b) => generateEnding(story, b));

  app.get("/v1/news", async () => deps.store.latest());

  app.get("/health", async () => ({ ok: true, model: deps.model }));

  return app;
}
