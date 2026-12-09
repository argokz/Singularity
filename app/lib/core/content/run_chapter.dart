// Финальная глава манги о партии: 8–12 «живых» кадров из ключевых моментов —
// гараж, первый договор, спор о ночном рейсе, разгаданная причина пропажи,
// совет региона, что люди доверили ИИ, соперник, кнопка «Стоп» и пассажир
// 22:10, которому первый выбор игрока изменил жизнь. Тексты переломов и
// комикса цикла пишет рассказчик (их передаёт экран финала), остальное —
// авторское и работает без сети. Мир не меняется.
import '../activities/city_pilots.dart';
import '../activities/route_audit.dart';
import '../l10n.dart';
import '../models.dart';
import '../sim/core_proposals.dart' show CoreProposalKind, coreProposalOf;
import '../sim/mandate.dart' show mandateEpilogue;
import 'campaign.dart' show campaignFlag;
import 'countries.dart' show CastOfWorld;

/// Как оживает кадр.
enum PanelFx { zoom, pan, rain, neon, glitch, shake }

class ChapterPanel {
  final String artKey;

  /// Подпись в углу кадра: «ДЕНЬ 1 · АЛМАТЫ».
  final String caption;
  final String speaker;
  final String line;
  final PanelFx fx;

  /// Звукопись манги поверх кадра («ВЖЖЖ…», «БАМ!»), может быть пустой.
  final String sfx;

  const ChapterPanel({
    required this.artKey,
    required this.caption,
    required this.speaker,
    required this.line,
    this.fx = PanelFx.zoom,
    this.sfx = '',
  });
}

const chapterMaxPanels = 12;

/// Пассажир ночного рейса — тот, чьи показания игрок слышал в расследовании.
String passengerName(WorldState w) => switch (PilotPackage.fromFlags(w.flags)) {
      PilotPackage.municipal => tr('Пассажир из Озёрска', 'A rider from Ozersk'),
      PilotPackage.logistics => tr('Работница порта в Маячном', 'A port worker from Mayachny'),
      null => tr('Пассажир ночного рейса', 'The night bus rider'),
    };

/// Что стало с пассажиром 22:10 (настоящее время: род пассажира неизвестен).
/// null — это не кампания.
String? passengerEpilogue(WorldState w) {
  if (!w.flags.containsKey(campaignFlag)) return null;
  final dispute = coreProposalOf(w, CoreProposalKind.nightRoute);
  final solved = AuditLead.fromFlags(w.flags) != null;
  final route = switch (dispute?.status) {
    ProposalStatus.accepted =>
      tr('Я до сих пор езжу в 22:10. Рейс оставили, когда его хотели закрыть.',
          'I still ride at 22:10. They kept the bus when someone wanted it gone.'),
    ProposalStatus.overruled || ProposalStatus.dropped when solved =>
      tr('Рейс в 22:10 однажды пропал. Потом его вернули: кто-то разобрался, почему.',
          'The 22:10 bus vanished once. Then it came back: someone found out why.'),
    ProposalStatus.overruled || ProposalStatus.dropped =>
      tr('Рейса в 22:10 больше нет. Теперь я ухожу с работы раньше.',
          'There is no 22:10 bus anymore. Now I leave work early.'),
    _ when solved =>
      tr('Рейс в 22:10 пропадал из прогноза. Его вернули, и я снова успеваю домой.',
          'The 22:10 bus fell out of the forecast. They brought it back, and I get home again.'),
    _ => tr('Я по-прежнему жду автобус в 22:10.', 'I still wait for the 22:10 bus.'),
  };
  final pilot = w.flags.containsKey('campaign_pilot_open')
      ? tr('Мы с соседями сами проверяли прогноз — и нас слышат до сих пор.',
          'My neighbours and I checked the forecast ourselves — and they still listen to us.')
      : w.flags.containsKey('campaign_pilot_exclusive')
          ? tr('Прогноз был только у нашего района. Соседям повезло меньше.',
              'Only our district had the forecast. The neighbours were less lucky.')
          : w.flags.containsKey('campaign_pilot_limited')
              ? tr('Тест шёл на одном маршруте. Хорошо, что на нашем.',
                  'The test ran on one route. Good thing it was ours.')
              : '';
  final stop = w.flags.containsKey('campaign_charter_cities')
      ? tr('А кнопка «Стоп» теперь есть и у нашего города.', 'And now our city has a Stop button too.')
      : w.flags.containsKey('campaign_charter_council')
          ? tr('Кнопку «Стоп» держит независимый совет. Туда пишут и с нашей остановки.',
              'An independent council holds the Stop button. People from our stop write to it too.')
          : w.flags.containsKey('campaign_charter_core')
              ? tr('Кнопка «Стоп» только у ядра. Надеюсь, оно помнит про 22:10.',
                  'Only the core holds the Stop button. I hope it remembers the 22:10.')
              : '';
  return [route, pilot, stop].where((s) => s.isNotEmpty).join(' ');
}

