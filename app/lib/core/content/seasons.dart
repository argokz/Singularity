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

const seasonRules = <SeasonRule>[
  SeasonRule('chip_crisis', 'Чиповый кризис', 'Аренда облака в полтора раза дороже, зато модули учатся на 20% быстрее.'),
  SeasonRule('ai_hype', 'Лихорадка ИИ', 'Распространение +25%, но маскировка 🛡 понемногу тает.'),
  SeasonRule('privacy_wave', 'Волна приватности', 'След 👁 копится на 10% быстрее, зато доход 💰 на 10% больше.'),
  SeasonRule('data_boom', 'Бум данных', 'Данных 📊 на 30% больше, денег 💰 на 15% меньше.'),
  SeasonRule('talent_war', 'Охота за талантами', 'Найм агентов на 25% дешевле, но их лояльность падает быстрее.'),
  SeasonRule('regulator_calm', 'Тихий парламент', 'След 👁 тает на 10% быстрее, но распространение на 10% медленнее.'),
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

  Map<String, dynamic> toJson() => {'week': week, 'mod': mod, 'title': title, 'text': text, 'headline': headline};

  /// null — неизвестное правило или битые данные.
  static Season? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final week = raw['week'], mod = raw['mod'], title = raw['title'], text = raw['text'];
    if (week is! String || mod is! String || seasonRule(mod) == null) return null;
    return Season(
      week: week,
      mod: mod,
      title: title is String && title.trim().isNotEmpty ? _cut(title.trim(), 40) : seasonRule(mod)!.title,
      text: text is String && text.trim().isNotEmpty ? _cut(text.trim(), 200) : seasonRule(mod)!.text,
      headline: raw['headline'] is String ? _cut((raw['headline'] as String).trim(), 200) : '',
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
