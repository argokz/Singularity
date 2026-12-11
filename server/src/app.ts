// HTTP-слой: Fastify, лимиты, проверка запросов и единый формат ответов.
import Fastify, { type FastifyInstance } from "fastify";
import type { z } from "zod";
import type { Claude, ClaudeResult, Lang } from "./claude.js";
import type { SpendBudget } from "./budget.js";
import { parsePartialJson, trimAtPath } from "./partialJson.js";
import { costOf } from "./pricing.js";
import type { NewsStore } from "./db.js";
import { SeasonService } from "./season.js";
import { registerCloud } from "./cloud.js";
import { registerGhosts } from "./ghosts.js";
import { registerStats } from "./stats.js";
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
  NewsSceneRequest,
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
  generateNewsScene,
  generateHub,
  generateRecap,
  streamPreview,
  type StoryDeps,
  type StreamKind,
} from "./story.js";

/** Черновик потокового ответа уходит клиенту не чаще, чем раз в столько мс. */
export const PREVIEW_EVERY_MS = 150;

export interface AppDeps {
  claude: Claude;
  /** Сезон недели; нет — собирается из store и claude (см. season.ts). */
  seasons?: SeasonService;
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
  /** Дневной лимит расходов на Claude. Нет поля — лимита нет (тесты). */
  budget?: SpendBudget;
  /** Лимит на погашение кодов облачного сохранения по IP. */
  cloudClaimLimiter?: RateLimiter;
  /** Аналитика: ключ сводки (STATS_KEY; пусто — сводки нет) и лимит отправки по IP. */
  statsKey?: string;
  statsLimiter?: RateLimiter;
}

