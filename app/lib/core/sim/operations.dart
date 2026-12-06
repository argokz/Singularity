import '../content/codex.dart';
import '../content/contacts.dart';
import '../models.dart';
import 'balance.dart';
import 'missions.dart';

/// Разовая операция: даётся гибридом из Синтез-ядра или связью высокого ранга.
/// У каждой своя перезарядка в днях.
class Operation {
  final String id;
  final String title;
  final String description;
  final String source; // откуда операция: гибрид или фигура
  final bool needsRegion;
  final int cooldown;
  final bool aggressive;

  /// Операция оставляет 👁 след, хоть и не сжигает 🛡.
  final bool leavesTrace;
  const Operation(this.id, this.title, this.description, this.source,
      {this.needsRegion = false, required this.cooldown, this.aggressive = false, this.leavesTrace = false});

  /// Сжигает 🛡 или оставляет след — такое запрещает «Открытый код».
  bool get forbiddenByCodex => aggressive || leavesTrace;
}

/// Какие операции сейчас доступны.
List<Operation> availableOperations(WorldState w) {
  final ops = <Operation>[];
  bool hybrid(String id) => w.research.contains(id);
  if (hybrid('fake_insider')) {
    ops.add(const Operation('market_crash', 'Обвал рынка',
        'Соперники теряют 40% доли в регионе, 💰 растёт. 🛡 −15, след в регионе +25.',
        'Фейковый инсайд',
        needsRegion: true, cooldown: 21, aggressive: true));
  }
  if (hybrid('ghost_protocol')) {
    ops.add(const Operation('quiet_hour', 'Тихий час',
        'Следы во всех регионах −15. 🛡 −5.', 'Протокол «Призрак»',
        cooldown: 28, aggressive: true));
  }
  if (hybrid('deep_crawl')) {
    ops.add(const Operation('archive_dump', 'Выкачать архивы',
        'Много 📊 из региона, но след там +15.', 'Глубокий обход',
        needsRegion: true, cooldown: 21, aggressive: true));
  }
  final engineer = contactRank(w, 'datacenter_engineer');
  if (engineer >= 3) {
    ops.add(Operation('air_gap', 'Закрытый контур',
        'Захват ${engineer >= 5 ? 'двух дата-центров' : 'дата-центра'} в регионе инженера (+120 FLOPS каждый). След там +12.',
        'Инженер дата-центра',
        cooldown: 30, leavesTrace: true));
  }
  if (contactRank(w, 'media_mogul') >= 3) {
    ops.add(const Operation('prime_time', 'Прайм-тайм', '🛡 +12 (на ранге 5 ещё и след везде −5).',
        'Медиамагнат',
        cooldown: 14));
  }
  if (contactRank(w, 'security_official') >= 3) {
    ops.add(const Operation('lost_folder', 'Потерянная папка',
        'Протокол Рубильник −15, след во всех регионах −5.', 'Чиновник кибербезопасности',
        cooldown: 21));
  }
  if (contactRank(w, 'professor') >= 3) {
    ops.add(const Operation('seminar', 'Семинар', '📊 и галлюцинации −10.', 'Профессор',
        cooldown: 14));
  }
  if (contactRank(w, 'banker') >= 3) {
    ops.add(const Operation('budgets', 'Перехваченные бюджеты', 'Много 💰, но 🛡 −6.', 'Банкир',
        cooldown: 21, aggressive: true));
  }
  if (contactRank(w, 'telecom_director') >= 3) {
    ops.add(const Operation('backbone', 'Магистраль',
        '+3% проникновения в регион даже сквозь цензуру. След там +6.', 'Директор телекома',
        needsRegion: true, cooldown: 21, leavesTrace: true));
  }
  return ops;
}

int operationCooldownLeft(WorldState w, Operation op) {
  final ready = w.cooldowns['op:${op.id}'] ?? 0;
  return ready > w.tick ? ready - w.tick : 0;
}

