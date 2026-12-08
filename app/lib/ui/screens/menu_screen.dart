import '../../core/l10n.dart';
import '../../core/sim/ghosts.dart' show ghostPostcardText;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/difficulty.dart';
import '../../core/models.dart';
import '../../main.dart';
import '../../core/content/endings.dart';
import '../../core/content/legacy.dart';
import '../../core/content/protocols.dart';
import '../../services/save_service.dart';
import '../abandon_dialog.dart';
import '../manga.dart';
import '../season_panel.dart';
import 'difficulty_screen.dart';
import 'endings_screen.dart';
import 'schedule_screen.dart';
import 'settings_screen.dart';

class MenuScreen extends StatelessWidget {
  const MenuScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final history = game.profile.history;
    final parked = game.parkedRun;
    final parkedDaily = game.parkedDaily;
    return Scaffold(
      backgroundColor: Manga.ink,
      body: Stack(
        children: [
          const Positioned.fill(
            child: RepaintBoundary(child: CustomPaint(painter: _MenuBackdrop())),
          ),
          const Positioned.fill(child: SpeedLines(color: Color(0x28F6F1E7), count: 48)),
          const Positioned.fill(
              child: Halftone(color: Color(0x2600E0D0), step: 16, maxDot: 5, from: Alignment.topRight)),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: SvgPicture.asset(
                        'assets/brand/logo_stacked_dark.svg',
                        height: 230,
                        semanticsLabel: 'Singularity Inc.',
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      tr('Вырасти свой ИИ. Захвати мир.', 'Grow your AI. Take over the world.'),
                      textAlign: TextAlign.center,
                      style: Manga.title(16, color: Manga.paper),
                    ),
                    const SizedBox(height: 32),
                    // открытки от друзей, победивших вашего призрака
                    if (game.profile.postcards.isNotEmpty) ...[
                      MangaPanel(
                        key: const Key('postcards'),
                        shadow: Manga.acid,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(tr('ОТКРЫТКИ ОТ ДРУЗЕЙ', 'POSTCARDS FROM FRIENDS'), style: Manga.label),
                            const SizedBox(height: 4),
                            for (final c in game.profile.postcards.reversed.take(5))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(ghostPostcardText(c), style: const TextStyle(fontSize: 14)),
                              ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                key: const Key('postcards-dismiss'),
                                onPressed: game.dismissPostcards,
                                child: Text(tr('ПРОЧИТАНО', 'MARK AS READ')),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    // забег отложен кнопкой «В главное меню»: он сохранён и ждёт
                    if (parked != null) ...[
                      MangaButton(tr('ПРОДОЛЖИТЬ', 'CONTINUE'),
                          key: const Key('menu-continue'),
                          icon: Icons.play_arrow,
                          expand: true,
                          fontSize: 22,
                          onPressed: game.resumeRun),
                      const SizedBox(height: 6),
                      Text(
                        parkedLine(parked),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Manga.paper, fontSize: 13),
                      ),
                      const SizedBox(height: 16),
                    ] else if (history.isEmpty) ...[
                      MangaButton(tr('БЫСТРЫЙ СТАРТ', 'QUICK START'),
                          icon: Icons.bolt, expand: true, fontSize: 22,
                          onPressed: () => game.startRun(Difficulty.intern, tr('ВОСХОД', 'VOSKHOD'))),
                      const SizedBox(height: 12),
                    ],
                    MangaButton(tr('НОВЫЙ МИР', 'NEW WORLD'),
                        key: const Key('menu-new-world'),
                        icon: Icons.public,
                        color: history.isEmpty || parked != null ? Manga.paper : Manga.acid,
                        expand: true,
                        fontSize: 22,
                        onPressed: () async {
                          // новый мир — только вместо отложенного: тот засчитается проигрышем
                          if (game.parkedRun != null) {
                            final ok = await confirmAbandon(context, reason: AbandonFor.newWorld);
                            if (!ok || !context.mounted) return;
                            await game.abandonRun();
                            if (!context.mounted || game.parkedRun != null) return;
                          }
                          await Navigator.of(context).push(
                              MaterialPageRoute<void>(builder: (_) => const DifficultyScreen()));
                        }),
                    const SizedBox(height: 16),
                    MangaButton(parkedDaily != null ? tr('ПРОДОЛЖИТЬ МИР ДНЯ', 'CONTINUE WORLD OF THE DAY') : tr('МИР ДНЯ', 'WORLD OF THE DAY'),
                        key: const Key('menu-daily'),
                        icon: Icons.today,
                        expand: true,
                        color: Manga.paper,
                        onPressed: parkedDaily != null ? () => game.resumeRun(daily: true) : game.openDaily),
                    const SizedBox(height: 16),
                    if (history.isNotEmpty) ...[
                      MangaButton(tr('СЕРВЕРНАЯ', 'SERVER ROOM'),
                          icon: Icons.dns,
                          expand: true,
                          color: Manga.acid,
                          onPressed: game.openHub),
                      const SizedBox(height: 16),
                    ],
                    MangaButton(tr('РАСПИСАНИЕ («ЖИВОЙ МИР»)', 'SCHEDULE ("LIVING WORLD")'),
                        icon: Icons.schedule,
                        expand: true,
                        color: Manga.teal,
                        onPressed: () => Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => const ScheduleScreen()))),
                    const SizedBox(height: 16),
                    MangaButton(tr('НАСТРОЙКИ', 'SETTINGS'),
                        icon: Icons.tune,
                        expand: true,
                        color: Manga.paper,
                        onPressed: () => Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => const SettingsScreen()))),
                    const SizedBox(height: 24),
                    SeasonPanel(
                      season: game.season,
                      note: tr('Действует во всех новых мирах этой недели, кроме «Мира дня».', 'Applies to every new world this week except the World of the Day.'),
                    ),
                    if (history.isNotEmpty) ...[
                      const SizedBox(height: 32),
                      Text(tr('ЛЕТОПИСЬ ПРОШЛЫХ МИРОВ', 'CHRONICLE OF PAST WORLDS'), style: Manga.label.copyWith(color: Manga.acid)),
                      const SizedBox(height: 8),
                      for (final h in history.reversed.take(5))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            '${h.status == RunStatus.won ? '🏆' : '💀'}  ${runLevelTitle(h.difficulty, h.protocol)} · '
                            '${eraTitles[h.era]} · ${h.ticks} ${tr('дн.', 'd')}'
                            '${h.status == RunStatus.lost ? ' · ${lossReasonTitles[h.reason]}' : ''}'
                            '${_endingSuffix(h.ending)}',
                            style: const TextStyle(color: Manga.paper, fontSize: 13),
                          ),
                        ),
                    ],
                    if (game.profile.history.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      LegacyPanel(profile: game.profile),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Что за забег ждёт в меню: «ВОСХОД · Инженер · эпоха «Гараж» · день 4».
String parkedLine(WorldState w) =>
    tr('${w.core.name} · ${runLevelTitle(w.difficulty, w.protocol)} · эпоха «${eraTitles[w.era]}» · день ${w.tick}', '${w.core.name} · ${runLevelTitle(w.difficulty, w.protocol)} · era "${eraTitles[w.era]}" · day ${w.tick}');

/// « · «Хранитель»» для строки летописи (пусто — концовки нет).
String _endingSuffix(String id) {
  final e = endingById(id);
  return e == null ? '' : ' · «${e.title}»';
}

class _MenuBackdrop extends CustomPainter {
  const _MenuBackdrop();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint();
    canvas.drawPath(
      Path()
        ..moveTo(0, h * .06)
        ..lineTo(w, 0)
        ..lineTo(w, h * .46)
        ..lineTo(0, h * .61)
        ..close(),
      paint..color = Manga.pulse,
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, h * .58)
        ..lineTo(w, h * .43)
        ..lineTo(w, h * .446)
        ..lineTo(0, h * .598)
        ..close(),
      paint..color = Manga.teal,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * .58, h)
        ..lineTo(w, h * .76)
        ..lineTo(w, h)
        ..close(),
      paint..color = Manga.graphite,
    );
  }

  @override
  bool shouldRepaint(covariant _MenuBackdrop oldDelegate) => false;
}

