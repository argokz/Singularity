// ignore_for_file: avoid_print
// Запуск: dart run tool/balance_bot.dart [забегов_на_сложность] [skill] [-v]
//         [--skip=codex,product,deals,absorb,cartel,buyout,projects,rescue,
//                 pairs,idea,contracts,route_case,core_proposals,
//                 deadlines,extension]
//         [--persona=mixed|kind|sneaky|greedy|all] [--endings] [--lore]
//         [--seed=N]
// --skip выключает новые рычаги бота, чтобы оценить вклад каждого.
// --persona задаёт стиль сюжетных решений бота (по умолчанию mixed — обычный
// бот баланса); all — прогнать все стили подряд.
// --endings печатает, какие концовки выпали (победы и эпилоги проигрышей),
// стиль игрока и средние привычки ядра в конце забега.
// --seed=N сдвигает начальное зерно забегов (по умолчанию 1000), чтобы
// проверить, что результат устойчив, а не случаен.
// --seasons гоняет «Инженера» и «Архитектора» по каждому сезону недели
// (первая строка — без сезона).
// --protocols гоняет «Сингулярность» по ступеням Протоколов НУЛЯ 0–10
// вместо четырёх сложностей.
// --lore считает, что фрагмент «Письмо самому себе» найден (опытный игрок):
// только тогда возможна секретная концовка.
import 'package:voskhod/core/content/endings.dart';
import 'package:voskhod/core/content/protocols.dart';
import 'package:voskhod/core/content/seasons.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/bot.dart';
import 'package:voskhod/core/sim/world_tick.dart';

