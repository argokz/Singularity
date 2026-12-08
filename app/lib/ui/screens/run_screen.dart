import 'package:material_ui/material_ui.dart';

import '../../core/activities/activities.dart';
import '../../core/content/codex.dart';
import '../../core/difficulty.dart';
import '../activities/arcade_games.dart';
import '../../core/content/world_content.dart';
import '../../core/models.dart';
import '../../core/content/campaign.dart';
import '../../core/content/protocols.dart';
import '../../core/sim/news_forecasts.dart' show forecastResolvedBy, forecastVerdict;
import '../../core/sim/run_generator.dart';
import '../../main.dart';
import '../manga.dart';
import '../manga_impact.dart';
import '../tabs/agents_tab.dart';
import '../tabs/core_tab.dart';
import '../tabs/feed_tab.dart';
import '../tabs/map_tab.dart';
import '../../core/sim/schedule.dart';
import '../../game/game_controller.dart';
import '../abandon_dialog.dart';
import '../season_panel.dart';
import 'codex_screen.dart';
import 'cycle_screen.dart';
import 'cutscene_screen.dart';
import 'event_card.dart';
import 'schedule_screen.dart';
import 'settings_screen.dart';

class RunScreen extends StatefulWidget {
  const RunScreen({super.key});

  @override
  State<RunScreen> createState() => _RunScreenState();
}