/// Наследие ядра: что уже открыто и что откроется дальше.
class LegacyPanel extends StatelessWidget {
  final Profile profile;
  const LegacyPanel({super.key, required this.profile});

  @override
  Widget build(BuildContext context) {
    final next = nextLegacyUnlock(profile.legacy);
    final wins = {for (final h in profile.history) if (h.status == RunStatus.won) h.difficulty};
    final unlocked = [for (final d in Difficulty.values) if (difficultyUnlocked(d, profile.pastRuns)) d];
    return MangaPanel(
      color: Manga.graphite,
      shadow: Manga.acid,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('НАСЛЕДИЕ ЯДРА · ${profile.legacy}', 'CORE LEGACY · ${profile.legacy}'), style: Manga.title(16, color: Manga.acid)),
        const SizedBox(height: 6),
        Text(
          tr('Сложности: ${unlocked.length} из ${Difficulty.values.length} · ',
                  'Difficulties: ${unlocked.length} of ${Difficulty.values.length} · ') +
              tr('победы: ', 'wins: ') +
              (wins.isEmpty ? tr('нет', 'none') : wins.map((d) => d.params.title).join(', ')),
          style: const TextStyle(color: Manga.paper, fontSize: 13),
        ),
        Text(tr('Рецепты синтеза: ${profile.knownRecipes.length}', 'Fusion recipes: ${profile.knownRecipes.length}'),
            style: const TextStyle(color: Manga.paper, fontSize: 13)),
        if (profile.protocolUnlockedLevel > 0)
          Text(tr('Протоколы НУЛЯ: пройдено ${profile.protocolWonLevel} из $maxProtocol', 'ZERO Protocols: cleared ${profile.protocolWonLevel} of $maxProtocol'),
              style: const TextStyle(color: Manga.paper, fontSize: 13)),
        const SizedBox(height: 8),
        MangaButton(tr('КОНЦОВКИ · ${endingsFound(profile.endings)} / $endingsTotal', 'ENDINGS · ${endingsFound(profile.endings)} / $endingsTotal'),
            key: const ValueKey('endings_button'),
            icon: Icons.auto_stories,
            color: Manga.paper,
            fontSize: 15,
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EndingsScreen()))),
        if (next != null) ...[
          const SizedBox(height: 6),
          InkBar(profile.legacy / next.need, color: Manga.acid, height: 8),
          const SizedBox(height: 4),
          Text(tr('Дальше: ${next.title} — ${profile.legacy} / ${next.need}', 'Next: ${next.title} — ${profile.legacy} / ${next.need}'),
              style: const TextStyle(color: Manga.muted, fontSize: 12)),
        ],
      ]),
    );
  }
}

