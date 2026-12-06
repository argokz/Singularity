// ignore_for_file: avoid_print
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/bot.dart';
import 'package:voskhod/core/sim/compute.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';

void main() {
  final w = generateRun(seed: 1234, difficulty: Difficulty.engineer);
  final rng = Rng(99);
  final bot = BalanceBot();
  while (w.isAlive && w.tick < 300) {
    while (w.eventsDue > 0) {
      enqueueEvent(w, syntheticEvent(w, rng));
    }
    bot.decide(w, rng);
    bot.act(w, rng);
    advanceTick(w);
    if (w.tick % 3 == 0 || !w.isAlive) {
      print('${w.tick} ${w.era.name} goal=${w.goal.templateId} prog=${(goalProgress(w) * 100).round()} '
          'ctl=${w.worldControl.toStringAsFixed(1)} cap=${capacity(w).round()} load=${load(w).round()} '
          'data=${w.res.data.round()} money=${w.res.money.round()} mask=${w.res.mask.round()} alarm=${w.alarm.round()} '
          'rub=${w.rubilnik.round()} mods=${w.activeModules.length}/${w.research.length} agents=${w.activeAgents.length}');
    }
  }
  print(w.log.where((l) => l.text.contains('Эпоха')).map((l) => '${l.tick}: ${l.text}').join('\n'));
}