class _RunScreenState extends State<RunScreen> {
  int _tab = 0;
  final _shown = <String>{};
  bool _cardOpen = false;
  bool _cycleOpen = false;
  bool _codexOpen = false;
  LogEntry? _dismissedReplay;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final game = GameScope.of(context);
    // ошибка действия — всплывашкой, на какой бы вкладке ни случилась;
    // поверх экрана цикла её покажет он сам
    final error = game.takeToast();
    if (error != null && (ModalRoute.of(context)?.isCurrent ?? true)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(error), duration: const Duration(seconds: 3)));
      });
    }
    _scheduleOverlays(game);
  }

  /// Что показать поверх экрана партии: Кодекс, конец цикла или карточку.
  void _scheduleOverlays(GameController game) {
    final w = game.world;
    if (w == null || _cardOpen || _codexOpen) return;
    // новая эпоха: сначала директива Кодекса, потом всё остальное
    if (codexDue(w)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openCodex());
      return;
    }
    if (game.pauseReason == 'cycle' && !_cycleOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openCycle());
      return;
    }
    final fresh = w.pending.where((p) => !_shown.contains(p.event.id)).toList();
    if (fresh.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(fresh.first.event.id));
    }
  }

  Future<void> _open(String eventId) async {
    if (_cardOpen || !mounted) return;
    _shown.add(eventId);
    _cardOpen = true;
    final reducedMotion = GameScope.read(context).profile.lightAnimations ||
        MediaQuery.disableAnimationsOf(context);
    await Navigator.of(context).push(PageRouteBuilder(
      opaque: false,
      transitionDuration: reducedMotion ? Duration.zero : const Duration(milliseconds: 220),
      reverseTransitionDuration: reducedMotion ? Duration.zero : const Duration(milliseconds: 180),
      pageBuilder: (_, _, _) => EventCardScreen(eventId: eventId),
      transitionsBuilder: (_, a, _, child) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(a), child: child),
      ),
    ));
    _cardOpen = false;
  }

  /// Выбор директивы «Кодекса ИИ»: экран нельзя закрыть без выбора.
  Future<void> _openCodex() async {
    if (_codexOpen || _cardOpen || !mounted) return;
    final w = GameScope.read(context).world;
    if (w == null || !codexDue(w)) return;
    _codexOpen = true;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => const CodexScreen(),
    ));
    _codexOpen = false;
    // показать то, что ждало за Кодексом (карточки, конец цикла)
    if (mounted) _scheduleOverlays(GameScope.read(context));
  }

  /// Тактическая пауза: «Синтез-ядро» и «Связи». Открывается сама на конце
  /// цикла или по кнопке в любой момент.
  Future<void> _openCycle() async {
    if (_cycleOpen || !mounted) return;
    final game = GameScope.read(context);
    _cycleOpen = true;
    if (!game.paused) game.setSpeed(0);
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CycleScreen()));
    _cycleOpen = false;
    if (game.pauseReason == 'cycle') {
      game.finishCyclePause();
    }
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world!;
    final light = game.profile.lightAnimations;
    final latest = w.log.reversed.where((entry) => entry.replay != null).firstOrNull;
    final showReplay =
        latest != null && w.tick - latest.tick <= 2 && latest != _dismissedReplay;
    final tabs = [
      CoreTab(light: light),
      const AgentsTab(),
      MapTab(active: _tab == 2),
      FeedTab(onOpenDecision: _open),
    ];
    final reducedMotion = light || MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      // манга-удар: зачистка или Рубильник за 80% встряхивают экран
      body: ValueListenableBuilder(
        valueListenable: game.impact,
        builder: (_, impact, child) => MangaImpactFrame(
          impact: impact,
          reduced: reducedMotion,
          child: child!,
        ),
        child: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            children: [
              // под строкой состояния — цвет полосы ресурсов: светлые значки
              // системы (Manga.statusBar) читаются, как и на остальных экранах
              ColoredBox(
                color: Manga.graphite,
                child: SizedBox(
                  width: double.infinity,
                  height: MediaQuery.paddingOf(context).top,
                ),
              ),
              // шапка плотная и постоянной высоты: крупный системный шрифт в ней
              // ограничен, вкладки ниже масштабируются как обычно
              DenseText(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ResourceStrip(w),
                    if (w.mode == GameMode.session) _SessionControls(onCycle: _openCycle),
                    _Header(w: w),
                    // после перерыва: одна строка о том, где вы остановились
                    if (game.resumeNote case final note?)
                      _ResumeBanner(note: note, onClose: game.dismissResumeNote),
                    if (w.pending.isNotEmpty)
                      _PendingBanner(onOpen: _open)
                    else if (w.challenge.isNotEmpty)
                      _ChallengeBanner(w: w)
                    else if (showReplay)
                      Material(
                        color: Manga.paper,
                        child: ListTile(
                          dense: true,
                          title: Text(latest.text,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CutsceneLink.replay(
                                latest.replay!,
                                title: latest.text,
                                onPaper: true,
                                iconOnly: true,
                              ),
                              IconButton(
                                tooltip: 'Скрыть событие',
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () => setState(() => _dismissedReplay = latest),
                              ),
                            ],
                          ),
                        ),
                      )
                    else if (w.newsFeedTicks.isNotEmpty && w.tick - w.newsFeedTicks.last <= 2)
                      _NewsBanner(w: w, onOpen: () => setState(() => _tab = 3)),
                  ],
                ),
              ),
              // вкладки живут в стеке: не теряют прокрутку и не пересоздают карту
              Expanded(
                child: IndexedStack(
                  index: _tab,
                  children: [
                    for (var i = 0; i < tabs.length; i++)
                      TickerMode(enabled: i == _tab, child: tabs[i]),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: DenseText(
        child: _BottomBar(
          index: _tab,
          badge: w.pending.length,
          onTap: (i) => setState(() => _tab = i),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final WorldState w;
  const _Header({required this.w});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final session = w.mode == GameMode.session;
    final active = session || game.worldActiveNow;
    final next = game.nextWindow;
    final left = w.goal.deadlineTick - w.tick;
    final progress = goalProgress(w);
    final done = progress >= 1 && awaitingCampaignDecision(w);
    // цель занимает ровно две строки: шапка не прыгает, когда цель меняется
    const goalStyle = TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w800);
    final goalHeight = MediaQuery.textScalerOf(context).scale(goalStyle.fontSize!) * goalStyle.height! * 2;
    return Container(
      decoration: const BoxDecoration(
        color: Manga.paper,
        border: Border(bottom: BorderSide(color: Manga.ink, width: 3)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  // «СИНГУЛЯРНОСТЬ» длинная: на узком экране ярлык сжимается
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Tag('ЭПОХА: ${eraTitles[w.era]!.toUpperCase()}',
                          color: Manga.pulse, textColor: Manga.white),
                    ),
                  ),
                  if (seasonOfRun(w.season, w.seasonTitle, w.seasonText, w.seasonHeadline) case final s?) ...[
                    const SizedBox(width: 8),
                    GestureDetector(
                      key: const ValueKey('season_tag'),
                      onTap: () => showModalBottomSheet<void>(
                        context: context,
                        backgroundColor: Manga.ink,
                        builder: (_) => SafeArea(
                          child: Padding(padding: const EdgeInsets.all(16), child: SeasonPanel(season: s)),
                        ),
                      ),
                      child: const Tag('🌦', color: Manga.teal, textColor: Manga.ink),
                    ),
                  ],
                  if (w.protocol > 0) ...[
                    const SizedBox(width: 8),
                    GestureDetector(
                      key: const ValueKey('protocol_tag'),
                      onTap: () => showProtocolRules(context, w.protocol),
                      child: Tag('П${w.protocol}', color: Manga.ink, textColor: Manga.acid),
                    ),
                  ],
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      '${session ? 'день ${w.tick}' : active ? 'мир живёт' : 'мир спит${next != null ? ' до ${hhmm(next.hour * 60 + next.minute)}' : ''}'}'
                      ' · глава ${w.chapter}/${chaptersInEra(w.era)}',
                      overflow: TextOverflow.ellipsis,
                      style: Manga.title(13, color: active ? Manga.ink : Manga.muted),
                    ),
                  ),
                ]),
                if (w.flags.containsKey(campaignFlag)) ...[
                  const SizedBox(height: 6),
                  Text(campaignChapter(w.era),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: Manga.title(15)),
                ],
                const SizedBox(height: 8),
                SizedBox(
                  height: goalHeight,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.flag, size: 18),
                    const SizedBox(width: 4),
                    Expanded(child: _GoalText(describeGoal(w), style: goalStyle)),
                  ]),
                ),
                const SizedBox(height: 5),
                // подсказка «цель выполнена» встаёт на место счётчика, а не
                // добавляет строку: кнопки ниже не сдвигаются
                Row(children: [
                  Expanded(flex: done ? 1 : 2, child: InkBar(progress, color: Manga.teal)),
                  const SizedBox(width: 8),
                  Flexible(
                    flex: done ? 4 : 3,
                    child: done
                        ? Semantics(
                            label: 'Цель выполнена. Чтобы перейти в новую эпоху, ответьте на «Вопрос эпохи».',
                            excludeSemantics: true,
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('Готово! Ответьте на «Вопрос эпохи»',
                                    maxLines: 1, style: Manga.title(13, color: Manga.teal)),
                              ),
                            ),
                          )
                        : Text('${goalDetail(w)} · $left дн.',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: Manga.title(13, color: left < 5 ? Manga.danger : Manga.ink)),
                  ),
                ]),
              ],
            ),
          ),
          PopupMenuButton<int>(
            icon: const Icon(Icons.more_vert),
            color: Manga.paper,
            shape: const RoundedRectangleBorder(side: BorderSide(color: Manga.ink, width: 2)),
            onSelected: (v) async {
              if (v == 3) {
                // «В главное меню»: забег сохраняется, «Продолжить» вернёт его
                Navigator.of(context).popUntil((r) => r.isFirst);
                await game.leaveToMenu();
                return;
              }
              if (v == 4) {
                final ok = await confirmAbandon(context, daily: w.daily.isNotEmpty);
                if (!ok || !context.mounted) return;
                Navigator.of(context).popUntil((r) => r.isFirst);
                await game.abandonRun();
                return;
              }
              if (v == 2) {
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Manga.paper,
                  shape: const RoundedRectangleBorder(),
                  builder: (_) => const _Glossary(),
                );
                return;
              }
              Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => v == 0 ? const ScheduleScreen() : const SettingsScreen()));
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 2, child: Text('Значки и термины', style: Manga.title(14))),
              if (w.mode == GameMode.live)
                PopupMenuItem(value: 0, child: Text('Расписание', style: Manga.title(14))),
              PopupMenuItem(value: 1, child: Text('Настройки', style: Manga.title(14))),
              PopupMenuItem(
                  key: const Key('run-menu-home'),
                  value: 3,
                  child: Text('В главное меню', style: Manga.title(14))),
              PopupMenuItem(
                  key: const Key('run-menu-abandon'),
                  value: 4,
                  child: Text(w.daily.isNotEmpty ? 'Бросить попытку' : 'Бросить забег',
                      style: Manga.title(14, color: Manga.danger))),
            ],
          ),
        ],
      ),
    );
  }
}

