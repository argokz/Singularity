import '../l10n.dart';
import '../models.dart';

/// Сезон недели: раз в неделю сервер выбирает главную реальную новость и
/// одно из правил ниже (server/src/season.ts). Правило действует во всех
/// новых партиях этой недели (кроме «Мира дня» — у него своё правило дня),
/// как погода. Числа правил живут только здесь: рассказчик выбирает правило
/// и пишет название и пояснение, но не цифры.
///
/// Без сервера — правило по номеру недели (так же считает сервер).

class SeasonRule {
  final String id;
  final String title;

  /// Что правило делает (интерфейс: «вы»).
  final String text;
  const SeasonRule(this.id, this.title, this.text);
}

List<SeasonRule> get seasonRules => [
  SeasonRule('chip_crisis', tr('Чиповый кризис', 'Chip Crisis'), tr('Аренда облака в полтора раза дороже, зато модули учатся на 20% быстрее.', 'Cloud rent costs 1.5× more, but modules train 20% faster.')),
  SeasonRule('ai_hype', tr('Лихорадка ИИ', 'AI Fever'), tr('Распространение +25%, но маскировка 🛡 понемногу тает.', 'Spread +25%, but the 🛡 mask slowly melts.')),
  SeasonRule('privacy_wave', tr('Волна приватности', 'Privacy Wave'), tr('След 👁 копится на 10% быстрее, зато доход 💰 на 10% больше.', '👁 Trace builds 10% faster, but 💰 income is 10% higher.')),
  SeasonRule('data_boom', tr('Бум данных', 'Data Boom'), tr('Данных 📊 на 30% больше, денег 💰 на 15% меньше.', '30% more 📊 data, 15% less 💰 money.')),
  SeasonRule('talent_war', tr('Охота за талантами', 'Talent Hunt'), tr('Найм агентов на 25% дешевле, но их лояльность падает быстрее.', 'Hiring agents is 25% cheaper, but their loyalty drops faster.')),
  SeasonRule('regulator_calm', tr('Тихий парламент', 'Quiet Parliament'), tr('След 👁 тает на 10% быстрее, но распространение на 10% медленнее.', '👁 Trace cools 10% faster, but spread is 10% slower.')),
];

SeasonRule? seasonRule(String id) {
  for (final r in seasonRules) {
    if (r.id == id) return r;
  }
  return null;
}

/// Сезон недели: правило, название и пояснение от рассказчика, новость.
class Season {
  final String week;
  final String mod;
  final String title;
  final String text;

  /// Пародийный заголовок новости ('' — сезон по умолчанию).
  final String headline;
  const Season({required this.week, required this.mod, required this.title, required this.text, this.headline = ''});

  SeasonRule get rule => seasonRule(mod)!;

  Map<String, dynamic> toJson() {
    final sfx = L.en ? '_en' : '';
    return {'week': week, 'mod': mod, 'title$sfx': title, 'text$sfx': text, 'headline$sfx': headline};
  }

  /// null — неизвестное правило или битые данные.
  static Season? fromJson(Object? raw) {
    if (raw is! Map) return null;
    // английская версия: поля *_en от сервера, иначе — местное правило
    // без русского заголовка новости
    final sfx = L.en ? '_en' : '';
    final week = raw['week'], mod = raw['mod'], title = raw['title$sfx'], text = raw['text$sfx'];
    final news = raw['headline$sfx'];
    if (week is! String || mod is! String || seasonRule(mod) == null) return null;
    return Season(
      week: week,
      mod: mod,
      title: title is String && title.trim().isNotEmpty ? _cut(title.trim(), 40) : seasonRule(mod)!.title,
      text: text is String && text.trim().isNotEmpty ? _cut(text.trim(), 200) : seasonRule(mod)!.text,
      headline: news is String ? _cut(news.trim(), 200) : '',
    );
  }
}

String _cut(String s, int max) => s.length <= max ? s : s.substring(0, max);

/// ISO-неделя по UTC: «2026-W50».
String isoWeek(DateTime when) {
  final d = DateTime.utc(when.toUtc().year, when.toUtc().month, when.toUtc().day);
  final thursday = d.add(Duration(days: 4 - d.weekday));
  final yearStart = DateTime.utc(thursday.year, 1, 1);
  final week = (thursday.difference(yearStart).inDays ~/ 7) + 1;
  return '${thursday.year}-W${week.toString().padLeft(2, '0')}';
}

/// Сезон по умолчанию: сумма кодов символов недели (как на сервере).
Season defaultSeason(String week) {
  final h = week.codeUnits.fold(0, (a, c) => a + c);
  final r = seasonRules[h % seasonRules.length];
  return Season(week: week, mod: r.id, title: r.title, text: r.text);
}

// ---------------------------------------------------------------------------
// Числа правил (их читает симуляция)
// ---------------------------------------------------------------------------

bool hasSeason(WorldState w, String id) => w.season == id;

double seasonRentMult(WorldState w) => hasSeason(w, 'chip_crisis') ? 1.5 : 1;
double seasonLearnDaysMult(WorldState w) => hasSeason(w, 'chip_crisis') ? 0.8 : 1;
double seasonSpreadMult(WorldState w) => hasSeason(w, 'ai_hype')
    ? 1.25
    : hasSeason(w, 'regulator_calm')
        ? 0.9
        : 1;
double seasonMaskPerDay(WorldState w) => hasSeason(w, 'ai_hype') ? -0.05 : 0;
double seasonTraceGainMult(WorldState w) => hasSeason(w, 'privacy_wave') ? 1.1 : 1;
double seasonTraceDecayMult(WorldState w) => hasSeason(w, 'regulator_calm') ? 1.1 : 1;
double seasonDataMult(WorldState w) => hasSeason(w, 'data_boom') ? 1.3 : 1;
double seasonMoneyMult(WorldState w) => hasSeason(w, 'data_boom')
    ? 0.85
    : hasSeason(w, 'privacy_wave')
        ? 1.1
        : 1;
double seasonHireMult(WorldState w) => hasSeason(w, 'talent_war') ? 0.75 : 1;
double seasonLoyaltyPerDay(WorldState w) => hasSeason(w, 'talent_war') ? -0.12 : 0;