void main(List<String> args) {
  final positional = args.where((a) => !a.startsWith('-')).toList();
  final runs = positional.isNotEmpty ? int.parse(positional[0]) : 500;
  final skill = positional.length > 1 ? double.parse(positional[1]) : 0.7;
  final verbose = args.contains('-v');
  final endings = args.contains('--endings');
  final lore = args.contains('--lore') ? {secretLoreFragment} : <String>{};
  String? opt(String name) =>
      args.where((a) => a.startsWith('--$name=')).firstOrNull?.substring(name.length + 3);
  final skipArg = opt('skip');
  final skip = skipArg == null ? <String>{} : skipArg.split(',').where((s) => s.isNotEmpty).toSet();
  final baseSeed = int.parse(opt('seed') ?? '1000');
  final seasonSweep = args.contains('--seasons');
  final levels = args.contains('--protocols')
      ? [for (var p = 0; p <= maxProtocol; p++) (Difficulty.singularity, p, null)]
      : seasonSweep
          ? [
              for (final d in [Difficulty.engineer, Difficulty.architect])
                for (final r in [null, ...seasonRules])
                  (d, 0, r == null ? null : Season(week: 'bot', mod: r.id, title: r.title, text: r.text)),
            ]
          : [for (final d in Difficulty.values) (d, 0, null)];
  final personaArg = opt('persona') ?? 'mixed';
  final personas = personaArg == 'all'
      ? BotPersona.values
      : [BotPersona.values.firstWhere((p) => p.name == personaArg)];
  print('Забегов на сложность: $runs, мастерство бота: $skill'
      '${skip.isEmpty ? '' : ', без рычагов: ${skip.join(', ')}'}\n');
  for (final persona in personas) {
    if (personas.length > 1 || persona != BotPersona.mixed) print('=== стиль бота: ${persona.name} ===\n');
    final allWins = <String, int>{};
    var allWinCount = 0;
    for (final (d, protocol, season) in levels) {
      var wins = 0;
      var winTicks = 0;
      var totalTicks = 0;
      final reasons = <LossReason, int>{};
      final eras = <Era, int>{};
      final goalFails = <String, List<double>>{};
      final sus = <String, double>{};
      final levers = <String, int>{};
      final winEndings = <String, int>{};
      final lossEndings = <String, int>{};
      final stances = <PlayerStance, int>{};
      final habitSum = {for (final h in Habit.values) h: 0.0};
      var mismatches = 0;
      suspicionDebug = {};
      var allTicks = 0;
      for (var i = 0; i < runs; i++) {
        final r = simulateRun(baseSeed + i * 7919, runFactory(d, withCampaign: true, protocol: protocol, season: season),
            skill: skill, skip: skip, persona: persona);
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
        if (endings) {
          final e = resolveEnding(r.world, loreFound: lore);
          final bucket = e == null ? lossEndings : (e.def.won ? winEndings : lossEndings);
          final id = e?.id ?? 'не закончен';
          bucket[id] = (bucket[id] ?? 0) + 1;
          if (e != null && e.def.won) {
            allWins[id] = (allWins[id] ?? 0) + 1;
            allWinCount++;
            if (e.mismatch) mismatches++;
          }
          final st = playerStance(r.world);
          stances[st] = (stances[st] ?? 0) + 1;
          for (final h in Habit.values) {
            habitSum[h] = habitSum[h]! + (r.world.habits[h] ?? 0);
          }
        }
      }
      final pct = (wins * 100 / runs).toStringAsFixed(1);
      final label = protocol > 0
          ? 'Протокол $protocol'
          : season != null
              ? '${d.params.title[0]}·${season.rule.title}'
              : d.params.title;
      print('${label.padRight(14)} победы $pct%  средняя длина ${(totalTicks / runs).toStringAsFixed(0)} дн.'
          '${wins > 0 ? ', победа за ${(winTicks / wins).toStringAsFixed(0)} дн.' : ''}');
      print('   проигрыши: ${reasons.entries.map((e) => '${lossReasonTitles[e.key]} ${e.value}').join(', ')}');
      if (verbose) {
        print('   👁 в тике: ${suspicionDebug!.entries.map((e) => '${e.key} ${(e.value / allTicks).toStringAsFixed(2)}').join(', ')}');
        print('   рычаги на забег: ${(levers.keys.toList()..sort()).map((k) => '$k ${(levers[k]! / runs).toStringAsFixed(2)}').join(', ')}');
        print('   👁 за тик: ${sus.entries.map((e) => '${e.key} ${(e.value / runs).toStringAsFixed(2)}').join(', ')}');
        for (final e in goalFails.entries) {
          final avg = e.value.fold(0.0, (a, b) => a + b) / e.value.length;
          print('   погибли на цели ${e.key}: ${e.value.length} (прогресс в среднем ${(avg * 100).toStringAsFixed(0)}%)');
        }
      }
      print('   дошли до эпохи: ${Era.values.map((e) => '${eraTitles[e]} ${eras[e] ?? 0}').join(', ')}');
      if (endings) {
        print('   концовки побед: ${_counts(winEndings, wins)}'
            '${wins > 0 ? ' (спор характера: $mismatches)' : ''}');
        print('   эпилоги проигрышей: ${_counts(lossEndings, runs - wins)}');
        print('   стиль игрока: ${PlayerStance.values.map((s) => '${s.name} ${stances[s] ?? 0}').join(', ')}');
        print('   привычки в конце (среднее): '
            '${Habit.values.map((h) => '${habitTitles[h]} ${(habitSum[h]! / runs).toStringAsFixed(0)}').join(', ')}');
      }
      print('');
    }
    if (endings && allWinCount > 0) {
      print('   все победы (${persona.name}): ${_counts(allWins, allWinCount)}\n');
    }
  }
}

/// «Хранитель 41 (35%), Тень 12 (10%)…» — по убыванию.
String _counts(Map<String, int> m, int total) {
  if (m.isEmpty) return '—';
  final keys = m.keys.toList()..sort((a, b) => m[b]!.compareTo(m[a]!));
  return keys.map((k) {
    final title = endingById(k)?.title ?? k;
    final share = total > 0 ? ' (${(m[k]! * 100 / total).toStringAsFixed(0)}%)' : '';
    return '$title ${m[k]}$share';
  }).join(', ');
}
