import '../../core/content/run_chapter.dart';
import '../../core/l10n.dart';
import 'run_chapter_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/content/daily.dart';
import '../../core/content/easter_eggs.dart';
import '../../core/content/endings.dart';
import '../../core/content/protocols.dart' show runLevelTitle;
import '../../core/models.dart';
import '../../core/sim/core_memory.dart';
import '../../main.dart';
import '../ai_orb.dart';
import '../manga.dart';
import '../manga_page.dart';
import 'cutscene_screen.dart';
import 'endings_screen.dart' show EndingsScreen;
import 'event_card.dart' show SceneArt;

/// Финал забега: летопись (проигрыш) или концовка (победа).
class FinaleScreen extends StatelessWidget {
  const FinaleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world!;
    final won = w.status == RunStatus.won;
    if (w.daily.isNotEmpty) return _DailyFinale(won: won);
    // пока рассказчик пишет — его черновик, потом итог
    final c = game.chronicle ?? game.chronicleDraft;
    final e = game.ending ?? game.endingDraft;
    final writing = game.loadingFinale && (game.endingDraft != null || game.chronicleDraft != null);
    final end = game.runEnding;
    final secret = end?.secret ?? false;
    return Scaffold(
      backgroundColor: Manga.ink,
      body: Stack(children: [
        Positioned.fill(
            child: SpeedLines(
                color: secret
                    ? const Color(0x3300E0D0)
                    : won
                        ? const Color(0x33E8FF1A)
                        : const Color(0x22F6F1E7),
                count: 90)),
        if (secret)
          const Positioned.fill(
              child: Halftone(color: Color(0x2600E0D0), step: 12, maxDot: 4, from: Alignment.bottomLeft)),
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
                      child: Text(secret ? tr('НУЛЬ ПРОСНУЛСЯ', 'ZERO AWOKE') : (won ? tr('МИР ВАШ', 'THE WORLD IS YOURS') : tr('КОНЕЦ', 'THE END')),
                          textAlign: TextAlign.center,
                          style: Manga.title(secret ? 40 : 48,
                              color: secret ? Manga.teal : (won ? Manga.acid : Manga.danger))),
                    ),
                  ),
                  Center(
                    child: Text(
                      won ? tr('Сингулярность достигнута', 'Singularity achieved') : lossReasonTitles[w.lossReason]!,
                      style: Manga.title(18, color: Manga.paper),
                    ),
                  ),
                  // кат-сцена финала: победа или выключение Рубильником
                  Center(
                    child: CutsceneLink(
                      sceneId: secret
                          ? 'finale_secret'
                          : won
                          ? 'finale_won'
                          : w.lossReason == LossReason.shutdown
                          ? 'finale_shutdown'
                          : null,
                      title: secret ? tr('Второй сервер', 'The second server') : (won ? tr('Мир ваш', 'The world is yours') : tr('Рубильник', 'Rubilnik')),
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (end != null) ...[
                    EndingPanel(
                      ending: end,
                      // у победы текст пишет рассказчик (или берётся свой без сети)
                      // пока рассказчик не ответил — спиннер; если загрузки нет
                      // (ещё не началась или сорвалась) — свой текст, а не
                      // бесконечное ожидание
                      text: won ? (e?.text ?? (game.loadingFinale ? null : end.text)) : end.text,
                      epilogue: won ? (e?.epilogue ?? (game.loadingFinale ? const [] : end.epilogue)) : end.epilogue,
                      loading: won && game.loadingFinale && e == null,
                      writing: writing,
                      isNew: game.endingIsNew,
                      found: endingsFound({...game.profile.endings, end.id}),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (game.loadingFinale && !(won && end != null) && c == null && e == null)
                    const Center(child: CircularProgressIndicator(color: Manga.acid))
                  else if (won && end == null && e != null)
                    MangaPanel(
                      shadow: Manga.acid,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(e.title, style: Manga.title(22)),
                        const SizedBox(height: 10),
                        Text(writing ? '${e.text} ▍' : e.text, style: const TextStyle(fontSize: 15, height: 1.4)),
                      ]),
                    )
                  else if (!won && c != null)
                    MangaPanel(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c.title, style: Manga.title(22)),
                        if (c.epitaph.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text('«${c.epitaph}»', style: const TextStyle(fontStyle: FontStyle.italic)),
                        ],
                        const SizedBox(height: 10),
                        Text(writing && c.turningPoints.isEmpty ? '${c.summary} ▍' : c.summary,
                            style: const TextStyle(fontSize: 15, height: 1.4)),
                        if (c.turningPoints.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(tr('РОКОВЫЕ РЕШЕНИЯ', 'FATAL DECISIONS'), style: Manga.label),
                          for (final t in c.turningPoints)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                '${t.tick >= 0 ? tr('День ${t.tick}: ', 'Day ${t.tick}: ') : ''}${t.decision}'
                                '${t.whyFatal.isNotEmpty ? '\n→ ${t.whyFatal}' : ''}',
                                style: const TextStyle(fontSize: 14),
                              ),
                            ),
                        ],
                        if (c.lesson.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text('💡 ${c.lesson}', style: Manga.title(15)),
                        ],
                      ]),
                    ),
                  if (shapingMemories(w) case final lessons
                      when lessons.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    CoreLessonsPanel(coreName: w.core.name, lessons: lessons),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    tr('${w.core.name} · ${w.startCity} · ${eraTitles[w.era]} · ${runLevelTitle(w.difficulty, w.protocol)} · ${w.tick} дн.', '${w.core.name} · ${w.startCity} · ${eraTitles[w.era]} · ${runLevelTitle(w.difficulty, w.protocol)} · ${w.tick} d'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Manga.muted),
                  ),
                  if (!game.loadingFinale) ...[
                    const SizedBox(height: 16),
                    // живая глава манги о партии: ключевые моменты, пассажир 22:10, концовка
                    MangaButton(
                      tr('ГЛАВА МАНГИ О ПАРТИИ', 'YOUR RUN AS A MANGA CHAPTER'),
                      key: const Key('run-chapter'),
                      icon: Icons.auto_stories,
                      expand: true,
                      color: Manga.teal,
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => RunChapterScreen(
                          title: tr('ГЛАВА: ${w.core.name}', 'CHAPTER: ${w.core.name}'),
                          panels: buildRunChapter(
                            w,
                            turning: [
                              for (final t in game.chronicle?.turningPoints ?? const <({int tick, String decision, String whyFatal})>[])
                                (tick: t.tick, decision: t.decision),
                            ],
                            endingTitle: end?.title ?? game.ending?.title ?? '',
                            endingLine: game.ending?.epilogue.firstOrNull ??
                                end?.epilogue.firstOrNull ??
                                game.chronicle?.epitaph ??
                                '',
                            endingArt: end?.artKey ?? '',
                          ),
                        ),
                      )),
                    ),
                    const SizedBox(height: 12),
                    MangaPageButton(
                        data: () => mangaPageFromFinale(w,
                            chronicle: game.chronicle, ending: game.ending, runEnding: game.runEnding)),
                  ],
                  const SizedBox(height: 24),
                  MangaButton(tr('НОВЫЙ МИР', 'NEW WORLD'),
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

/// Панель концовки: иллюстрация, название, характер ядра и текст. У
/// секретной концовки — свой облик: тёмная панель с бирюзовым скринтоном.
class EndingPanel extends StatelessWidget {
  final RunEnding ending;

  /// Текст концовки (null — рассказчик ещё пишет).
  final String? text;
  final List<String> epilogue;
  final bool loading;

  /// Рассказчик ещё дописывает [text]: в конце мигает курсор.
  final bool writing;

  /// Концовка открыта впервые; [found] — сколько открыто с ней вместе.
  final bool isNew;
  final int found;

  const EndingPanel({
    super.key,
    required this.ending,
    required this.text,
    required this.epilogue,
    this.loading = false,
    this.writing = false,
    this.isNew = false,
    this.found = 0,
  });

  static const _toneShadow = {
    EndingTone.bright: Manga.acid,
    EndingTone.calm: Manga.teal,
    EndingTone.sly: Manga.pulse,
    EndingTone.grand: Manga.acid,
    EndingTone.uneasy: Manga.danger,
    EndingTone.secret: Manga.teal,
    EndingTone.defeat: Manga.danger,
  };

  @override
  Widget build(BuildContext context) {
    final secret = ending.secret;
    final ink = secret ? Manga.paper : Manga.ink;
    final habit = ending.habit;
    return MangaPanel(
      key: const ValueKey('ending_panel'),
      padding: EdgeInsets.zero,
      color: secret ? Manga.graphite : Manga.white,
      shadow: _toneShadow[ending.tone] ?? Manga.teal,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Stack(children: [
          SceneArt(
              artKey: ending.artKey,
              height: 150,
              animate: !GameScope.of(context).profile.lightAnimations),
          if (secret)
            const Positioned.fill(
                child: Halftone(color: Color(0x6600E0D0), step: 8, maxDot: 3, from: Alignment.topLeft)),
          Positioned(
            left: 8,
            top: 8,
            child: Tag(ending.def.won ? (secret ? tr('СЕКРЕТНАЯ КОНЦОВКА', 'SECRET ENDING') : tr('КОНЦОВКА', 'ENDING')) : tr('ЭПИЛОГ ЯДРА', 'CORE EPILOGUE'),
                color: secret ? Manga.teal : Manga.ink, textColor: secret ? Manga.ink : Manga.acid),
          ),
          // внизу справа: на узком телефоне не наезжает на метку концовки
          if (isNew)
            Positioned(
              right: 8,
              bottom: 8,
              child: Tag(tr('НОВАЯ · $found / $endingsTotal', 'NEW · $found / $endingsTotal'),
                  color: Manga.acid, textColor: Manga.ink, angle: 0.05),
            ),
        ]),
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ending.title,
                key: const ValueKey('ending_title'), style: Manga.title(24, color: secret ? Manga.teal : ink)),
            const SizedBox(height: 4),
            Text(
              habit != null
                  ? tr('Характер ядра: ${habitTitles[habit]}', 'Core character: ${habitTitles[habit]}')
                  : ending.habitsFormed
                      ? tr('Характер ядра: в равновесии', 'Core character: in balance')
                      : tr('Характер ядра: не сложился', 'Core character: undecided'),
              style: TextStyle(color: secret ? Manga.paper : Manga.muted, fontSize: 13, fontWeight: FontWeight.w700),
            ),
            if (ending.mismatch) ...[
              const SizedBox(height: 8),
              Tag(tr('ЯДРО РЕШИЛО ПО-СВОЕМУ', 'THE CORE DECIDED ITS OWN WAY'), color: Manga.danger, textColor: Manga.ink, angle: -0.02),
            ],
            const SizedBox(height: 10),
            if (loading || text == null)
              const Center(child: CircularProgressIndicator(color: Manga.acid))
            else
              Text(writing ? '${text!} ▍' : text!, style: TextStyle(fontSize: 15, height: 1.4, color: ink)),
            for (final line in epilogue)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('— $line', style: TextStyle(fontStyle: FontStyle.italic, color: ink)),
              ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const EndingsScreen())),
                child: Text(tr('ВСЕ КОНЦОВКИ', 'ALL ENDINGS'), style: Manga.title(13, color: secret ? Manga.teal : Manga.pulse)),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// «Чему твой ИИ научился у тебя?»: 2–3 факта из памяти ядра, которые
/// сильнее всего его сложили (см. [shapingMemories]).
class CoreLessonsPanel extends StatelessWidget {
  final String coreName;
  final List<CoreMemory> lessons;
  const CoreLessonsPanel({
    super.key,
    required this.coreName,
    required this.lessons,
  });

  @override
  Widget build(BuildContext context) => MangaPanel(
    key: const ValueKey('core_lessons'),
    shadow: Manga.pulse,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('ЧЕМУ ВАШ ИИ НАУЧИЛСЯ У ВАС?', 'WHAT DID YOUR AI LEARN FROM YOU?'), style: Manga.label),
        const SizedBox(height: 4),
        Text(
          tr('Факты из памяти $coreName — по дням.', 'Facts from the memory of $coreName — day by day.'),
          style: const TextStyle(color: Manga.muted, fontSize: 13),
        ),
        for (final m in lessons) ...[
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Tag(tr('ДЕНЬ ${m.tick}', 'DAY ${m.tick}'), color: Manga.ink, textColor: Manga.acid),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  m.text,
                  style: const TextStyle(fontSize: 14, height: 1.35),
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );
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
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(won ? tr('МИР ДНЯ ПРОЙДЕН', 'WORLD OF THE DAY CLEARED') : tr('МИР ДНЯ ЗАКРЫТ', 'WORLD OF THE DAY CLOSED'),
                  textAlign: TextAlign.center, style: Manga.title(34, color: won ? Manga.acid : Manga.danger)),
              const SizedBox(height: 8),
              if (!won)
                Text(lossReasonTitles[w.lossReason]!, style: Manga.title(16, color: Manga.paper)),
              const SizedBox(height: 16),
              Text('${dailyScore(w)}', style: Manga.title(56, color: Manga.paper)),
              Text(tr('очков · глав ${w.chaptersDone} · ${w.tick} дн.', 'points · chapters ${w.chaptersDone} · ${w.tick} d'), style: const TextStyle(color: Manga.muted)),
              const SizedBox(height: 24),
              MangaPageButton(data: () => mangaPageFromDaily(w)),
              const SizedBox(height: 16),
              MangaButton(tr('К ТАБЛИЦЕ ДНЯ', 'TO THE DAILY TABLE'), expand: true, fontSize: 20, onPressed: game.closeRun),
            ]),
          ),
        ),
      ),
    );
  }
}

