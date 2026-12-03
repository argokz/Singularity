// Точка входа: `npm start`.
import Anthropic from "@anthropic-ai/sdk";
import { buildApp } from "./app.js";
import { Claude } from "./claude.js";
import { loadConfig } from "./config.js";
import { NewsStore } from "./db.js";
import { startNewsScheduler } from "./news/refresh.js";
import { RateLimiter } from "./rateLimit.js";

const config = loadConfig();
const store = new NewsStore(config.dbPath);
const claude = new Claude(new Anthropic(), config.model);
const limiter = new RateLimiter({ perMinute: config.ratePerMinute, perDay: config.ratePerDay });

const app = buildApp({ claude, store, limiter, timeoutMs: config.timeoutMs, model: config.model, logLevel: config.logLevel });

const stopNews = config.newsAutoRefresh
  ? startNewsScheduler({ claude, store, model: config.model }, app.log)
  : () => {};

const shutdown = async () => {
  stopNews();
  await app.close();
  store.close();
  process.exit(0);
};
process.on("SIGINT", () => void shutdown());
process.on("SIGTERM", () => void shutdown());

await app.listen({ host: config.host, port: config.port });
app.log.info(`Singularity Inc.: сервер слушает ${config.host}:${config.port}, модель ${config.model}`);
