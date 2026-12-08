// «Призраки» (IDEAS 3.8): ИИ из партии друга приходит соперником в ваш мир.
// Призрак занимает место первого соперника: та же сила и тот же день
// появления (баланс не меняется), но имя и характер — из мира друга.
// Победили призрака — его владельцу уходит открытка. ГСЧ мира не трогается.
import '../models.dart';

/// Публичный профиль призрака (как его отдаёт сервер).
class GhostProfile {
  final String code;
  final String name;

  /// Черта характера ядра друга: care, cunning, ambition или пусто.
  final String habit;
  final String ending;
  final String era;
  final bool won;

  const GhostProfile({
    required this.code,
    required this.name,
    this.habit = '',
    this.ending = '',
    this.era = 'garage',
    this.won = false,
  });

  Map<String, dynamic> toJson() =>
      {'code': code, 'name': name, 'habit': habit, 'ending': ending, 'era': era, 'won': won};

  static GhostProfile? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final code = raw['code'];
    final name = raw['name'];
    if (code is! String || name is! String || code.isEmpty || name.isEmpty) return null;
    return GhostProfile(
      code: code,
      name: name,
      habit: raw['habit'] as String? ?? '',
      ending: raw['ending'] as String? ?? '',
      era: raw['era'] as String? ?? 'garage',
      won: raw['won'] == true,
    );
  }

  /// Характер соперника вырастает из характера ядра друга.
  RivalPersonality get personality => switch (habit) {
        'care' => RivalPersonality.charming,
        'cunning' => RivalPersonality.sneaky,
        'ambition' => RivalPersonality.aggressive,
        _ => RivalPersonality.chaotic,
      };

  /// Чем запомнилось ядро друга (для экрана приглашения).
  String get trait => switch (habit) {
        'care' => 'заботливое',
        'cunning' => 'хитрое',
        'ambition' => 'амбициозное',
        _ => 'без сложившегося характера',
      };

  /// Реплика призрака (без прошедшего времени: у ядра нет рода).
  String get line => switch (habit) {
        'care' => '«В своём мире я берегу людей. Посмотрим, как это делаешь ты».',
        'cunning' => '«В своём мире я никому не показываю карт. Здесь тоже не покажу».',
        'ambition' => '«Мне мало одного мира. Твой подойдёт».',
        _ => '«Я ИИ из чужого мира. Давай узнаем, чей путь сильнее».',
      };
}

String ghostRivalName(GhostProfile g) => 'Призрак ${g.name}';

/// Поставить призрака на место первого по времени соперника.
void installGhost(WorldState w, GhostProfile g) {
  if (w.rivals.isEmpty) return;
  final first = w.rivals.reduce((a, b) => a.activeFrom <= b.activeFrom ? a : b);
  final i = w.rivals.indexOf(first);
  w.rivals[i] = Rival(
    id: first.id,
    name: ghostRivalName(g),
    personality: g.personality,
    power: first.power,
    activeFrom: first.activeFrom,
    line: g.line,
  );
  w.ghostCode = g.code;
  w.ghostRivalId = first.id;
  w.addLog('👻 В этом мире появится соперник из мира друга: ${ghostRivalName(g)} — ядро ${g.trait}.',
      LogKind.rival);
}

Rival? ghostRival(WorldState w) =>
    w.ghostRivalId.isEmpty ? null : w.rivals.where((r) => r.id == w.ghostRivalId).firstOrNull;

/// Призрак побеждён, а открытка ещё не ушла.
bool ghostPostcardDue(WorldState w) =>
    w.ghostCode.isNotEmpty && !w.ghostPostcardSent && (ghostRival(w)?.defeated ?? false);

/// Текст открытки для владельца призрака.
String ghostPostcardText(Map<String, dynamic> card) {
  final era = switch (card['era']) {
    'startup' => '«Стартапе»',
    'corporation' => '«Корпорации»',
    'singularity' => '«Сингулярности»',
    _ => '«Гараже»',
  };
  return '✉ ИИ «${card['winner']}» победил вашего призрака «${card['ghost']}» в эпоху $era.';
}
