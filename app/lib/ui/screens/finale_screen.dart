import 'package:material_ui/material_ui.dart';

import '../../core/content/daily.dart';
import '../../core/content/easter_eggs.dart';
import '../../core/models.dart';
import '../../main.dart';
import '../ai_orb.dart';
import '../manga.dart';
import '../manga_page.dart';
import 'cutscene_screen.dart';

/// Финал забега: летопись (проигрыш) или концовка (победа).
class FinaleScreen extends StatelessWidget {
  const FinaleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world!;
    final won = w.status == RunStatus.won;
    if (w.daily.isNotEmpty) return _DailyFinale(won: won);
    final c = game.chronicle;
    final e = game.ending;
    return Scaffold(
      backgroundColor: Manga.ink,
      body: Stack(children: [
        Positioned.fill(
            child: SpeedLines(color: won ? const Color(0x33E8FF1A) : const Color(0x22F6F1E7), count: 90)),
        SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Center(
                    child: AiOrb(
                      size: 150,
                      animate: won && !game.profile.lightAnimations,
                      look: w.core.look,
                      growth: growthOf(w),
                      egg: easterEggFor(w.core.name),
                      mood: won ? moodFor(suspicion: 0, morality: w.morality) : OrbMood.dead,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Center(
                    child: Transform.rotate(
                      angle: -0.06,
                      child: Text(won ? 'МИР ВАШ' : 'КОНЕЦ',
                          style: Manga.title(48, color: won ? Manga.acid : Manga.danger)),
                    ),
                  ),
                  Center(
                    child: Text(
                      won ? 'Сингулярность достигнута' : lossReasonTitles[w.lossReason]!,
                      style: Manga.title(18, color: Manga.paper),
                    ),
                  ),
                  // кат-сцена финала: победа или выключение Рубильником
                  Center(
                    child: CutsceneLink(
                      sceneId: won
                          ? 'finale_won'
                          : w.lossReason == LossReason.shutdown
                          ? 'finale_shutdown'
                          : null,
                      title: won ? 'Мир ваш' : 'Рубильник',
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (game.loadingFinale)
                    const Center(child: CircularProgressIndicator(color: Manga.acid))
                  else if (won && e != null)
                    MangaPanel(
                      shadow: Manga.acid,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(e.title, style: Manga.title(22)),
                        const SizedBox(height: 10),
                        Text(e.text, style: const TextStyle(fontSize: 15, height: 1.4)),
                        for (final line in e.epilogue)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text('— $line', style: const TextStyle(fontStyle: FontStyle.italic)),
                          ),
                      ]),
                    )
                  else if (c != null)
                    MangaPanel(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c.title, style: Manga.title(22)),
                        const SizedBox(height: 4),
                        Text('«${c.epitaph}»', style: const TextStyle(fontStyle: FontStyle.italic)),
                        const SizedBox(height: 10),
                        Text(c.summary, style: const TextStyle(fontSize: 15, height: 1.4)),
                        if (c.turningPoints.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text('РОКОВЫЕ РЕШЕНИЯ', style: Manga.label),
                          for (final t in c.turningPoints)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                '${t.tick >= 0 ? 'День ${t.tick}: ' : ''}${t.decision}'
                                '${t.whyFatal.isNotEmpty ? '\n→ ${t.whyFatal}' : ''}',
                                style: const TextStyle(fontSize: 14),
                              ),
                            ),
                        ],
                        const SizedBox(height: 12),
                        Text('💡 ${c.lesson}', style: Manga.title(15)),
                      ]),
                    ),
                  const SizedBox(height: 16),
                  Text(
                    '${w.core.name} · ${w.startCity} · ${eraTitles[w.era]} · ${w.tick} дн.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Manga.muted),
                  ),
                  if (!game.loadingFinale) ...[
                    const SizedBox(height: 16),
                    MangaPageButton(
                        data: () => mangaPageFromFinale(w, chronicle: game.chronicle, ending: game.ending)),
                  ],
                  const SizedBox(height: 24),
                  MangaButton('НОВЫЙ МИР',
                      expand: true,
                      fontSize: 22,
                      icon: Icons.refresh,
                      onPressed: game.loadingFinale ? null : game.closeRun),
                ],
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Конец «Мира дня»: очки вместо летописи.
class _DailyFinale extends StatelessWidget {
  final bool won;
  const _DailyFinale({required this.won});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world!;
    return Scaffold(
      backgroundColor: Manga.ink,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(won ? 'МИР ДНЯ ПРОЙДЕН' : 'МИР ДНЯ ЗАКРЫТ',
                  textAlign: TextAlign.center, style: Manga.title(34, color: won ? Manga.acid : Manga.danger)),
              const SizedBox(height: 8),
              if (!won)
                Text(lossReasonTitles[w.lossReason]!, style: Manga.title(16, color: Manga.paper)),
              const SizedBox(height: 16),
              Text('${dailyScore(w)}', style: Manga.title(56, color: Manga.paper)),
              Text('очков · глав ${w.chaptersDone} · ${w.tick} дн.', style: const TextStyle(color: Manga.muted)),
              const SizedBox(height: 24),
              MangaButton('К ТАБЛИЦЕ ДНЯ', expand: true, fontSize: 20, onPressed: game.closeRun),
            ]),
          ),
        ),
      ),
    );
  }
}