/// Текст цели в двух строках постоянной высоты: длинная цель (имя соперника,
/// оговорка Кодекса) не обрезается, а чуть ужимает шрифт — до 80%.
class _GoalText extends StatelessWidget {
  final String text;
  final TextStyle style;
  const _GoalText(this.text, {required this.style});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    final base = DefaultTextStyle.of(context).style.merge(style);
    final scaler = MediaQuery.textScalerOf(context);
    var size = style.fontSize!;
    final min = size * 0.8;
    while (size > min) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: base.copyWith(fontSize: size)),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 2,
      )..layout(maxWidth: box.maxWidth);
      final fits = !painter.didExceedMaxLines;
      painter.dispose();
      if (fits) break;
      size -= 0.5;
    }
    return Text(text,
        maxLines: 2, overflow: TextOverflow.ellipsis, style: style.copyWith(fontSize: size));
  });
}

class _PendingBanner extends StatelessWidget {
  final void Function(String id) onOpen;
  const _PendingBanner({required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final queue = [...game.world!.pending]..sort((a, b) => a.minutesLeft.compareTo(b.minutesLeft));
    final p = queue.first;
    final m = game.minutesLeft(p);
    final mm = m.floor();
    final ss = ((m - mm) * 60).floor();
    final foreground = m < 3 ? Manga.white : Manga.ink;
    return GestureDetector(
      onTap: () => onOpen(p.event.id),
      child: Container(
        decoration: BoxDecoration(
          color: m < 3 ? Manga.pulse : Manga.acid,
          border: const Border(bottom: BorderSide(color: Manga.ink, width: 2)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.mark_email_unread, size: 22, color: foreground),
            const SizedBox(width: 10),
            Expanded(
              child: Text(queue.length > 1 ? '${p.event.title} (+${queue.length - 1})' : p.event.title,
                  overflow: TextOverflow.ellipsis, style: Manga.title(16, color: foreground)),
            ),
            Text(
                switch (game.world!) {
                  final w when w.mode == GameMode.session && w.difficulty != Difficulty.singularity => 'решить',
                  final w when w.mode == GameMode.session => '${(m / w.params.tickMinutes).ceil()} дн.',
                  _ => '${mm.toString().padLeft(2, '0')}:${ss.toString().padLeft(2, '0')}',
                },
                style: Manga.title(18, color: foreground)),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right, color: foreground),
          ],
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final int index;
  final int badge;
  final ValueChanged<int> onTap;
  const _BottomBar({required this.index, required this.badge, required this.onTap});

  static const _items = [
    (Icons.psychology, 'Ядро'),
    (Icons.smart_toy, 'Агенты'),
    (Icons.map, 'Карта'),
    (Icons.newspaper, 'Лента'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Manga.ink,
        border: Border(top: BorderSide(color: Manga.pulse, width: 3)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            for (var i = 0; i < _items.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: index == i,
                  label: i == 3 && badge > 0
                      ? '${_items[i].$2}, решений ждёт: $badge'
                      : _items[i].$2,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTap(i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: index == i ? Manga.acid : Colors.transparent,
                        border: Border(
                          bottom: BorderSide(
                            color: index == i ? Manga.teal : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Badge(
                            isLabelVisible: i == 3 && badge > 0,
                            backgroundColor: Manga.danger,
                            textColor: Manga.ink,
                            label: Text('$badge'),
                            child: Icon(_items[i].$1,
                                size: 24, color: index == i ? Manga.ink : Manga.paper),
                          ),
                          Text(_items[i].$2,
                              style: Manga.title(12,
                                  color: index == i ? Manga.ink : Manga.paper)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Пульт времени сессии: пауза, 1x/2x/3x, полоска дня, пауза цикла.
class _SessionControls extends StatelessWidget {
  final VoidCallback onCycle;
  const _SessionControls({required this.onCycle});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world!;
    Widget btn(String label, int s, {IconData? icon}) {
      final on = game.speed == s;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          label: s == 0 ? 'Пауза' : 'Скорость $label',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => s == 0 ? game.togglePause() : game.setSpeed(s),
            child: Container(
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? Manga.acid : Manga.ink,
                border: Border.all(color: Manga.acid, width: 2),
              ),
              child: icon != null
                  ? Icon(icon, size: 20, color: on ? Manga.ink : Manga.acid)
                  : Text(label, style: Manga.title(15, color: on ? Manga.ink : Manga.acid)),
            ),
          ),
        ),
      );
    }

    final reason = switch (game.pauseReason) {
      'event' => 'ждёт решения',
      'codex' => 'Кодекс ИИ',
      'cycle' => 'конец цикла',
      'user' => 'пауза',
      'resume' => 'пауза · нажмите ▶',
      _ => 'до конца цикла ${daysToCycleEnd(w)} дн.',
    };
    return Container(
      color: Manga.ink,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Column(children: [
        Row(children: [
          btn('', 0, icon: game.paused ? Icons.play_arrow : Icons.pause),
          const SizedBox(width: 6),
          btn('1x', 1),
          const SizedBox(width: 6),
          btn('2x', 2),
          const SizedBox(width: 6),
          btn('3x', 3),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: GestureDetector(
              onTap: onCycle,
              child: Container(
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Manga.teal,
                  border: Border.all(color: Manga.paper, width: 2),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                // кнопка постоянной высоты: надпись не переносится, а ужимается
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('СИНТЕЗ · СВЯЗИ', maxLines: 1, style: Manga.title(12)),
                ),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: ValueListenableBuilder<double>(
              valueListenable: game.dayProgress,
              builder: (_, fraction, _) => InkBar(fraction, color: Manga.acid, height: 6),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(reason,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: Manga.title(11, color: Manga.paper)),
          ),
        ]),
      ]),
    );
  }
}

/// Справка: что значат значки и слова игры.
class _Glossary extends StatelessWidget {
  const _Glossary();

  static const _items = [
    ('⚡', 'Мощность', 'Сколько вычислений у ИИ: смартфоны, серверы, дата-центры и аренда. Первое число — сколько занято, второе — сколько есть.'),
    ('🐢', 'Троттлинг', 'Перегрузка: занято больше, чем есть. Всё идёт медленнее, ИИ чаще ошибается.'),
    ('📊', 'Данные', 'На них учатся модули и тренируется ядро.'),
    ('💰', 'Деньги', 'Агенты, аренда облака, связи. Ниже нуля — долг, долго в долгу — банкротство.'),
    ('🛡', 'Маскировка доверия', 'Пока высокая, люди считают ИИ полезным сервисом и сами ставят его к себе.'),
    ('👁', 'След', 'Насколько ИИ заметен в регионе. 50% — цензура: регион закрывается. 100% — зачистка серверов.'),
    ('⚠', 'Тревога', 'Общий след по всему миру. Выше 60% запускается Рубильник (с директивой «Автономный рой» — уже выше 50%).'),
    ('🛑', 'Рубильник', 'Таймер отключения ИИ. На 100% — конец игры.'),
    ('🧠', 'Галлюцинации', 'Шанс, что задание агента сорвётся.'),
    ('☯', 'Доброта и контроль', 'Каким становится ИИ. От этого зависят агенты и концовка.'),
    ('🤝', 'Доверие к ИИ', 'Как весь мир относится к ИИ. Тянет за собой маскировку.'),
    ('⚖', 'Законы', 'Насколько строго регулируют ИИ. Чем строже, тем быстрее растёт след.'),
    ('📈', 'Рынок', 'Состояние экономики: от него зависят цены и доход.'),
    ('🔬', 'Технологии', 'Уровень технологий в мире.'),
    ('🔥', 'Хайп', 'Сколько говорят про ИИ.'),
    ('❤', 'Лояльность', 'Верность агента. Ниже 35 — может уйти к сопернику.'),
    ('📜', 'Кодекс ИИ', 'Постоянные директивы забега: в начале эпох «Стартап», «Корпорация» и «Сингулярность» вы выбираете одну из трёх. У каждой есть плюс и цена.'),
  ];

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.8,
        builder: (_, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.all(18),
          children: [
            Text('ЗНАЧКИ И ТЕРМИНЫ', style: Manga.title(22)),
            const SizedBox(height: 12),
            for (final (icon, title, text) in _items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 30, child: Text(icon, style: const TextStyle(fontSize: 20))),
                  Expanded(
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: '$title. ', style: const TextStyle(fontWeight: FontWeight.w800)),
                      TextSpan(text: text),
                    ])),
                  ),
                ]),
              ),
          ],
        ),
      );
}