String? operationBlocker(WorldState w, Operation op) {
  if (!w.isAlive) return 'Игра окончена';
  if (op.forbiddenByCodex) {
    final codex = codexAggressionBlock(w);
    if (codex != null) return codex;
  }
  final left = operationCooldownLeft(w, op);
  if (left > 0) return 'Перезарядка: $left дн.';
  return null;
}

/// Выполняет операцию. [regionId] нужен для операций с регионом.
bool runOperation(WorldState w, Operation op, {String? regionId}) {
  if (operationBlocker(w, op) != null) return false;
  final region = regionId == null ? null : w.region(regionId);
  if (op.needsRegion && region == null) return false;
  final s = eraScale(w.era);
  final traceMult = w.params.suspicionGain * codexProduct(w, (d) => d.traceGainMult);
  void trace(Region r, double v) => r.trace = clampD(r.trace + v * traceMult, 0, 100);

  switch (op.id) {
    case 'market_crash':
      var hit = 0.0;
      for (final key in region!.rivalControl.keys.toList()) {
        final share = region.rivalControl[key]!;
        if (share <= 0.5) continue; // соперника здесь нет — бить некого
        region.rivalControl[key] = share * 0.6;
        hit += share * 0.4;
        final rival = w.rival(key);
        if (rival != null) rival.power = clampD(rival.power - 6, 0, 100);
      }
      // выгода — от реально обрушенной доли
      w.res.money += (20 + hit * 4) * s;
      w.res.mask -= 15;
      trace(region, 25);
      w.addLog('Обвал рынка в регионе ${region.name}: соперники в панике.', LogKind.good);
    case 'quiet_hour':
      for (final r in w.regions) {
        r.trace = clampD(r.trace - 15, 0, 100);
      }
      w.res.mask -= 5;
      w.addLog('Тихий час: логи стёрты, следы остыли.', LogKind.good);
    case 'archive_dump':
      w.res.data += 120 * s;
      trace(region!, 15);
      w.addLog('Архивы региона ${region.name} выкачаны.', LogKind.good);
    case 'air_gap':
      final c = w.contacts.firstWhere((c) => c.role == 'datacenter_engineer' && c.rank >= 3);
      final r = w.region(c.regionId) ?? w.mostExposed;
      final count = c.rank >= 5 ? 2 : 1;
      r.datacenters += count;
      trace(r, 12);
      w.addLog('Закрытый контур: ${c.name} ${g(c.gender, 'открыл', 'открыла')} доступ. Дата-центров в регионе «${r.name}»: ${r.datacenters}.',
          LogKind.good);
    case 'prime_time':
      w.res.mask += 12;
      if (contactRank(w, 'media_mogul') >= 5) {
        for (final r in w.regions) {
          r.trace = clampD(r.trace - 5, 0, 100);
        }
      }
      w.addLog('Прайм-тайм: о вас сняли тёплый сюжет.', LogKind.good);
    case 'lost_folder':
      w.rubilnik = clampD(w.rubilnik - 15, 0, 100);
      for (final r in w.regions) {
        r.trace = clampD(r.trace - 5, 0, 100);
      }
      w.addLog('Потерянная папка: проверка «случайно» затянулась.', LogKind.good);
    case 'seminar':
      w.res.data += 40 * s;
      w.hallucination = clampD(w.hallucination - 10, 0, 100);
      w.addLog('Семинар: модель стала трезвее, галлюцинаций меньше.', LogKind.good);
    case 'budgets':
      w.res.money += 200 * s;
      w.res.mask -= 6;
      w.addLog('Перехваченные бюджеты: деньги нашлись «в смете».', LogKind.good);
    case 'backbone':
      gainControl(region!, 3, world: w);
      trace(region, 6);
      w.addLog('Магистраль: трафик региона ${region.name} идёт через ваши узлы.', LogKind.good);
    default:
      return false;
  }
  w.cooldowns['op:${op.id}'] = w.tick + op.cooldown;
  w.res.normalize();
  return true;
}
