import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/difficulty.dart';
import '../../core/models.dart';
import '../../main.dart';
import '../manga.dart';
import 'difficulty_screen.dart';
import 'schedule_screen.dart';
import 'settings_screen.dart';

class MenuScreen extends StatelessWidget {
  const MenuScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final history = game.profile.history;
    return Scaffold(
      backgroundColor: Manga.ink,
      body: Stack(
        children: [
          const Positioned.fill(child: SpeedLines(color: Color(0x1FF6F1E7), count: 90)),
          const Positioned.fill(
              child: Halftone(color: Color(0x2600E0D0), step: 16, maxDot: 5, from: Alignment.topRight)),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
                  children: [
                    SvgPicture.asset('assets/brand/logo_stacked_dark.svg', height: 230),
                    const SizedBox(height: 14),
                    Text(
                      'Вырасти свой ИИ из гаража и захвати мир.\nОшибки не прощаются.',
                      textAlign: TextAlign.center,
                      style: Manga.title(16, color: Manga.paper),
                    ),
                    const SizedBox(height: 32),
                    MangaButton('НОВЫЙ МИР',
                        icon: Icons.public,
                        expand: true,
                        fontSize: 22,
                        onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const DifficultyScreen()))),
                    const SizedBox(height: 16),
                    MangaButton('РАСПИСАНИЕ ИГРЫ',
                        icon: Icons.schedule,
                        expand: true,
                        color: Manga.teal,
                        onPressed: () => Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => const ScheduleScreen()))),
                    const SizedBox(height: 16),
                    MangaButton('НАСТРОЙКИ',
                        icon: Icons.tune,
                        expand: true,
                        color: Manga.paper,
                        onPressed: () => Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => const SettingsScreen()))),
                    if (history.isNotEmpty) ...[
                      const SizedBox(height: 32),
                      Text('ЛЕТОПИСЬ ПРОШЛЫХ МИРОВ', style: Manga.label.copyWith(color: Manga.acid)),
                      const SizedBox(height: 8),
                      for (final h in history.reversed.take(5))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            '${h.status == RunStatus.won ? '🏆' : '💀'}  ${h.difficulty.params.title} · '
                            '${eraTitles[h.era]} · ${h.ticks} тиков'
                            '${h.status == RunStatus.lost ? ' · ${lossReasonTitles[h.reason]}' : ''}',
                            style: const TextStyle(color: Manga.paper, fontSize: 13),
                          ),
                        ),
                    ],
                    if (game.profile.endings.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text('Концовок открыто: ${game.profile.endings.length} из 4',
                            style: Manga.title(14, color: Manga.teal)),
                      ),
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