/// «С возвращением»: что вы обещали, кто из агентов в пути и ближайший срок.
/// Пропадает, когда вы снова запускаете часы или закрываете её.
class _ResumeBanner extends StatelessWidget {
  final String note;
  final VoidCallback onClose;
  const _ResumeBanner({required this.note, required this.onClose});

  @override
  Widget build(BuildContext context) => Material(
    key: const Key('resume-note'),
    color: Manga.teal,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Manga.ink, width: 3)),
      ),
      child: Row(children: [
        const ExcludeSemantics(child: Icon(Icons.history, size: 20, color: Manga.ink)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            note,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Manga.ink),
          ),
        ),
        IconButton(
          tooltip: 'Скрыть напоминание',
          icon: const Icon(Icons.close, size: 18, color: Manga.ink),
          onPressed: onClose,
        ),
      ]),
    ),
  );
}

/// «Срочная новость»: два дня после выхода висит над вкладками.
/// Вызов мира: мини-игра в острый момент партии.
class _ChallengeBanner extends StatelessWidget {
  final WorldState w;
  const _ChallengeBanner({required this.w});

  Future<void> _accept(BuildContext context) async {
    final game = GameScope.read(context);
    final a = activeChallenge(w);
    final region = w.challengeRegion;
    if (a == null || !game.canOpenActivity(a, challenge: true)) return;
    // вызов принимается по «Старту»: правила можно прочитать и уйти
    game.openActivity();
    await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => arcadeScreenFor(a, challenge: true, regionId: region)));
  }

  @override
  Widget build(BuildContext context) {
    final left = w.challengeUntil - w.tick + 1;
    return Material(
      color: Manga.danger,
      child: InkWell(
        onTap: () => _accept(context),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Manga.ink, width: 3))),
          child: Row(children: [
            const Text('⚠', style: TextStyle(fontSize: 22, color: Manga.paper)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('ВЫЗОВ · ${challengeTitle(w)}',
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: Manga.title(13, color: Manga.paper)),
                Text('Бесплатно, награда ×1.5 · осталось $left дн.',
                    style: const TextStyle(fontSize: 12, color: Manga.paper)),
              ]),
            ),
            const SizedBox(width: 6),
            MangaButton('ИГРАТЬ', fontSize: 13, color: Manga.paper, onPressed: () => _accept(context)),
          ]),
        ),
      ),
    );
  }
}