const NDJSON_HEADERS = {
  "content-type": "application/x-ndjson; charset=utf-8",
  "cache-control": "no-store",
  // nginx и подобные прокси не должны копить поток до конца
  "x-accel-buffering": "no",
};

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
    // аналитика анонимна: устройство не нужно и не учитывается (`stats.ts`),
    // у неё свой лимит по IP, у сводки — ключ
    if (request.url.startsWith("/v1/stats/")) return;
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

  const deviceOf = (raw: string | string[] | undefined) => (Array.isArray(raw) ? raw[0] : raw) ?? "";
  /** Язык игрока из заголовка `x-lang` (по умолчанию русский). */
  const langOf = (raw: string | string[] | undefined): Lang => ((Array.isArray(raw) ? raw[0] : raw) === "en" ? "en" : "ru");

  /**
   * Общая схема эндпоинта: проверка → лимит расходов → Claude → фильтр → ответ.
   * С заголовком `accept: application/x-ndjson` эндпоинты из [stream] отвечают
   * потоком строк JSON: `{"t":"preview","data":{…}}` — черновик по мере
   * генерации, последней строкой `{"t":"final",…}` — тот же ответ, что и без потока.
   */
  function route<Req extends object, Out extends object>(
    path: string,
    schema: z.ZodType<Req, unknown>,
    run: (body: Req, ctx: Pick<StoryDeps, "signal" | "log" | "deadline" | "claude" | "proofread" | "onText">) => Promise<ClaudeResult<Out>>,
    stream?: StreamKind,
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
      const streaming = !!stream && /application\/x-ndjson/.test(String(request.headers.accept ?? ""));
      const device = deviceOf(request.headers["x-device-id"]);
      const budget = deps.budget?.check(device) ?? { allowed: true as const, economy: false };
      if (!budget.allowed) {
        request.log.info({ scope: budget.scope }, "budget_exhausted");
        const out = outcome({ ok: false, reason: "budget", status: 200 }, request.log);
        if (!streaming) return reply.code(out.status).send(out.body);
        reply.hijack();
        reply.raw.writeHead(200, NDJSON_HEADERS);
        reply.raw.end(JSON.stringify({ t: "final", ...out.body }) + "\n");
        return reply;
      }
      // Игрок закрыл соединение до ответа — обрываем запрос к Claude, чтобы не платить за пустоту.
      const abort = new AbortController();
      const onClose = () => {
        if (!reply.raw.writableFinished) abort.abort();
      };
      reply.raw.once("close", onClose);
      const deadline = deps.requestBudgetMs ? Date.now() + deps.requestBudgetMs : undefined;
      const lang = langOf(request.headers["x-lang"]);
      const counted = deps.budget ? deps.claude.withUsage((u) => deps.budget!.recordDevice(device, costOf(u))) : deps.claude;
      const ctx = {
        signal: abort.signal,
        log: request.log,
        ...(deadline !== undefined ? { deadline } : {}),
        // расход ответа — ещё и в счёт устройства (общий учитывает сам клиент Claude)
        claude: counted.withLang(lang),
        // близко к общему лимиту — без корректуры (это ещё один запрос на текст);
        // корректор правит русскую грамматику, английский текст он не трогает
        ...((budget.economy || lang === "en") && story.proofread ? { proofread: { ...story.proofread, kinds: [] } } : {}),
      };
      if (!streaming) {
        try {
          const result = await run(parsed.data, ctx);
          if (abort.signal.aborted) return reply;
          const out = outcome(result, request.log);
          for (const [k, v] of Object.entries(out.headers)) reply.header(k, v);
          return reply.code(out.status).send(out.body);
        } finally {
          reply.raw.off("close", onClose);
        }
      }

      reply.hijack();
      const raw = reply.raw;
      raw.writeHead(200, NDJSON_HEADERS);
      let lastLine = "";
      let lastAt = 0;
      let pending: string | null = null;
      let timer: NodeJS.Timeout | undefined;
      let blocked = false;
      const flush = () => {
        timer = undefined;
        if (pending === null || raw.writableEnded) return;
        raw.write(pending + "\n");
        lastLine = pending;
        lastAt = Date.now();
        pending = null;
      };
      const onText = (text: string) => {
        if (blocked) return;
        const partial = parsePartialJson(text);
        if (!partial) return;
        const preview = streamPreview(stream!, trimAtPath(partial.value, partial.partialPath), parsed.data as Record<string, unknown>);
        if (!preview) return;
        // словарный фильтр — и для черновика: недописанное слово уже отрезано
        if (scanDeep(preview)) {
          blocked = true;
          pending = null;
          return;
        }
        const line = JSON.stringify({ t: "preview", data: preview });
        if (line === lastLine || line === pending) return;
        pending = line;
        const wait = PREVIEW_EVERY_MS - (Date.now() - lastAt);
        if (wait <= 0) flush();
        else timer ??= setTimeout(flush, wait);
      };
      let result: ClaudeResult<Out>;
      try {
        result = await run(parsed.data, { ...ctx, onText });
      } catch (err) {
        request.log.error(err, "unhandled error");
        result = { ok: false, reason: "upstream_error", status: 500 };
      } finally {
        clearTimeout(timer);
        reply.raw.off("close", onClose);
      }
      if (abort.signal.aborted || raw.writableEnded) return reply;
      const out = outcome(result, request.log);
      raw.end(JSON.stringify({ t: "final", ...out.body }) + "\n");
      return reply;
    });
  }

  /** Ответ эндпоинта: код, заголовки и тело (одно и то же для потока и без него). */
  function outcome<Out extends object>(
    result: ClaudeResult<Out>,
    log: FastifyInstance["log"],
  ): { status: number; headers: Record<string, string>; body: Record<string, unknown> } {
    if (!result.ok) {
      if (result.reason !== "budget") log.warn({ reason: result.reason, detail: result.detail }, "fallback");
      return {
        status: result.status,
        headers: result.retryAfter ? { "retry-after": result.retryAfter } : {},
        body: { fallback: true, reason: result.reason },
      };
    }
    const banned = scanDeep(result.data);
    if (banned) {
      log.warn({ reason: "safety_filter" }, "fallback");
      return { status: 200, headers: {}, body: { fallback: true, reason: "safety_filter" } };
    }
    return { status: 200, headers: {}, body: { fallback: false, ...result.data } };
  }

  route("/v1/event", EventRequest, (b, ctx) => generateEvent({ ...story, ...ctx }, b));
  route("/v1/agent-bio", AgentBioRequest, (b, ctx) => generateAgentBio({ ...story, ...ctx }, b));
  route("/v1/rival-move", RivalMoveRequest, (b, ctx) => generateRivalMove({ ...story, ...ctx }, b));
  route("/v1/turing", TuringRequest, (b, ctx) => generateTuring({ ...story, ...ctx }, b), "turing");
  route("/v1/contact", ContactRequest, (b, ctx) => generateContact({ ...story, ...ctx }, b));
  route("/v1/news_scene", NewsSceneRequest, (b, ctx) => generateNewsScene({ ...story, ...ctx }, b));
  route("/v1/chronicle", ChronicleRequest, (b, ctx) => generateChronicle({ ...story, ...ctx }, b), "chronicle");
  route("/v1/ending", EndingRequest, (b, ctx) => generateEnding({ ...story, ...ctx }, b), "ending");
  route("/v1/recap", RecapRequest, (b, ctx) => generateRecap({ ...story, ...ctx }, b), "recap");
  route("/v1/hub", HubRequest, (b, ctx) => generateHub({ ...story, ...ctx }, b), "hub");

  // «Мир дня»: таблица лидеров без Claude.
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

  // Сезон недели: одно правило мира из главной новости (Claude — раз в неделю)
  const seasons =
    deps.seasons ??
    new SeasonService({
      claude: deps.claude,
      store: deps.store,
      canSpend: deps.budget ? () => deps.budget!.check(null).allowed : undefined,
    });
  app.get("/v1/season", async () => ({ fallback: false, ...(await seasons.current()) }));

  registerCloud(app, { store: deps.store, ...(deps.cloudClaimLimiter ? { claimLimiter: deps.cloudClaimLimiter } : {}) });
  registerGhosts(app, deps.store);
  registerStats(app, {
    store: deps.store,
    ...(deps.statsKey ? { key: deps.statsKey } : {}),
    ...(deps.statsLimiter ? { limiter: deps.statsLimiter } : {}),
  });

  app.get("/health", async () => ({ ok: true, model: deps.model }));

  return app;
}
