import '../l10n.dart';
import '../models.dart';

/// «Мир дня»: один мир и одно правило на всех игроков в этот день,
/// одна попытка, таблица лидеров. Короткая партия: «Гараж» и «Стартап».
class DailyMod {
  final String id;
  final String title;
  final String text;
  const DailyMod(this.id, this.title, this.text);
}

List<DailyMod> get dailyMods => [
  DailyMod('chip_crisis', tr('Чиповый кризис', 'Chip Crisis'), tr('Видеокарты в дефиците: аренда облака стоит вдвое дороже.', 'GPUs are scarce: cloud rent costs twice as much.')),
  DailyMod('regulator_holiday', tr('Регуляторы в отпуске', 'Regulators on Vacation'), tr('Законы мягкие, а след копится на 20% медленнее.', 'Laws are soft, and trace builds 20% slower.')),
  DailyMod('hype_week', tr('Неделя хайпа', 'Hype Week'), tr('Все говорят об ИИ: распространение +40%, но маскировка тает быстрее.', 'Everyone’s talking about AI: spread +40%, but the mask melts faster.')),
  DailyMod('data_flood', tr('Потоп данных', 'Data Flood'), tr('Данных на 60% больше, а денег на 30% меньше.', '60% more data, but 30% less money.')),
  DailyMod('rival_rush', tr('Соперники проснулись', 'Rivals Awake'), tr('ИИ-соперники приходят сразу и сильнее обычного.', 'AI rivals arrive right away and stronger than usual.')),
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
