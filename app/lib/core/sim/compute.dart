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

/// Пулы узлов региона пропорциональны его весу.
int phonePool(Region r) => (300 * r.weight).round();
int serverPool(Region r) => (20 * r.weight).round();

/// Узлы под вашим контролем (проникновение распределяется по смартфонам и серверам).
int phonesOf(Region r) => (phonePool(r) * r.control / 100).floor();
int serversOf(Region r) => (serverPool(r) * r.control / 100).floor();

double regionFlops(Region r) =>
    phonesOf(r) * phoneFlops + serversOf(r) * serverFlops + r.datacenters * datacenterFlops;

double rentFlops(WorldState w) =>
    w.rent.where((x) => x.untilTick >= w.tick).fold(0.0, (a, x) => a + x.amount);

/// Полная мощность.
double capacity(WorldState w) {
  final nodes = w.regions.fold(0.0, (a, r) => a + regionFlops(r));
  // Аренда и сбои уже посчитаны от полной мощности — бонус модулей к ним не применяется.
  final raw = (baseRigFlops + nodes) * moduleProduct(w, (m) => m.capacityMult) + rentFlops(w);
  return raw < 1 ? 1 : raw;
}

double moduleUpkeep(WorldState w) =>
    moduleSum(w, (m) => m.upkeep) * moduleProduct(w, (m) => m.upkeepMult);

double agentFlops(Agent a) => 2.0 + a.level;

double agentsUpkeep(WorldState w) =>
    w.agents.where((a) => a.isActive).fold(0.0, (s, a) => s + agentFlops(a)) *
    moduleProduct(w, (m) => m.agentUpkeepMult);

/// Нагрузка: всё, что сейчас работает.
double load(WorldState w) => moduleUpkeep(w) + agentsUpkeep(w);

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