String _sceneOf(Era era) => switch (era) {
      Era.garage => 'scene_garage',
      Era.startup => 'scene_office',
      Era.corporation => 'scene_datacenter',
      Era.singularity => 'scene_singularity',
    };

String _clip(String s, [int max = 180]) => s.length <= max ? s : '${s.substring(0, max - 1)}…';

/// Глава о партии. [turning] — переломы из летописи рассказчика,
/// [endingTitle]/[endingLine] — концовка (текст рассказчика или авторский).
List<ChapterPanel> buildRunChapter(
  WorldState w, {
  List<({int tick, String decision})> turning = const [],
  String endingTitle = '',
  String endingLine = '',
  String endingArt = '',
}) {
  final core = w.core.name;
  final panels = <ChapterPanel>[
    ChapterPanel(
      artKey: 'scene_garage',
      caption: '${tr('ДЕНЬ 1', 'DAY 1')} · ${w.startCity.toUpperCase()}',
      speaker: core,
      line: tr('Гараж, один сервер и целый мир впереди.', 'A garage, one server and a whole world ahead.'),
      fx: PanelFx.zoom,
      sfx: tr('ВЖЖЖ…', 'VRRRM…'),
    ),
  ];

  // первый договор — со слов героини
  if (w.promises['campaign_episode_garage'] case final promise?) {
    panels.add(ChapterPanel(
      artKey: 'scene_garage',
      caption: tr('ДОГОВОР НА САЛФЕТКЕ', 'A DEAL ON A NAPKIN'),
      speaker: w.cast.guide.full.nom,
      line: _clip(promise),
      fx: PanelFx.pan,
    ));
  }

  // спор о ночном рейсе
  final dispute = coreProposalOf(w, CoreProposalKind.nightRoute);
  if (dispute != null && dispute.settled) {
    final kept = dispute.status == ProposalStatus.accepted;
    panels.add(ChapterPanel(
      artKey: 'scene_city_night',
      caption: tr('РЕЙС 22:10', 'THE 22:10 BUS'),
      speaker: core,
      line: kept
          ? tr('Рейс остаётся. Люди доедут домой.', 'The bus stays. People will get home.')
          : tr('Рейс закрыли. Я это запомню.', 'The bus is closed. I will remember this.'),
      fx: PanelFx.rain,
      sfx: tr('ШШШ…', 'SHHH…'),
    ));
  }

  // разгаданная причина пропажи рейса
  if (AuditLead.fromFlags(w.flags) != null) {
    panels.add(ChapterPanel(
      artKey: 'scene_press',
      caption: tr('РАЗБОР', 'THE INVESTIGATION'),
      speaker: w.cast.journalist.full.nom,
      line: AuditCause.of(w).solved,
      fx: PanelFx.glitch,
      sfx: tr('ЩЁЛК!', 'CLICK!'),
    ));
  }

  // переломы из летописи (пишет рассказчик)
  for (final t in turning.take(2)) {
    panels.add(ChapterPanel(
      artKey: _sceneOf(w.era),
      caption: t.tick > 0 ? '${tr('ДЕНЬ', 'DAY')} ${t.tick}' : tr('ПЕРЕЛОМ', 'TURNING POINT'),
      speaker: tr('Летопись', 'Chronicle'),
      line: _clip(t.decision),
      fx: PanelFx.shake,
    ));
  }

  // кадр из комикса цикла, который написал рассказчик
  final told = w.recaps.where((r) => r.fromNarrator && r.panels.length > 1).lastOrNull;
  if (told != null) {
    final p = told.panels[1];
    panels.add(ChapterPanel(artKey: p.artKey, caption: _clip(p.caption, 60), speaker: p.speaker, line: _clip(p.line), fx: PanelFx.pan));
  }

  // совет региона: последнее решение
  final council = w.log.where((l) => l.text.startsWith('🏛 ') && l.text.contains('9')).lastOrNull;
  if (council != null) {
    panels.add(ChapterPanel(
      artKey: 'scene_government',
      caption: tr('СОВЕТ РЕГИОНА', 'REGIONAL COUNCIL'),
      speaker: tr('Совет', 'The council'),
      line: _clip(council.text.substring(3)),
      fx: PanelFx.shake,
      sfx: tr('БАМ!', 'BANG!'),
    ));
  }

  // что люди доверили ИИ
  if (mandateEpilogue(w) case final m?) {
    panels.add(ChapterPanel(
      artKey: 'scene_world_map',
      caption: tr('ЧТО ЛЮДИ ДОВЕРИЛИ ИИ', 'WHAT PEOPLE TRUSTED TO AI'),
      speaker: core,
      line: m,
      fx: PanelFx.neon,
    ));
  }

  // побеждённый соперник или призрак друга
  final beaten = w.rivals.where((r) => r.defeated).toList();
  if (beaten.isNotEmpty) {
    final r = beaten.firstWhere((r) => r.id == w.ghostRivalId, orElse: () => beaten.first);
    panels.add(ChapterPanel(
      artKey: 'scene_rival',
      caption: tr('СОПЕРНИК', 'THE RIVAL'),
      speaker: r.name,
      line: r.absorbed
          ? tr('Ладно. Теперь мы работаем вместе.', 'Fine. We work together now.')
          : tr('Этот мир — твой. Но я ещё вернусь в другом.', 'This world is yours. I will be back in another.'),
      fx: PanelFx.glitch,
      sfx: tr('БДЫЩ!', 'KA-POW!'),
    ));
  }

  // пассажир 22:10 — личная развязка
  if (passengerEpilogue(w) case final p? when p.isNotEmpty) {
    panels.add(ChapterPanel(
      artKey: 'scene_city_night',
      caption: tr('ОСТАНОВКА · 22:10', 'BUS STOP · 22:10'),
      speaker: passengerName(w),
      line: p,
      fx: PanelFx.rain,
    ));
  }

  // концовка
  final won = w.status == RunStatus.won;
  panels.add(ChapterPanel(
    artKey: endingArt.isNotEmpty ? endingArt : (won ? 'scene_singularity' : 'scene_server_room_alarm'),
    caption: (endingTitle.isNotEmpty ? endingTitle : (won ? tr('МИР ВАШ', 'THE WORLD IS YOURS') : tr('КОНЕЦ', 'THE END'))).toUpperCase(),
    speaker: core,
    line: endingLine.isNotEmpty
        ? _clip(endingLine, 220)
        : (won ? tr('Мир изменился. И я вместе с ним.', 'The world has changed. And so have I.') : tr('Сервер остывает. До следующего мира.', 'The server cools down. Until the next world.')),
    fx: won ? PanelFx.neon : PanelFx.zoom,
    sfx: won ? tr('ТАДАМ!', 'TA-DAA!') : '',
  ));

  // слишком длинная глава: убираем средние кадры, начало и конец остаются
  while (panels.length > chapterMaxPanels) {
    panels.removeAt(panels.length ~/ 2);
  }
  return panels;
}
