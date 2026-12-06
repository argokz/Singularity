// ignore_for_file: avoid_print
// Запуск: dart run tool/balance_bot.dart [забегов_на_сложность] [skill] [-v]
//         [--skip=codex,product,deals,absorb,cartel,buyout,projects,rescue,
//                 pairs,idea,contracts]
// --skip выключает новые рычаги бота, чтобы оценить вклад каждого.
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/bot.dart';
import 'package:voskhod/core/sim/world_tick.dart';

void main(List<String> args) {
  final positional = args.where((a) => !a.startsWith('-')).toList();
  final runs = positional.isNotEmpty ? int.parse(positional[0]) : 500;
  final skill = positional.length > 1 ? double.parse(positional[1]) : 0.7;
  final verbose = args.contains('-v');
  final skipArg = args.where((a) => a.startsWith('--skip=')).firstOrNull;
  final skip = skipArg == null
      ? <String>{}
      : skipArg.substring('--skip='.length).split(',').where((s) => s.isNotEmpty).toSet();
  print('Забегов на сложность: $runs, мастерство бота: $skill'
      '${skip.isEmpty ? '' : ', без рычагов: ${skip.join(', ')}'}\n');
  for (final d in Difficulty.values) {
    var wins = 0;
    var winTicks = 0;
    var totalTicks = 0;
    final reasons = <LossReason, int>{};
    final eras = <Era, int>{};
    final goalFails = <String, List<double>>{};
    final sus = <String, double>{};
    final levers = <String, int>{};
    suspicionDebug = {};
    var allTicks = 0;
    for (var i = 0; i < runs; i++) {
      final r = simulateRun(1000 + i * 7919, runFactory(d, withCampaign: true),
          skill: skill, skip: skip);
      if (r.status == RunStatus.won) {
        wins++;
        winTicks += r.ticks;
      }
      if (r.status == RunStatus.lost) reasons[r.reason] = (reasons[r.reason] ?? 0) + 1;
      eras[r.era] = (eras[r.era] ?? 0) + 1;
      r.levers.forEach((k, v) => levers[k] = (levers[k] ?? 0) + v);
      r.suspicion.forEach((k, v) => sus[k] = (sus[k] ?? 0) + v / r.ticks);
      if (r.status == RunStatus.lost) {
        (goalFails[r.goalId] ??= []).add(r.goalProgress);
      }
      totalTicks += r.ticks;
      allTicks += r.ticks;
    }
    final pct = (wins * 100 / runs).toStringAsFixed(1);
    print('${d.params.title.padRight(14)} победы $pct%  средняя длина ${(totalTicks / runs).toStringAsFixed(0)} дн.'
        '${wins > 0 ? ', победа за ${(winTicks / wins).toStringAsFixed(0)} дн.' : ''}');
    print('   проигрыши: ${reasons.entries.map((e) => '${lossReasonTitles[e.key]} ${e.value}').join(', ')}');
    if (verbose) {
      print('   👁 в тике: ${suspicionDebug!.entries.map((e) => '${e.key} ${(e.value / allTicks).toStringAsFixed(2)}').join(', ')}');
      print('   рычаги на забег: ${(levers.keys.toList()..sort()).map((k) => '$k ${(levers[k]! / runs).toStringAsFixed(1)}').join(', ')}');
      print('   👁 за тик: ${sus.entries.map((e) => '${e.key} ${(e.value / runs).toStringAsFixed(2)}').join(', ')}');
      for (final e in goalFails.entries) {
        final avg = e.value.fold(0.0, (a, b) => a + b) / e.value.length;
        print('   погибли на цели ${e.key}: ${e.value.length} (прогресс в среднем ${(avg * 100).toStringAsFixed(0)}%)');
      }
    }
    print('   дошли до эпохи: ${Era.values.map((e) => '${eraTitles[e]} ${eras[e] ?? 0}').join(', ')}\n');
  }
}
