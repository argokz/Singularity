import '../models.dart';

/// «Мир дня»: один мир и одно правило на всех игроков в этот день,
/// одна попытка, таблица лидеров. Короткая партия: «Гараж» и «Стартап».
class DailyMod {
  final String id;
  final String title;
  final String text;
  const DailyMod(this.id, this.title, this.text);
}

const dailyMods = <DailyMod>[
  DailyMod('chip_crisis', 'Чиповый кризис', 'Видеокарты в дефиците: аренда облака стоит вдвое дороже.'),
  DailyMod('regulator_holiday', 'Регуляторы в отпуске', 'Законы мягкие, а след копится на 20% медленнее.'),
  DailyMod('hype_week', 'Неделя хайпа', 'Все говорят об ИИ: распространение +40%, но маскировка тает быстрее.'),
  DailyMod('data_flood', 'Потоп данных', 'Данных на 60% больше, а денег на 30% меньше.'),
  DailyMod('rival_rush', 'Соперники проснулись', 'ИИ-соперники приходят сразу и сильнее обычного.'),
];

/// Дата дня по местному времени: ГГГГ-ММ-ДД.
String dailyDate(DateTime now) =>
    '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

/// Один сид на всех в этот день.
int dailySeed(String date) =>
    date.codeUnits.fold(0x811c9dc5, (h, c) => ((h ^ c) * 0x01000193) & 0x7fffffff);

DailyMod dailyModFor(String date) => dailyMods[dailySeed(date) % dailyMods.length];

/// Модификатор дня действует в этом мире?
bool hasMod(WorldState w, String id) => w.daily.isNotEmpty && w.flags.containsKey('mod_$id');

/// Очки дня: главы, доля мира, а за победу — бонус и скорость.
int dailyScore(WorldState w) {
  final won = w.status == RunStatus.won;
  final speed = won ? (160 - w.tick).clamp(0, 160) * 3 : 0;
  return w.chaptersDone * 100 + (w.worldControl * 4).round() + (won ? 400 : 0) + speed;
}
