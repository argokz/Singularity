import '../content/contacts.dart';
import '../content/modules.dart';
import '../content/world_content.dart';
import '../content/countries.dart';
import '../l10n.dart';
import '../models.dart';
import '../rng.dart';
import 'flagship.dart';

/// Какую карточку просить у рассказчика. Тип и главного героя выбирает игра,
/// а не модель: иначе события сползают в один и тот же сюжет с одними лицами.
class StoryPlan {
  final String kind;
  final Map<String, Object?> focus;

  /// Новость для типа `news` (одна, ещё не обыгранная).
  final String? newsId;

  /// Персонажи кампании — только для типа `campaign`.
  final List<Map<String, String>> cast;

  const StoryPlan(this.kind, this.focus, {this.newsId, this.cast = const []});
}

/// Постоянные персонажи кампании (имена — по стране партии): в обычных
/// карточках их нет.
List<Map<String, String>> campaignCastFor(Cast cast) => [
      {'name': cast.guide.full.nom, 'role': tr('автобусный кооператив и городские пилоты', 'bus cooperative and city pilots'), 'gender': 'f'},
      {'name': cast.investor.full.nom, 'role': tr('инвестор фонда', 'fund investor'), 'gender': 'm'},
      {'name': cast.journalist.full.nom, 'role': tr('журналистка и независимая проверка', 'journalist and independent review'), 'gender': 'f'},
    ];

/// Базовые веса типов карточек.
const _baseWeights = {
  'rival': 14.0,
  'region': 14.0,
  'agent': 14.0,
  'contact': 8.0,
  'module': 9.0,
  'news': 14.0,
  'crisis': 7.0,
  'opportunity': 9.0,
  'humor': 10.0,
  'campaign': 5.0,
};

/// Сколько последних карточек помнит рассказчик.
const storyMemorySize = 10;

/// Веса типов карточек прямо сейчас: что доступно, что было недавно
/// и к каким сюжетам тянет флагманский продукт.
Map<String, double> storyWeights(WorldState w, {required List<({String id, String headline})> unusedNews}) {
  final hasRivals = w.rivals.any((r) => !r.defeated && r.activeFrom <= w.tick);
  final hasModules = w.activeModules.any((id) => moduleById(id) != null);
  final recent = w.storyMemory.reversed.take(3).map((m) => m.kind).toList();

  final weights = <String, double>{};
  _baseWeights.forEach((kind, base) {
    final available = switch (kind) {
      'rival' => hasRivals,
      'agent' => w.activeAgents.isNotEmpty,
      'contact' => w.contacts.isNotEmpty,
      'module' => hasModules,
      'news' => unusedNews.isNotEmpty,
      'campaign' => w.flags.containsKey('campaign_v1'),
      _ => true,
    };
    if (!available) return;
    if (recent.isNotEmpty && recent.first == kind) return; // не два раза подряд
    weights[kind] = (recent.contains(kind) ? base * 0.4 : base) * productStoryBias(w, kind);
  });
  return weights;
}

/// Выбирает тип карточки и героя. Отдельный ГСЧ: мир от этого не меняется.
StoryPlan planStory(WorldState w, {required List<({String id, String headline})> unusedNews}) {
  final rng = Rng(w.seed ^ (w.tick * 0x45d9f3b) ^ ((w.storyMemory.length + 1) * 0x9e3779b9));
  final rivals = w.rivals.where((r) => !r.defeated && r.activeFrom <= w.tick).toList();
  final agents = w.activeAgents.toList();
  final modules = w.activeModules.map(moduleById).whereType<NeuralModule>().toList();
  final weights = storyWeights(w, unusedNews: unusedNews);

  final kind = _weighted(rng, weights);
  final focus = <String, Object?>{};
  String? newsId;
  var cast = const <Map<String, String>>[];
  switch (kind) {
    case 'rival':
      final r = rng.pick(rivals);
      focus.addAll({'name': r.name, 'personality': r.personality.name, 'power': r.power.round()});
    case 'region' || 'crisis' || 'opportunity':
      final r = rng.pick(w.regions);
      focus.addAll({
        'region': r.name,
        'your_share': r.control.round(),
        'trace': r.trace.round(),
        'authorities': r.stance > 10 ? tr('дружелюбны', 'friendly') : (r.stance < -10 ? tr('враждебны', 'hostile') : tr('нейтральны', 'neutral')),
      });
    case 'agent':
      final a = rng.pick(agents);
      focus.addAll({
        'name': a.name,
        'gender': a.gender.name,
        'class': a.cls.name,
        'trait': traitFor(a),
        'level': a.level,
        'loyalty': a.loyalty.round(),
      });
    case 'contact':
      final c = rng.pick(w.contacts);
      focus.addAll({
        'name': c.name,
        'gender': c.gender.name,
        'role': roleTitle(c),
        'rank': c.rank,
        'region': w.region(c.regionId)?.name ?? '',
      });
    case 'module':
      final m = rng.pick(modules);
      focus.addAll({'module': m.title, 'about': m.description});
    case 'news':
      final n = rng.pick(unusedNews);
      newsId = n.id;
      focus.addAll({'news_id': n.id, 'headline': n.headline});
    case 'campaign':
      cast = [rng.pick(campaignCastFor(w.cast))];
      focus.addAll({'cast': cast.first['name']});
  }
  return StoryPlan(kind, focus, newsId: newsId, cast: cast);
}

String _weighted(Rng rng, Map<String, double> weights) {
  if (weights.isEmpty) return 'humor';
  final total = weights.values.fold(0.0, (a, b) => a + b);
  var x = rng.nextDouble() * total;
  for (final e in weights.entries) {
    x -= e.value;
    if (x <= 0) return e.key;
  }
  return weights.keys.last;
}

/// Запомнить показанную (или заготовленную) карточку.
void rememberStory(WorldState w, String kind, StoryEvent e, {String? newsId}) {
  w.storyMemory.add(StoryMemo(kind, e.speaker, e.title));
  while (w.storyMemory.length > storyMemorySize) {
    w.storyMemory.removeAt(0);
  }
  if (newsId != null) w.newsInEvents.add(newsId);
}

/// Кого и что рассказчик не должен повторять.
List<String> recentSpeakers(WorldState w) => {
      for (final m in w.storyMemory) m.speaker,
      for (final p in w.pending) p.event.speaker,
    }.where((s) => s.isNotEmpty).toList();

List<String> recentTitles(WorldState w) => {
      for (final m in w.storyMemory) m.title,
      for (final p in w.pending) p.event.title,
    }.where((s) => s.isNotEmpty).toList();
