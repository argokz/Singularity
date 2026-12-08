// Дневной лимит расходов на Claude: общий на сервер и на одно устройство.
// Исчерпан — рассказчик молчит до полуночи UTC, игра берёт локальные тексты
// (как без сети). Ближе к общему лимиту выключается корректура: она добавляет
// к тексту ещё один запрос.
//
// Расход записывается после каждого ответа, а проверяется перед запросом,
// поэтому запросы, начатые одновременно, могут чуть превысить лимит.
import type { NewsStore } from "./db.js";

export interface BudgetLimits {
  /** Общий лимит за сутки, USD (0 — без лимита). */
  dailyUsd: number;
  /** Лимит одного устройства за сутки, USD (0 — без лимита). */
  deviceDailyUsd: number;
  /** С какой доли общего лимита выключать корректуру (1 — не выключать). */
  economyAt: number;
}

export type BudgetDecision =
  | { allowed: true; economy: boolean }
  | { allowed: false; scope: "global" | "device" };

type SpendStore = Pick<NewsStore, "addSpend" | "spendOn" | "pruneSpend">;

const dayOf = (d: Date) => d.toISOString().slice(0, 10);

export class SpendBudget {
  private prunedDay = "";

  constructor(
    private readonly store: SpendStore,
    readonly limits: BudgetLimits,
    private readonly now: () => Date = () => new Date(),
  ) {}

  /** Можно ли сейчас звать Claude (device = null — служебный запрос без устройства). */
  check(device: string | null): BudgetDecision {
    const day = dayOf(this.now());
    const { dailyUsd, deviceDailyUsd, economyAt } = this.limits;
    const total = this.store.spendOn(day, null);
    if (dailyUsd > 0 && total >= dailyUsd) return { allowed: false, scope: "global" };
    if (device !== null && deviceDailyUsd > 0 && this.store.spendOn(day, device) >= deviceDailyUsd) {
      return { allowed: false, scope: "device" };
    }
    return { allowed: true, economy: dailyUsd > 0 && total >= dailyUsd * economyAt };
  }

  /** Общий расход (любой запрос к Claude, включая новости). */
  recordGlobal(usd: number): void {
    const now = this.now();
    const day = dayOf(now);
    this.store.addSpend(day, null, usd);
    if (day !== this.prunedDay) {
      this.prunedDay = day;
      this.store.pruneSpend(dayOf(new Date(now.getTime() - 14 * 86_400_000)));
    }
  }

  /** Расход устройства (в дополнение к общему). */
  recordDevice(device: string, usd: number): void {
    this.store.addSpend(dayOf(this.now()), device, usd);
  }

  /** Сводка за сегодня — для /health и логов. */
  today(): { day: string; spentUsd: number; limitUsd: number } {
    const day = dayOf(this.now());
    return { day, spentUsd: this.store.spendOn(day, null), limitUsd: this.limits.dailyUsd };
  }
}
