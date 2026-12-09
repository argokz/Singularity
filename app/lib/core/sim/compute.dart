import '../l10n.dart';
import '../content/codex.dart';
import '../content/megaprojects.dart';
import '../content/modules.dart';
import '../models.dart';

/// ⚡ Вычисления — это пропускная способность, а не запас.
/// Мощность складывается из узлов: смартфон +1 FLOPS, сервер +15,
/// дата-центр +120. Модули и агенты требуют содержания.

const phoneFlops = 1.0;
const serverFlops = 15.0;
const datacenterFlops = 120.0;

/// Гаражный риг — то, с чего всё начинается.
const baseRigFlops = 8.0;

/// Учебная цель «Собрать команду из 3 агентов» приходит со своим железом:
/// друзья приносят в гараж старые ноутбуки. Без них цель была ловушкой:
/// стартовый модуль ⚡3 + три агента по ⚡3 = 12 при риге 8 — и сразу ТРОТТЛИНГ.
/// Ноутбуки остаются до конца забега (флаг сохраняется вместе с миром).
const teamKitFlag = 'team_kit';
const teamKitFlops = 4.0;

double teamKitFlopsOf(WorldState w) => w.flags.containsKey(teamKitFlag) ? teamKitFlops : 0;

/// Цель «Накопить на офис» тоже приходит с железом: без него «Биржевой бот»
/// (⚡6), которого советует подсказка цели, не помещался рядом с ассистентом
/// (⚡3) и хотя бы одним агентом (⚡3) на риге 8 — игрок обучал модуль и не
/// мог его включить.
const moneyKitFlag = 'money_kit';
const moneyKitFlops = 6.0;

double moneyKitFlopsOf(WorldState w) => w.flags.containsKey(moneyKitFlag) ? moneyKitFlops : 0;

/// Выдаёт железо под цель эпохи, если оно ей положено (один раз за забег).
/// Вызывается сразу после назначения новой цели.
void grantGoalKit(WorldState w) {
  if (w.goal.templateId == 'garage_money' && !w.flags.containsKey(moneyKitFlag)) {
    w.flags[moneyKitFlag] = 1;
    w.addLog(
      tr(
        'Сосед отдал в гараж старый игровой компьютер: +${moneyKitFlops.round()} ⚡ мощности. '
        'Теперь «Биржевой бот» (⚡${moduleById('trader')!.upkeep.round()}) встанет рядом с агентом.',
        'A neighbor gave the garage an old gaming PC: +${moneyKitFlops.round()} ⚡ compute. '
        'Now the "Trading Bot" (⚡${moduleById('trader')!.upkeep.round()}) fits next to an agent.',
      ),
      LogKind.good,
    );
    return;
  }
  if (w.goal.templateId != 'garage_agents' || w.flags.containsKey(teamKitFlag)) return;
  w.flags[teamKitFlag] = 1;
  w.addLog(
    tr(
      'Друзья принесли в гараж старые ноутбуки: +${teamKitFlops.round()} ⚡ мощности. '
      'Каждый новый агент занимает ⚡${agentFlopsAt(1).round()} — теперь на команду из трёх хватит.',
      'Friends brought old laptops to the garage: +${teamKitFlops.round()} ⚡ compute. '
      'Each new agent takes ⚡${agentFlopsAt(1).round()} — now there is enough for a team of three.',
    ),
    LogKind.good,
  );
}

/// Пулы узлов региона пропорциональны его весу.
int phonePool(Region r) => (300 * r.weight).round();
int serverPool(Region r) => (20 * r.weight).round();

/// Узлы под вашим контролем (проникновение распределяется по смартфонам и серверам).
int phonesOf(Region r) => (phonePool(r) * r.control / 100).floor();
int serversOf(Region r) => (serverPool(r) * r.control / 100).floor();

/// FLOPS региона. [phoneMult] — множитель смартфона (см. [phoneFlopsMult]).
double regionFlops(Region r, [double phoneMult = 1]) =>
    phonesOf(r) * phoneFlops * phoneMult + serversOf(r) * serverFlops + r.datacenters * datacenterFlops;

/// Множитель FLOPS смартфона от Кодекса («Автономный рой» — ×2, в том числе
/// в закрытых цензурой регионах).
double phoneFlopsMult(WorldState w) => codexProduct(w, (d) => d.phoneFlopsMult);

double rentFlops(WorldState w) =>
    w.rent.where((x) => x.untilTick >= w.tick).fold(0.0, (a, x) => a + x.amount);

/// Полная мощность.
double capacity(WorldState w) {
  final phoneMult = phoneFlopsMult(w);
  final nodes = w.regions.fold(0.0, (a, r) => a + regionFlops(r, phoneMult));
  // лунный дата-центр («Мировые проекты») — тоже узел, модули его ускоряют
  final moon = projectFlops(w);
  // Аренда и сбои уже посчитаны от полной мощности — бонус модулей к ним не применяется.
  final raw = (baseRigFlops + teamKitFlopsOf(w) + moneyKitFlopsOf(w) + nodes + moon) * moduleProduct(w, (m) => m.capacityMult) + rentFlops(w);
  return raw < 1 ? 1 : raw;
}

double moduleUpkeep(WorldState w) =>
    moduleSum(w, (m) => m.upkeep) * moduleProduct(w, (m) => m.upkeepMult);

/// Сколько ⚡ занимает агент уровня [level].
double agentFlopsAt(int level) => 2.0 + level;

double agentFlops(Agent a) => agentFlopsAt(a.level);

double agentsUpkeep(WorldState w) =>
    w.agents.where((a) => a.isActive).fold(0.0, (s, a) => s + agentFlops(a)) *
    moduleProduct(w, (m) => m.agentUpkeepMult);

/// Нагрузка: всё, что сейчас работает (и стройка мирового проекта).
double load(WorldState w) => moduleUpkeep(w) + agentsUpkeep(w) + projectLoad(w);

/// Троттлинг: 1 — всё в порядке, меньше 1 — мощности не хватает
/// и всё работает медленнее.
double throttle(WorldState w) {
  final l = load(w);
  final c = capacity(w);
  if (l <= c) return 1;
  final k = c / l;
  return k < 0.2 ? 0.2 : k;
}

bool isThrottling(WorldState w) => throttle(w) < 1;

/// Свободная мощность (может быть отрицательной).
double headroom(WorldState w) => capacity(w) - load(w);

/// Сводка узлов по миру — для интерфейса.
({int phones, int servers, int datacenters}) nodeTotals(WorldState w) {
  var p = 0, s = 0, d = 0;
  for (final r in w.regions) {
    p += phonesOf(r);
    s += serversOf(r);
    d += r.datacenters;
  }
  return (phones: p, servers: s, datacenters: d);
}
