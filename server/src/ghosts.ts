// «Призраки» (IDEAS 3.8): ИИ из последней партии игрока становится
// соперником в мире друга. Профиль призрака публичный и короткий: имя ИИ,
// характер, концовка, эпоха, страна — без личных данных. Код призрака
// постоянный, им делятся с друзьями. Победили чужого призрака — его
// владельцу уходит открытка (текст собирает клиент из полей, свободного
// текста сервер не принимает).
import { randomBytes } from "node:crypto";
import type { FastifyInstance } from "fastify";
import { z } from "zod";
import { hashToken } from "./cloud.js";
import type { NewsStore } from "./db.js";
import { sanitizeName } from "./safety.js";

const ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
export const GHOST_CODE_RE = /^[A-HJKMNP-Z2-9]{6}$/;

export function newGhostCode(random: (n: number) => Buffer = randomBytes): string {
  let out = "";
  for (const b of random(6)) out += ALPHABET[b % ALPHABET.length];
  return out;
}

export const normalizeGhostCode = (raw: string) => raw.toUpperCase().replace(/[^A-Z0-9]/g, "");

const Token = z.string().regex(/^[A-Za-z0-9_-]{32,128}$/);
const Id = z.string().regex(/^[a-z_]{0,32}$/);
export const GhostProfile = z.object({
  name: z.string().max(40),
  habit: z.enum(["care", "cunning", "ambition", ""]).default(""),
  ending: Id.default(""),
  era: z.enum(["garage", "startup", "corporation", "singularity"]).default("garage"),
  won: z.boolean().default(false),
  country: z.string().regex(/^[a-z]{2}$/).default("ru"),
});
export type GhostProfile = z.infer<typeof GhostProfile>;

const PublishBody = z.object({ token: Token, ghost: GhostProfile });
const CodeBody = z.object({ code: z.string().min(4).max(12) });
const PostcardBody = z.object({ code: z.string().min(4).max(12), winner: z.string().max(40), era: GhostProfile.shape.era });
const InboxBody = z.object({ token: Token });

export function registerGhosts(app: FastifyInstance, store: NewsStore, now: () => Date = () => new Date()) {
  const bad = (error: string) => ({ fallback: true, reason: "bad_request", error });
  const notFound = { fallback: true, reason: "not_found", error: "Призрак с таким кодом не найден." };
  const denied = { fallback: true, reason: "unauthorized", error: "Токен облачного сохранения не подходит." };

  app.post("/v1/ghost/publish", async (request, reply) => {
    const parsed = PublishBody.safeParse(request.body ?? {});
    if (!parsed.success) return reply.code(400).send(bad("Нужны токен и профиль призрака."));
    const account = store.cloudAccount(hashToken(parsed.data.token));
    if (!account) return reply.code(401).send(denied);
    const ghost = { ...parsed.data.ghost, name: sanitizeName(parsed.data.ghost.name, "Безымянный ИИ") };
    const code = store.ghostPublish(account, JSON.stringify(ghost), () => newGhostCode(), now());
    return { fallback: false, code };
  });

  app.post("/v1/ghost/fetch", async (request, reply) => {
    const parsed = CodeBody.safeParse(request.body ?? {});
    if (!parsed.success) return reply.code(400).send(bad("Нужен код призрака."));
    const found = store.ghostByCode(normalizeGhostCode(parsed.data.code));
    if (!found) return reply.code(404).send(notFound);
    return { fallback: false, ghost: JSON.parse(found.data) as GhostProfile };
  });

  app.post("/v1/ghost/postcard", async (request, reply) => {
    const parsed = PostcardBody.safeParse(request.body ?? {});
    if (!parsed.success) return reply.code(400).send(bad("Нужны код призрака и имя победителя."));
    const found = store.ghostByCode(normalizeGhostCode(parsed.data.code));
    if (!found) return reply.code(404).send(notFound);
    const ghost = JSON.parse(found.data) as GhostProfile;
    const card = {
      winner: sanitizeName(parsed.data.winner, "Безымянный ИИ"),
      ghost: ghost.name,
      era: parsed.data.era,
    };
    store.ghostPostcard(found.account, JSON.stringify(card), 20, now());
    return { fallback: false };
  });

  app.post("/v1/ghost/inbox", async (request, reply) => {
    const parsed = InboxBody.safeParse(request.body ?? {});
    if (!parsed.success) return reply.code(400).send(bad("Нужен токен."));
    const account = store.cloudAccount(hashToken(parsed.data.token));
    if (!account) return reply.code(401).send(denied);
    return {
      fallback: false,
      postcards: store.ghostInbox(account).map((r) => ({ ...(JSON.parse(r.data) as object), at: r.created_at })),
    };
  });
}
