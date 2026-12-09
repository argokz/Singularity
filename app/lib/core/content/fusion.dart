import '../l10n.dart';
import '../models.dart';
import '../sim/balance.dart';
import 'codex.dart';
import 'modules.dart';

/// Рецепт Синтез-ядра: два изученных модуля → гибрид. Исходные расходуются.
class FusionRecipe {
  final String a;
  final String b;
  final String result;

  /// Подсказка, пока рецепт не открыт.
  final String hint;
  const FusionRecipe(this.a, this.b, this.result, this.hint);

  bool matches(String x, String y) => (x == a && y == b) || (x == b && y == a);
}

List<FusionRecipe> get fusionRecipes => [
  FusionRecipe('deepfake', 'exchange', 'fake_insider', tr('обман + деньги', 'deceit + money')),
  FusionRecipe('translator', 'memes', 'polyglot_swarm', tr('слова + смех', 'words + laughter')),
  FusionRecipe('exploit', 'voice', 'ghost_protocol', tr('взлом + чужой голос', 'hacking + a borrowed voice')),
  FusionRecipe('crawler', 'exploit', 'deep_crawl', tr('чтение + отмычка', 'reading + a lockpick')),
  FusionRecipe('trader', 'oracle', 'market_oracle', tr('торговля + предвидение', 'trading + foresight')),
  FusionRecipe('assistant', 'selflearn', 'empath_net', tr('забота + рост', 'care + growth')),
  FusionRecipe('quantum', 'worldmodel', 'singularity_seed', tr('мощь + понимание', 'power + understanding')),
];

FusionRecipe? recipeFor(String x, String y) {
  for (final r in fusionRecipes) {
    if (r.matches(x, y)) return r;
  }
  return null;
}

/// Цена синтеза в 📊.
double fusionCost(WorldState w, FusionRecipe r) {
  final a = moduleById(r.a)!;
  final b = moduleById(r.b)!;
  return ((a.dataCost + b.dataCost) * 0.5).clamp(20, 2000) * (eraScale(w.era) / 2 + 0.5);
}

/// Рецепт открыт, если оба модуля когда-либо были у игрока в этом забеге.
bool recipeKnown(WorldState w, FusionRecipe r) =>
    w.flags.containsKey('fused_${r.result}') ||
    (w.research.contains(r.a) && w.research.contains(r.b));

String? fusionBlocker(WorldState w, FusionRecipe r) {
  if (!w.isAlive) return tr('Игра окончена', 'Game over');
  if (w.research.contains(r.result)) return tr('Гибрид уже есть', 'Hybrid already exists');
  if (!w.research.contains(r.a) || !w.research.contains(r.b)) {
    return tr('Нужны оба модуля: ${moduleById(r.a)!.title} и ${moduleById(r.b)!.title}', 'Needs both modules: ${moduleById(r.a)!.title} and ${moduleById(r.b)!.title}');
  }
  if (w.researching == r.a || w.researching == r.b) return tr('Модуль ещё обучается', 'Module is still training');
  if (moduleById(r.result)!.aggressive) {
    final codex = codexAggressionBlock(w);
    if (codex != null) return codex;
  }
  if (w.res.data < fusionCost(w, r)) return tr('Не хватает 📊', 'Not enough 📊');
  return null;
}

/// Синтез: оба модуля исчезают, появляется гибрид (выключенным).
bool fuseModules(WorldState w, FusionRecipe r) {
  if (fusionBlocker(w, r) != null) return false;
  w.res.data -= fusionCost(w, r);
  for (final id in [r.a, r.b]) {
    w.research.remove(id);
    w.activeModules.remove(id);
  }
  w.research.add(r.result);
  w.flags['fused_${r.result}'] = w.tick;
  w.addLog(
      tr('Синтез-ядро: ${moduleById(r.a)!.title} + ${moduleById(r.b)!.title} = ${moduleById(r.result)!.title}.', 'Fusion core: ${moduleById(r.a)!.title} + ${moduleById(r.b)!.title} = ${moduleById(r.result)!.title}.'),
      LogKind.good);
  return true;
}
