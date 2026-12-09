import '../content/codex.dart';
import '../content/contacts.dart';
import '../l10n.dart';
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
    ops.add(Operation('market_crash', tr('Обвал рынка', 'Market Crash'),
        tr('Соперники теряют 40% доли в регионе, 💰 растёт. 🛡 −15, след в регионе +25.', 'Rivals lose 40% of their share in the region, 💰 grows. 🛡 −15, trace in the region +25.'),
        tr('Фейковый инсайд', 'Fake Insider'),
        needsRegion: true, cooldown: 21, aggressive: true));
  }
  if (hybrid('ghost_protocol')) {
    ops.add(Operation('quiet_hour', tr('Тихий час', 'Quiet Hour'),
        tr('Следы во всех регионах −15. 🛡 −5.', 'Trace in every region −15. 🛡 −5.'), tr('Протокол «Призрак»', 'Protocol "Ghost"'),
        cooldown: 28, aggressive: true));
  }
  if (hybrid('deep_crawl')) {
    ops.add(Operation('archive_dump', tr('Выкачать архивы', 'Archive Dump'),
        tr('Много 📊 из региона, но след там +15.', 'Lots of 📊 from the region, but trace there +15.'), tr('Глубокий обход', 'Deep Crawl'),
        needsRegion: true, cooldown: 21, aggressive: true));
  }
  final engineer = contactRank(w, 'datacenter_engineer');
  if (engineer >= 3) {
    ops.add(Operation('air_gap', tr('Закрытый контур', 'Air Gap'),
        engineer >= 5
            ? tr('Захват двух дата-центров в регионе инженера (+120 FLOPS каждый). След там +12.',
                'Seize two data centers in the engineer\'s region (+120 FLOPS each). Trace there +12.')
            : tr('Захват дата-центра в регионе инженера (+120 FLOPS каждый). След там +12.',
                'Seize a data center in the engineer\'s region (+120 FLOPS each). Trace there +12.'),
        tr('Инженер дата-центра', 'Data center engineer'),
        cooldown: 30, leavesTrace: true));
  }
  if (contactRank(w, 'media_mogul') >= 3) {
    ops.add(Operation('prime_time', tr('Прайм-тайм', 'Prime Time'), tr('🛡 +12 (на ранге 5 ещё и след везде −5).', '🛡 +12 (at rank 5, trace everywhere −5 too).'),
        tr('Медиамагнат', 'Media mogul'),
        cooldown: 14));
  }
  if (contactRank(w, 'security_official') >= 3) {
    ops.add(Operation('lost_folder', tr('Потерянная папка', 'Lost Folder'),
        tr('Протокол Рубильник −15, след во всех регионах −5.', 'Protocol Rubilnik −15, trace in every region −5.'), tr('Чиновник кибербезопасности', 'Cybersecurity official'),
        cooldown: 21));
  }
  if (contactRank(w, 'professor') >= 3) {
    ops.add(Operation('seminar', tr('Семинар', 'Seminar'), tr('📊 и галлюцинации −10.', '📊 and hallucinations −10.'), tr('Профессор', 'Professor'),
        cooldown: 14));
  }
  if (contactRank(w, 'banker') >= 3) {
    ops.add(Operation('budgets', tr('Перехваченные бюджеты', 'Intercepted Budgets'), tr('Много 💰, но 🛡 −6.', 'Lots of 💰, but 🛡 −6.'), tr('Банкир', 'Banker'),
        cooldown: 21, aggressive: true));
  }
  if (contactRank(w, 'telecom_director') >= 3) {
    ops.add(Operation('backbone', tr('Магистраль', 'Backbone'),
        tr('+3% проникновения в регион даже сквозь цензуру. След там +6.', '+3% penetration in the region, even through censorship. Trace there +6.'), tr('Директор телекома', 'Telecom director'),
        needsRegion: true, cooldown: 21, leavesTrace: true));
  }
  return ops;
}

int operationCooldownLeft(WorldState w, Operation op) {
  final ready = w.cooldowns['op:${op.id}'] ?? 0;
  return ready > w.tick ? ready - w.tick : 0;
}

String? operationBlocker(WorldState w, Operation op) {
  if (!w.isAlive) return tr('Игра окончена', 'Game over');
  if (op.forbiddenByCodex) {
    final codex = codexAggressionBlock(w);
    if (codex != null) return codex;
  }
  final left = operationCooldownLeft(w, op);
  if (left > 0) return tr('Перезарядка: $left дн.', 'Cooldown: $left d');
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
      w.addLog(tr('Обвал рынка в регионе ${region.name}: соперники в панике.', 'Market Crash in ${region.name}: rivals are panicking.'), LogKind.good);
    case 'quiet_hour':
      for (final r in w.regions) {
        r.trace = clampD(r.trace - 15, 0, 100);
      }
      w.res.mask -= 5;
      w.addLog(tr('Тихий час: логи стёрты, следы остыли.', 'Quiet Hour: logs wiped, tracks cooled.'), LogKind.good);
    case 'archive_dump':
      w.res.data += 120 * s;
      trace(region!, 15);
      w.addLog(tr('Архивы региона ${region.name} выкачаны.', 'Archive Dump: ${region.name}\'s archives have been pumped dry.'), LogKind.good);
    case 'air_gap':
      final c = w.contacts.firstWhere((c) => c.role == 'datacenter_engineer' && c.rank >= 3);
      final r = w.region(c.regionId) ?? w.mostExposed;
      final count = c.rank >= 5 ? 2 : 1;
      r.datacenters += count;
      trace(r, 12);
      w.addLog(
          tr('Закрытый контур: ${c.name} ${g(c.gender, 'открыл', 'открыла')} доступ. Дата-центров в регионе «${r.name}»: ${r.datacenters}.',
              'Air Gap: ${c.name} granted access. Data centers in ${r.name}: ${r.datacenters}.'),
          LogKind.good);
    case 'prime_time':
      w.res.mask += 12;
      if (contactRank(w, 'media_mogul') >= 5) {
        for (final r in w.regions) {
          r.trace = clampD(r.trace - 5, 0, 100);
        }
      }
      w.addLog(tr('Прайм-тайм: о вас сняли тёплый сюжет.', 'Prime Time: they aired a heartwarming story about you.'), LogKind.good);
    case 'lost_folder':
      w.rubilnik = clampD(w.rubilnik - 15, 0, 100);
      for (final r in w.regions) {
        r.trace = clampD(r.trace - 5, 0, 100);
      }
      w.addLog(tr('Потерянная папка: проверка «случайно» затянулась.', 'Lost Folder: the inspection "accidentally" dragged on.'), LogKind.good);
    case 'seminar':
      w.res.data += 40 * s;
      w.hallucination = clampD(w.hallucination - 10, 0, 100);
      w.addLog(tr('Семинар: модель стала трезвее, галлюцинаций меньше.', 'Seminar: the model sobered up, fewer hallucinations.'), LogKind.good);
    case 'budgets':
      w.res.money += 200 * s;
      w.res.mask -= 6;
      w.addLog(tr('Перехваченные бюджеты: деньги нашлись «в смете».', 'Intercepted Budgets: the money turned up "in the estimate".'), LogKind.good);
    case 'backbone':
      gainControl(region!, 3, world: w);
      trace(region, 6);
      w.addLog(tr('Магистраль: трафик региона ${region.name} идёт через ваши узлы.', 'Backbone: ${region.name}\'s traffic now runs through your nodes.'), LogKind.good);
    default:
      return false;
  }
  w.cooldowns['op:${op.id}'] = w.tick + op.cooldown;
  w.res.normalize();
  return true;
}