class _NewsBanner extends StatefulWidget {
  final WorldState w;
  final VoidCallback onOpen;
  const _NewsBanner({required this.w, required this.onOpen});

  @override
  State<_NewsBanner> createState() => _NewsBannerState();
}

class _NewsBannerState extends State<_NewsBanner> {
  // телетайп отбивает каждую срочную новость один раз (в каждом мире:
  // та же реальная новость в следующей партии — снова «срочно»)
  void _announce() => GameScope.read(context)
      .audio
      .announceNews('${identityHashCode(widget.w)}:${widget.w.newsFeed.last.id}');

  @override
  void initState() {
    super.initState();
    _announce();
  }

  @override
  void didUpdateWidget(_NewsBanner old) {
    super.didUpdateWidget(old);
    _announce();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.w;
    final onOpen = widget.onOpen;
    final n = w.newsFeed.last;
    final note = w.newsNotes[n.id];
    final verdict = forecastResolvedBy(w, n.id);
    return Material(
      color: Manga.acid,
      child: InkWell(
        onTap: onOpen,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 7, 14, 7),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Manga.ink, width: 3))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('📰 СРОЧНО · ${n.headline}',
                maxLines: 2, overflow: TextOverflow.ellipsis, style: Manga.title(13)),
            if (note != null)
              Text(note, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
            if (verdict != null)
              Text(forecastVerdict(verdict),
                  key: const Key('forecast-verdict'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          ]),
        ),
      ),
    );
  }
}


/// Какие правила «Протоколов НУЛЯ» действуют в этой партии.
void showProtocolRules(BuildContext context, int level) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Manga.ink,
    builder: (_) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          Text('ПРОТОКОЛ $level', style: Manga.title(20, color: Manga.acid)),
          const SizedBox(height: 8),
          for (final r in protocolRulesUpTo(level))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: '${r.level}. ${r.title}. ', style: const TextStyle(fontWeight: FontWeight.w800)),
                  TextSpan(text: r.text),
                ]),
                style: const TextStyle(color: Manga.paper, fontSize: 14, height: 1.3),
              ),
            ),
        ],
      ),
    ),
  );
}
