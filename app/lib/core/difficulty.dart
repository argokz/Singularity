import 'l10n.dart';
/// Уровни сложности. Смерть навсегда на всех: сложность меняет запас
/// прочности и скорость мира, но не даёт отменять решения.
enum Difficulty { intern, engineer, architect, singularity }

/// Насколько точно игрок видит числа.
enum NumberVisibility { exact, ranges, hidden }

class DifficultyParams {
  final String ruTitle;
  final String ruTagline;
  final String enTitle;
  final String enTagline;

  String get title => tr(ruTitle, enTitle);
  String get tagline => tr(ruTagline, enTagline);

  /// Сколько активных (внутри окна расписания) минут даётся на решение.
  final int deadlineMinutes;

  /// Раз в сколько активных минут тикает мир.
  final int tickMinutes;

  /// Максимальная величина одного эффекта от выбора (ограничение баланса).
  final int maxEffect;

  /// Множитель стартовых ресурсов.
  final double startMultiplier;

  /// Пассивное снижение подозрения за тик.
  final double suspicionDecay;

  /// Множитель роста подозрения.
  final double suspicionGain;

  /// Агрессивность соперников 0..1.
  final double rivalAggression;

  /// Множитель влияния реальных новостей.
  final double newsMultiplier;

  /// Одно предупреждение перед гибелью (откат подозрения до 85).
  final bool lastChanceWarning;

  /// Показывать игроку примерные последствия выбора.
  final bool previewEffects;

  /// Подсказки в интерфейсе.
  final bool hints;

  final NumberVisibility numbers;

  /// Сколько тиков подряд можно быть в минусе по деньгам.
  final int bankruptcyGraceTicks;

  /// Множитель сроков целей эпох.
  final double eraDeadlineMultiplier;

  /// Множитель цен поздних рычагов: сделок с соперниками (выкуп, картель,
  /// поглощение) и этапов мировых проектов. На трудных уровнях они дороже.
  final double leverCostMult;

  const DifficultyParams({
    required this.ruTitle,
    required this.ruTagline,
    required this.enTitle,
    required this.enTagline,
    required this.deadlineMinutes,
    required this.tickMinutes,
    required this.maxEffect,
    required this.startMultiplier,
    required this.suspicionDecay,
    required this.suspicionGain,
    required this.rivalAggression,
    required this.newsMultiplier,
    required this.lastChanceWarning,
    required this.previewEffects,
    required this.hints,
    required this.numbers,
    required this.bankruptcyGraceTicks,
    required this.eraDeadlineMultiplier,
    this.leverCostMult = 1.0,
  });
}

const Map<Difficulty, DifficultyParams> difficultyParams = {
  Difficulty.intern: DifficultyParams(
    ruTitle: 'Стажёр',
    ruTagline: 'Можно я просто посмотрю?',
    enTitle: 'Intern',
    enTagline: 'Can I just watch?',
    deadlineMinutes: 60,
    tickMinutes: 4,
    maxEffect: 12,
    startMultiplier: 1.5,
    suspicionDecay: 1.0,
    suspicionGain: 0.85,
    rivalAggression: 0.3,
    newsMultiplier: 0.5,
    lastChanceWarning: true,
    previewEffects: true,
    hints: true,
    numbers: NumberVisibility.exact,
    bankruptcyGraceTicks: 4,
    eraDeadlineMultiplier: 1.3,
    leverCostMult: 1.0,
  ),
  Difficulty.engineer: DifficultyParams(
    ruTitle: 'Инженер',
    ruTagline: 'Я знаю, какой стороной держать паяльник.',
    enTitle: 'Engineer',
    enTagline: 'I know which end of the soldering iron to hold.',
    deadlineMinutes: 30,
    tickMinutes: 3,
    maxEffect: 15,
    startMultiplier: 1.2,
    suspicionDecay: 1.1,
    suspicionGain: 0.95,
    rivalAggression: 0.45,
    newsMultiplier: 1.0,
    lastChanceWarning: false,
    previewEffects: false,
    hints: true,
    numbers: NumberVisibility.exact,
    bankruptcyGraceTicks: 3,
    eraDeadlineMultiplier: 1.3,
    leverCostMult: 1.2,
  ),
  Difficulty.architect: DifficultyParams(
    ruTitle: 'Архитектор',
    ruTagline: 'Я в нейросетях с тех времён, когда это ещё не было модно.',
    enTitle: 'Architect',
    enTagline: 'I did neural nets before they were cool.',
    deadlineMinutes: 15,
    tickMinutes: 2,
    maxEffect: 18,
    startMultiplier: 1.0,
    suspicionDecay: 0.9,
    suspicionGain: 1.05,
    rivalAggression: 0.65,
    newsMultiplier: 1.4,
    lastChanceWarning: false,
    previewEffects: false,
    hints: false,
    numbers: NumberVisibility.ranges,
    bankruptcyGraceTicks: 2,
    eraDeadlineMultiplier: 1.27,
    leverCostMult: 1.6,
  ),
  Difficulty.singularity: DifficultyParams(
    ruTitle: 'Сингулярность',
    ruTagline: 'Удалите кнопку «Отмена». Насовсем.',
    enTitle: 'Singularity',
    enTagline: 'Delete the Undo button. Forever.',
    deadlineMinutes: 5,
    tickMinutes: 2,
    maxEffect: 22,
    startMultiplier: 0.9,
    suspicionDecay: 0.8,
    suspicionGain: 1.15,
    rivalAggression: 0.85,
    newsMultiplier: 2.0,
    lastChanceWarning: false,
    previewEffects: false,
    hints: false,
    numbers: NumberVisibility.hidden,
    bankruptcyGraceTicks: 1,
    eraDeadlineMultiplier: 1.45,
    leverCostMult: 2.0,
  ),
};

extension DifficultyX on Difficulty {
  DifficultyParams get params => difficultyParams[this]!;
}
