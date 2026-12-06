// `npm run news:refresh` — обновить мировую ленту один раз и выйти.
// Делает живые запросы к Claude с веб-поиском (это платно).
import Anthropic from "@anthropic-ai/sdk";
import { Claude } from "../claude.js";
import { loadConfig } from "../config.js";
import { NewsStore } from "../db.js";
import { refreshNews } from "./refresh.js";

const config = loadConfig();
const store = new NewsStore(config.dbPath);
const claude = new Claude(new Anthropic(), config.model, config.taskModels);

try {
  const result = await refreshNews({ claude, store, model: config.model });
  if (result.ok) {
    console.log(`Лента обновлена: ${result.kept} новостей (выпуск #${result.batchId}).`);
    for (const d of result.dropped) console.log(`  отсеяно: ${d.reason} — ${d.headline}`);
  } else {
    console.error(`Не удалось обновить ленту: этап ${result.stage}, причина ${result.reason}.`);
    for (const d of result.dropped ?? []) console.error(`  отсеяно: ${d.reason} — ${d.headline}`);
    process.exitCode = 1;
  }
} finally {
  store.close();
}
