// Точка входа: `npm start`.
import Anthropic from "@anthropic-ai/sdk";
import { buildApp } from "./app.js";
import { SpendBudget } from "./budget.js";
import { Claude } from "./claude.js";
import { loadConfig } from "./config.js";
import { NewsStore } from "./db.js";
import { costOf } from "./pricing.js";
import { startNewsScheduler } from "./news/refresh.js";
import { RateLimiter } from "./rateLimit.js";
import { Voice } from "./voice.js";

const config = loadConfig();
const store = new NewsStore(config.dbPath);
// Каждый ответ Claude (истории, корректура, новости) идёт в общий дневной расход.
const budget = new SpendBudget(store, config.budget);
const claude = new Claude(new Anthropic(), config.model, config.taskModels, (u) => budget.recordGlobal(costOf(u)));
const limiter = new RateLimiter({ perMinute: config.ratePerMinute, perDay: config.ratePerDay });
// По IP втрое мягче: за одним роутером может играть вся семья.
const ipLimiter = new RateLimiter({ perMinute: config.ratePerMinute * 3, perDay: config.ratePerDay * 3 });

// Голос ИИ — только при ключе OpenRouter; лимит строже: озвучка платная.
const voice = config.openRouterKey
  ? new Voice({
      apiKey: config.openRouterKey,
      cacheDir: config.voiceCacheDir,
      cacheMaxFiles: config.voiceCacheMaxFiles,
      cacheMaxBytes: config.voiceCacheMaxBytes,
    })
  : undefined;
voice?.startCacheJanitor();
const voiceLimiter = new RateLimiter({ perMinute: config.voicePerMinute, perDay: config.voicePerDay });
const voiceIpLimiter = new RateLimiter({ perMinute: config.voiceIpPerMinute, perDay: config.voiceIpPerDay });
// коды переноса: 5 попыток в минуту и 30 в сутки с одного IP — перебор 31⁸ кодов бессмыслен
const cloudClaimLimiter = new RateLimiter({ perMinute: 5, perDay: 30 });
// сводки партий: партия длится часы, так что с одного IP хватит с запасом
const statsLimiter = new RateLimiter({ perMinute: 6, perDay: 200 });

const app = buildApp({
  claude,
  store,
  limiter,
  ipLimiter,
  voice,
  voiceLimiter,
  voiceIpLimiter,
  cloudClaimLimiter,
  statsLimiter,
  statsKey: config.statsKey,
  trustProxy: config.trustProxy,
  timeoutMs: config.timeoutMs,
  proofread: config.proofread,
  requestBudgetMs: config.requestBudgetMs,
  budget,
  model: config.model,
  logLevel: config.logLevel,
});

const stopNews = config.newsAutoRefresh
  ? startNewsScheduler({ claude, store, model: config.model, canSpend: () => budget.check(null).allowed }, app.log)
  : () => {};

const shutdown = async () => {
  stopNews();
  voice?.stopCacheJanitor();
  await app.close();
  store.close();
  process.exit(0);
};
process.on("SIGINT", () => void shutdown());
process.on("SIGTERM", () => void shutdown());

await app.listen({ host: config.host, port: config.port });
app.log.info(`Singularity Inc.: сервер слушает ${config.host}:${config.port}, модель ${config.model}`);
{
  const { spentUsd } = budget.today();
  const usd = (v: number) => (v > 0 ? `$${v}` : "без лимита");
  app.log.info(
    `Лимит расходов на Claude за сутки (UTC): ${usd(config.budget.dailyUsd)}, на устройство ${usd(config.budget.deviceDailyUsd)}; сегодня потрачено $${spentUsd.toFixed(3)}`,
  );
}
