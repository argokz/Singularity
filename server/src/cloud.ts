// Облачное сохранение: учётная запись без пароля и почты.
// Первое сохранение создаёт запись и выдаёт секретный токен; сервер хранит
// только его хеш. Перенос на другое устройство — одноразовым кодом из
// 8 знаков, который живёт 15 минут: новое устройство получает своё
// сохранение и собственный токен. Если старого устройства уже нет — по
// постоянному коду восстановления из 16 знаков: сервер хранит только его
// хеш, новый код отменяет прежний. Токены и коды ходят только в теле POST.
import { createHash, randomBytes, randomInt, randomUUID } from "node:crypto";
import type { FastifyInstance } from "fastify";
import { z } from "zod";
import type { NewsStore } from "./db.js";
import type { RateLimiter } from "./rateLimit.js";

/** Сохранение игры (профиль и слоты партий) — не больше 1 МБ JSON. */
export const CLOUD_MAX_BYTES = 1024 * 1024;
export const CLOUD_CODE_TTL_MS = 15 * 60_000;
// без похожих символов: 0/O, 1/I/L
const CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";

const TOKEN_RE = /^[A-Za-z0-9_-]{32,128}$/;
const Token = z.string().regex(TOKEN_RE);
const SaveBody = z.object({ token: Token.optional(), save: z.record(z.string(), z.unknown()) });
const TokenBody = z.object({ token: Token });
const ClaimBody = z.object({ code: z.string().min(4).max(32) });

export const hashToken = (token: string) => createHash("sha256").update(token).digest("hex");
const newToken = () => randomBytes(32).toString("base64url");

export function newTransferCode(random: (n: number) => Buffer = randomBytes): string {
  const bytes = random(8);
  let out = "";
  for (const b of bytes) out += CODE_ALPHABET[b % CODE_ALPHABET.length];
  return `${out.slice(0, 4)}-${out.slice(4)}`;
}

/** Код восстановления: 16 знаков без похожих символов (около 79 бит). */
export function newRecoveryCode(pick: (n: number) => number = randomInt): string {
  let out = "";
  for (let i = 0; i < 16; i++) out += CODE_ALPHABET[pick(CODE_ALPHABET.length)];
  return out.match(/.{4}/g)!.join("-");
}

/** Код как его ввёл человек: регистр, пробелы и дефисы не важны. */
export const normalizeCode = (raw: string) => {
  const s = raw.toUpperCase().replace(/[^A-Z0-9]/g, "");
  return s.length === 8 || s.length === 16 ? s.match(/.{4}/g)!.join("-") : s;
};

/** Код восстановления после нормализации: XXXX-XXXX-XXXX-XXXX. */
export const isRecoveryCode = (code: string) => code.length === 19;

export interface CloudDeps {
  store: NewsStore;
  /** Строгий лимит на погашение кодов по IP: перебор кодов бессмыслен. */
  claimLimiter?: RateLimiter;
  now?: () => Date;
}

export function registerCloud(app: FastifyInstance, deps: CloudDeps) {
  const now = deps.now ?? (() => new Date());
  const bad = (error: string) => ({ fallback: true, reason: "bad_request", error });
  const denied = { fallback: true, reason: "unauthorized", error: "Токен облачного сохранения не подходит." };

  app.post("/v1/cloud/save", { bodyLimit: CLOUD_MAX_BYTES + 4096 }, async (request, reply) => {
    const parsed = SaveBody.safeParse(request.body ?? {});
    if (!parsed.success) return reply.code(400).send(bad("Нужно сохранение игры."));
    const data = JSON.stringify(parsed.data.save);
    if (Buffer.byteLength(data) > CLOUD_MAX_BYTES) return reply.code(413).send({ fallback: true, reason: "too_large" });
    const token = parsed.data.token;
    if (!token) {
      const fresh = newToken();
      const savedAt = deps.store.cloudCreate(randomUUID(), hashToken(fresh), data, now());
      return { fallback: false, token: fresh, saved_at: savedAt };
    }
    const account = deps.store.cloudAccount(hashToken(token));
    if (!account) return reply.code(401).send(denied);
    return { fallback: false, saved_at: deps.store.cloudSave(account, data, now()) };
  });

  app.post("/v1/cloud/load", async (request, reply) => {
    const parsed = TokenBody.safeParse(request.body ?? {});
    if (!parsed.success) return reply.code(400).send(bad("Нужен токен."));
    const account = deps.store.cloudAccount(hashToken(parsed.data.token));
    const saved = account ? deps.store.cloudLoad(account) : null;
    if (!saved) return reply.code(401).send(denied);
    return { fallback: false, save: JSON.parse(saved.data) as unknown, saved_at: saved.saved_at };
  });

  app.post("/v1/cloud/code", async (request, reply) => {
    const parsed = TokenBody.safeParse(request.body ?? {});
    if (!parsed.success) return reply.code(400).send(bad("Нужен токен."));
    const account = deps.store.cloudAccount(hashToken(parsed.data.token));
    if (!account) return reply.code(401).send(denied);
    const code = newTransferCode();
    const at = now();
    deps.store.cloudPutCode(account, code, new Date(at.getTime() + CLOUD_CODE_TTL_MS), at);
    return { fallback: false, code, expires_in: CLOUD_CODE_TTL_MS / 1000 };
  });

  // Постоянный код восстановления (новый отменяет прежний); показывается один раз.
  app.post("/v1/cloud/recovery", async (request, reply) => {
    const parsed = TokenBody.safeParse(request.body ?? {});
    if (!parsed.success) return reply.code(400).send(bad("Нужен токен."));
    const account = deps.store.cloudAccount(hashToken(parsed.data.token));
    if (!account) return reply.code(401).send(denied);
    const code = newRecoveryCode();
    deps.store.cloudSetRecovery(account, hashToken(code), now());
    return { fallback: false, code };
  });

  // Погасить код переноса или воспользоваться кодом восстановления.
  app.post("/v1/cloud/claim", async (request, reply) => {
    const limit = deps.claimLimiter?.hit(request.ip);
    if (limit && !limit.allowed) {
      return reply
        .code(429)
        .header("retry-after", String(limit.retryAfterSec))
        .send({ fallback: true, reason: "rate_limited", scope: limit.scope, retry_after: limit.retryAfterSec });
    }
    const parsed = ClaimBody.safeParse(request.body ?? {});
    if (!parsed.success) return reply.code(400).send(bad("Нужен код переноса."));
    const code = normalizeCode(parsed.data.code);
    const account = isRecoveryCode(code)
      ? deps.store.cloudRecoveryAccount(hashToken(code))
      : deps.store.cloudTakeCode(code, now());
    const saved = account ? deps.store.cloudLoad(account) : null;
    if (!account || !saved) {
      return reply.code(404).send({ fallback: true, reason: "not_found", error: "Код не найден или устарел." });
    }
    const token = newToken();
    deps.store.cloudAddToken(account, hashToken(token), 5, now());
    return { fallback: false, token, save: JSON.parse(saved.data) as unknown, saved_at: saved.saved_at };
  });
}
