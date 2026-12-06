import 'package:material_ui/material_ui.dart';

import '../../core/activities/city_pilots.dart';
import '../../core/activities/night_route.dart';
import '../../core/activities/route_audit.dart';
import '../../core/difficulty.dart';
import '../../core/content/campaign.dart';
import '../../core/content/easter_eggs.dart';
import '../../core/sim/ai_mind.dart';
import '../../core/sim/codex_rules.dart';
import '../../core/content/codex.dart';
import '../../core/content/ai_lines.dart';
import '../../core/models.dart';
import '../../core/sim/balance.dart';
import '../../main.dart';
import '../../services/game_audio.dart';
import '../activities/city_pilots_screen.dart';
import '../activities/night_route_screen.dart';
import '../activities/route_audit_screen.dart';
import '../../core/content/countries.dart';
import '../../game/impact.dart';
import '../ai_orb.dart';
import '../cast_portrait.dart';
import '../manga.dart';
import '../manga_impact.dart';
import '../swipe_choice.dart';
import 'cutscene_screen.dart';

/// Карточка события в виде страницы манги. Решение необратимо.
class EventCardScreen extends StatefulWidget {
  final String eventId;
  const EventCardScreen({super.key, required this.eventId});

  @override
  State<EventCardScreen> createState() => _EventCardScreenState();
}

class _EventCardScreenState extends State<EventCardScreen> {
  Effects? _result;
  String? _picked;

  /// Реплика ядра, если решение нарушило Кодекс.
  String? _codexReaction;
  bool _busy = false;
  late final VoidCallback _restoreMusic;

  /// К какому варианту склонилась карточка при свайпе.
  int? _lean;

  /// Какую кнопку выбора игрок сейчас трогает (или над какой мышь).
  int? _pointing;

  /// Поворот рассказчика: удар при открытии карточки.
  MangaImpact? _twist;

  void _point(int i, bool on) {
    if (on ? _pointing == i : _pointing != i) return;
    setState(() => _pointing = on ? i : null);
  }

  @override
  void initState() {
    super.initState();
    final game = GameScope.read(context);
    final audio = game.audio;
    _restoreMusic = audio.duckMusic();
    audio.play(GameCue.event);
    final w = game.world;
    final e = w?.pending
        .where((p) => p.event.id == widget.eventId)
        .firstOrNull
        ?.event;
    if (w == null || e == null) return;
    if (impactForEvent(e) case final kind?) {
      _twist = MangaImpact(kind, 0);
      game.audio.impact();
    }
    // ядро задыхается или «видит» лишнее — музыка на миг плывёт
    if (wobbleFor(w)) audio.wobble();
    // писк говорящего — после сигнала карточки, чтобы не наложиться
    audio.blip(
      blipVoiceFor(
        e.speaker,
        cast: w.cast,
        coreName: w.core.name,
        morality: w.morality,
      ),
      e.id,
      delay: const Duration(milliseconds: 320),
    );
  }

  @override
  void dispose() {
    _restoreMusic();
    super.dispose();
  }

  Future<void> _choose(PendingDecision p, int i) async {
    if (_busy) return;
    final game = GameScope.read(context);
    final w = game.world;
    if (w == null) return;
    final e = p.event;
    // каприз ядра: такой выбор не уходит в контроллер вовсе
    final problem = aiChoiceProblem(w, e, i);
    if (problem != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(problem),
            duration: const Duration(seconds: 3),
          ),
        );
      return;
    }
    // Кодекс: закрытый вариант — только после явного согласия на нарушение
    final blockers = codexBlockers(w, e, i);
    if (blockers.isNotEmpty) {
      final agreed = await _confirmBreak(blockers, e.choices[i]);
      if (!agreed || !mounted) return;
    }
    final label = i == aiOwnChoiceIndex(e)
        ? (() {
            final own = aiOwnChoice(w, e);
            return '${own.choice.label}\n${own.outcomeTitle}';
          })()
        : e.choices[i.clamp(0, e.choices.length - 1)].label;
    setState(() => _busy = true);
    final applied = await game.decide(e.id, i, breakCodex: blockers.isNotEmpty);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = applied;
      _codexReaction = applied == null ? null : game.lastCodexReaction;
      if (applied != null) _picked = label;
      _lean = null;
      _pointing = null;
    });
  }

  /// Подтверждение «Нарушить Кодекс»: что именно и чем придётся платить.
  Future<bool> _confirmBreak(List<Directive> blockers, Choice choice) async {
    final w = GameScope.read(context).world;
    if (w == null) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Manga.paper,
        // на низком экране длинный список цены прокручивается
        scrollable: true,
        shape: const RoundedRectangleBorder(
          side: BorderSide(color: Manga.ink, width: 3),
        ),
        title: Text('Нарушить Кодекс?', style: Manga.title(22)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final d in blockers) ...[
              Text(
                '${d.emoji} ${d.title}: запрещено — ${codexLockedTagsText(d, choice)}.',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                codexBreakCount(w, d.id) + 1 >= codexBreakLimit
                    ? 'Это второе нарушение: директива будет нарушена навсегда. '
                          'Сильной стороны больше не будет, а цена останется.'
                    : 'Сильная сторона директивы не будет действовать '
                          '$codexBreakPauseDays дн., а цена останется. '
                          'Второе нарушение — навсегда.',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              '🛡 −${codexBreakMask.round()}, ядро станет хитрее.',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Manga.pulse,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Не нарушать'),
          ),
          TextButton(
            key: const Key('codex-break-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Нарушить Кодекс'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world;
    final idx =
        w?.pending.indexWhere((p) => p.event.id == widget.eventId) ?? -1;
    final p = idx >= 0 ? w!.pending[idx] : null;

    if (_result != null) {
      return _ResultView(
        label: _picked!,
        effects: _result!,
        world: w,
        codexReaction: _codexReaction,
      );
    }
    if (p == null) {
      if (_busy) return const Scaffold(backgroundColor: Manga.ink);
      // решение уже принято (например, истёк срок)
      if (ModalRoute.isCurrentOf(context) == true) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && ModalRoute.of(context)?.isCurrent == true) {
            Navigator.of(context).maybePop();
          }
        });
      }
      return const SizedBox.shrink();
    }

    final e = p.event;
    // герой кампании — по имени из страны партии (или из старого сохранения)
    final portrait = castMemberBySpeaker(w!.cast, e.speaker)?.role;
    final total = switch (e.deadlineClass) {
      DeadlineClass.normal => w.params.deadlineMinutes.toDouble(),
      DeadlineClass.urgent => w.params.deadlineMinutes * 0.6,
      DeadlineClass.critical => w.params.deadlineMinutes * 0.35,
    };
    final left = game.minutesLeft(p);
    final bored = aiBoredChoiceIndex(w, e);
    final ownIdea = aiOwnChoiceAvailable(w, e);
    final locks = codexLocks(w, e);
    final cityPackage = PilotPackage.fromFlags(w.flags);
    final auditLead = AuditLead.fromFlags(w.flags);
    final activity = switch (e.id) {
      nightRouteEventId => _CampaignActivity(
        label: 'СОБРАТЬ НОЧНОЙ МАРШРУТ',
        icon: Icons.directions_bus_outlined,
        page: const NightRouteScreen(),
        enabled: !_busy,
        reward: w.flags.containsKey(nightRouteSolved)
            ? 'Данные +${nightRouteData.toInt()}'
            : null,
        reply: '«Успеваем к закрытию. Возьму расписание на встречу с городом».',
      ),
      cityPilotsEventId => _CampaignActivity(
        label: 'ПОДОБРАТЬ ГОРОДСКИЕ ПИЛОТЫ',
        icon: Icons.location_city,
        page: const CityPilotsScreen(),
        enabled: !_busy,
        reward: cityPackage?.reward,
        reply: cityPackage?.reply,
      ),
      routeAuditEventId => _CampaignActivity(
        label: 'РАЗОБРАТЬ ИСЧЕЗНОВЕНИЕ РЕЙСА',
        icon: Icons.find_in_page_outlined,
        page: const RouteAuditScreen(),
        enabled: !_busy,
        reward: auditLead == null ? null : 'Данные +${routeAuditData.toInt()}',
        reply: auditLead?.reply,
      ),
      _ => null,
    };
    final reduced =
        game.profile.lightAnimations || MediaQuery.disableAnimationsOf(context);
    // Reigns: пару вариантов можно выбрать свайпом карточки
    final swipe = e.choices.length == 2;
    final focus = _lean ?? _pointing;
    final focusChoice = focus != null && focus < e.choices.length
        ? e.choices[focus]
        : null;
    final highlight = focusChoice == null
        ? const <StripSlot, int>{}
        : choiceHighlights(w, focusChoice);
    final panel = MangaPanel(
      padding: EdgeInsets.zero,
      shadow: Manga.acid,
      shadowOffset: 7,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (portrait == null)
            ComicReveal(
              animate: !game.profile.lightAnimations,
              child: SceneArt(artKey: e.artKey, height: 170),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (portrait != null)
                  Row(
                    children: [
                      ComicReveal(
                        animate: !game.profile.lightAnimations,
                        child: CastPortrait(country: w.country, role: portrait),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(e.speaker, style: Manga.title(17))),
                    ],
                  )
                else if (e.speaker.isNotEmpty)
                  Tag(e.speaker, color: Manga.teal, textColor: Manga.ink),
                const SizedBox(height: 10),
                Text(e.title, style: Manga.title(24)),
                const SizedBox(height: 10),
                Text(
                  e.text,
                  style: const TextStyle(fontSize: 16, height: 1.35),
                ),
                if (aiCommentFor(w, e) case final comment?) ...[
                  const SizedBox(height: 10),
                  _AiComment(comment),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: Manga.ink.withValues(alpha: 0.97),
      body: MangaImpactFrame(
        impact: _twist,
        playOnInit: true,
        reduced: reduced,
        child: Stack(
          children: [
            const Positioned.fill(
              child: Halftone(
                color: Color(0x80B91849),
                from: Alignment.topRight,
              ),
            ),
            Positioned.fill(child: SpeedLines(seed: e.id.hashCode, count: 38)),
            SafeArea(
              child: Column(
                children: [
                  // те же ресурсы, что на экране партии: выбор подсвечивает,
                  // что он изменит
                  ResourceStrip(w, highlight: highlight),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            Row(
                              children: [
                                // метки переносятся строкой ниже: на узком
                                // телефоне рядом с ядром и крестиком им тесно
                                Expanded(
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      if (campaignEventLabel(e)
                                          case final label?)
                                        Tag(
                                          label,
                                          color: Manga.acid,
                                          textColor: Manga.ink,
                                        )
                                      else if (e.deadlineClass !=
                                          DeadlineClass.normal)
                                        Tag(
                                          e.deadlineClass ==
                                                  DeadlineClass.critical
                                              ? 'КРИТИЧНО'
                                              : 'СРОЧНО',
                                          color: Manga.pulse,
                                          textColor: Manga.white,
                                        ),
                                      if (e.twist)
                                        Tag(
                                          'ПОВОРОТ',
                                          color: Manga.pulse,
                                          textColor: Manga.acid,
                                        ),
                                    ],
                                  ),
                                ),
                                // ядро следит за вашим выбором
                                ExcludeSemantics(
                                  child: AiOrb(
                                    key: const Key('event-orb'),
                                    size: 52,
                                    animate: !reduced,
                                    look: w.core.look,
                                    egg: easterEggFor(w.core.name),
                                    mood: moodFor(
                                      suspicion: w.alarm,
                                      morality: w.morality,
                                      habit: dominantHabit(w),
                                    ),
                                    gaze: orbGazeFor(
                                      lean: _lean,
                                      pointing: _pointing,
                                      choiceCount: e.choices.length,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Решить позже',
                                  color: Manga.paper,
                                  icon: const Icon(Icons.close),
                                  onPressed: () =>
                                      Navigator.of(context).maybePop(),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            if (swipe)
                              SwipeChoice(
                                labels: [for (final c in e.choices) c.label],
                                enabled: !_busy,
                                animate: !reduced,
                                onLean: (lean) => setState(() => _lean = lean),
                                onChoose: (i) => _choose(p, i),
                                child: panel,
                              )
                            else
                              panel,
                            const SizedBox(height: 14),
                            if (activity != null) ...[
                              activity,
                              const SizedBox(height: 16),
                            ],
                            CutsceneLink(sceneId: e.id, title: e.title),
                            if (w.mode == GameMode.session &&
                                w.difficulty != Difficulty.singularity)
                              Text(
                                '⏸ Время стоит, пока вы решаете.',
                                textAlign: TextAlign.center,
                                style: Manga.title(15, color: Manga.paper),
                              )
                            else if (w.mode == GameMode.session)
                              Text(
                                'Мир не ждёт: ещё ${(left / w.params.tickMinutes).ceil()} дн. до решения по умолчанию.',
                                textAlign: TextAlign.center,
                                style: Manga.title(15, color: Manga.danger),
                              )
                            else
                              _Countdown(left: left, total: total),
                            // В «Сессии» время стоит — срок не истечёт, строка только путала бы.
                            if (!(w.mode == GameMode.session &&
                                w.difficulty != Difficulty.singularity)) ...[
                              const SizedBox(height: 8),
                              Text(
                                'Если срок истечёт: ${e.choices[codexDefaultChoice(w, e)].label}. '
                                'Принятое решение окончательно.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Manga.paper,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                            for (var i = 0; i < e.choices.length; i++) ...[
                              _Pointing(
                                onChange: (on) => _point(i, on),
                                child: i == bored
                                    ? _BoredChoice(
                                        label: e.choices[i].label,
                                        onPressed: _busy
                                            ? null
                                            : () => _choose(p, i),
                                      )
                                    : locks.containsKey(i)
                                    ? _CodexLockedChoice(
                                        key: Key('codex-locked-$i'),
                                        directive: locks[i]!.first,
                                        reason: codexLockedTagsText(
                                          locks[i]!.first,
                                          e.choices[i],
                                        ),
                                        label: e.choices[i].label,
                                        onBreak: _busy
                                            ? null
                                            : () => _choose(p, i),
                                      )
                                    : Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          MangaButton(
                                            e.choices[i].label,
                                            expand: true,
                                            // у пары — стрелка стороны свайпа
                                            icon: swipe
                                                ? (i == 0
                                                      ? Icons.west
                                                      : Icons.east)
                                                : null,
                                            // кислотный цвет — у идеи ядра, когда она есть
                                            color: i.isEven && !ownIdea
                                                ? Manga.acid
                                                : Manga.paper,
                                            onPressed: _busy
                                                ? null
                                                : () => _choose(p, i),
                                          ),
                                          _ChoiceForecast(
                                            world: w,
                                            choice: e.choices[i],
                                          ),
                                        ],
                                      ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            if (ownIdea) ...[
                              _Pointing(
                                onChange: (on) =>
                                    _point(aiOwnChoiceIndex(e), on),
                                child: _OwnIdeaChoice(
                                  coreName: w.core.name,
                                  label: aiOwnChoice(w, e).choice.label,
                                  onPressed: _busy
                                      ? null
                                      : () => _choose(p, aiOwnChoiceIndex(e)),
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            if (swipe && !_busy)
                              Text(
                                '⇠ Или смахните карточку: влево — первый вариант, вправо — второй ⇢',
                                textAlign: TextAlign.center,
                                style: Manga.title(12, color: Manga.paper),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Следит, какую кнопку выбора трогает игрок: палец на кнопке или мышь
/// над ней. Жесты кнопки не перехватывает.
class _Pointing extends StatelessWidget {
  final ValueChanged<bool> onChange;
  final Widget child;
  const _Pointing({required this.onChange, required this.child});

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => onChange(true),
    onExit: (_) => onChange(false),
    child: Listener(
      onPointerDown: (_) => onChange(true),
      onPointerUp: (_) => onChange(false),
      onPointerCancel: (_) => onChange(false),
      child: child,
    ),
  );
}

/// Реплика самого ядра под текстом карточки.
class _AiComment extends StatelessWidget {
  final String text;
  const _AiComment(this.text);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
    decoration: const BoxDecoration(
      border: Border(left: BorderSide(color: Manga.pulse, width: 4)),
    ),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 14,
        height: 1.3,
        fontStyle: FontStyle.italic,
        fontWeight: FontWeight.w700,
        color: Manga.pulse,
      ),
    ),
  );
}

/// Своя идея ядра (🧠 выше 40%): кислотная кнопка с подписью.
class _OwnIdeaChoice extends StatelessWidget {
  final String coreName;
  final String label;
  final VoidCallback? onPressed;
  const _OwnIdeaChoice({
    required this.coreName,
    required this.label,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Tag('ИДЕЯ ЯДРА $coreName', color: Manga.pulse, textColor: Manga.acid),
      const SizedBox(height: 8),
      MangaButton(
        label,
        icon: Icons.auto_awesome,
        expand: true,
        color: Manga.acid,
        onPressed: onPressed,
      ),
      const Padding(
        padding: EdgeInsets.fromLTRB(10, 7, 10, 0),
        child: Text(
          '🧠 Предсказать нельзя: обычно выходит странно, иногда — гениально, иногда — плохо.',
          style: TextStyle(color: Manga.acid, fontSize: 12),
        ),
      ),
    ],
  );
}

/// Вариант, закрытый Кодексом: значок директивы, причина и кнопка
/// «Нарушить Кодекс» (с подтверждением и ценой).
class _CodexLockedChoice extends StatelessWidget {
  final Directive directive;
  final String reason;
  final String label;
  final VoidCallback? onBreak;
  const _CodexLockedChoice({
    super.key,
    required this.directive,
    required this.reason,
    required this.label,
    this.onBreak,
  });

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
    decoration: BoxDecoration(
      color: Manga.graphite,
      border: Border.all(color: Manga.pulse, width: 2),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Tag(
          'КОДЕКС: ${directive.emoji} ${directive.title.toUpperCase()}',
          color: Manga.pulse,
          textColor: Manga.white,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Icon(Icons.lock_outline, size: 18, color: Manga.muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: Manga.muted,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: Manga.pulse,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Запрещено Кодексом: $reason. ${directive.rule}',
          style: const TextStyle(color: Manga.paper, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: MangaButton(
            'Нарушить Кодекс',
            icon: Icons.gavel,
            fontSize: 14,
            color: Manga.paper,
            onPressed: onBreak,
          ),
        ),
      ],
    ),
  );
}

/// «Замыленный» вариант (🧠 выше 75%): ядро отказывается его выполнять.
class _BoredChoice extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  const _BoredChoice({required this.label, this.onPressed});

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: false,
    label: '$aiBoredLabel. $label',
    child: GestureDetector(
      onTap: onPressed,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Manga.graphite,
          border: Border.all(color: Manga.muted, width: 2),
          boxShadow: const [
            BoxShadow(color: Color(0x88FF4FA3), offset: Offset(-3, 0)),
            BoxShadow(color: Color(0x8800E0D0), offset: Offset(3, 2)),
          ],
        ),
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(aiBoredLabel, style: Manga.title(17, color: Manga.acid)),
              const SizedBox(height: 4),
              Text(
                label,
                style: const TextStyle(
                  color: Manga.muted,
                  fontSize: 13,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: Manga.pulse,
                ),
              ),
              const SizedBox(height: 2),
              const Text(
                'Снизьте 🧠 до 75%: «Уменьшить ошибки» или «Сборка нейросети».',
                style: TextStyle(color: Manga.paper, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _CampaignActivity extends StatelessWidget {
  final String label;
  final IconData icon;
  final Widget page;
  final bool enabled;
  final String? reward;
  final String? reply;

  const _CampaignActivity({
    required this.label,
    required this.icon,
    required this.page,
    required this.enabled,
    this.reward,
    this.reply,
  });

  @override
  Widget build(BuildContext context) {
    final reward = this.reward;
    final reply = this.reply;
    if (reward != null) {
      return MangaPanel(
        shadow: Manga.teal,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(reward, style: Manga.title(16)),
            if (reply != null) ...[const SizedBox(height: 4), Text(reply)],
          ],
        ),
      );
    }
    return MangaButton(
      label,
      icon: icon,
      color: Manga.teal,
      expand: true,
      onPressed: enabled
          ? () async {
              final restore = GameScope.read(context).audio
                  .useTheme(MusicTheme.planning);
              try {
                await Navigator.of(context)
                    .push(MaterialPageRoute<bool>(builder: (_) => page));
              } finally {
                restore();
              }
            }
          : null,
    );
  }
}

class _ChoiceForecast extends StatelessWidget {
  final WorldState world;
  final Choice choice;

  const _ChoiceForecast({required this.world, required this.choice});

  @override
  Widget build(BuildContext context) {
    final params = world.params;
    final applied = clampEffects(choice.effects, params, world.era);
    // след ложится на самый «засвеченный» регион: на 100 там будет зачистка
    final hot = world.mostExposed;
    final canBeShutDown =
        hot.trace + (applied['suspicion'] ?? 0) >= 100 &&
        (applied['suspicion'] ?? 0) > 0;
    final money = applied['money'] ?? 0;
    final worsensDebt = money < 0 && world.res.money + money < 0;
    final hint = params.previewEffects
        ? describeEffects(applied, era: world.era)
        : params.hints
        ? [
            if ((applied['suspicion'] ?? 0) > 0) '👁 след растёт',
            if ((applied['suspicion'] ?? 0) < 0) '👁 след остывает',
            if (money > 0) '💰 придут деньги',
            if (money < 0) '💰 нужны деньги',
            if ((applied['data'] ?? 0) > 0) '📊 придут данные',
            if ((applied['data'] ?? 0) < 0) '📊 нужны данные',
            if ((applied['influence'] ?? 0) > 0) '🛡 маскировка растёт',
            if ((applied['influence'] ?? 0) < 0) '🛡 маскировка падает',
            if ((applied['compute'] ?? 0) < 0) '⚡ сбой мощности',
          ].join(' · ')
        : '';
    final hasEcho =
        choice.delayedEffects.values.any((v) => v != 0) ||
        choice.hiddenConsequence.isNotEmpty;
    if (hint.isEmpty && !canBeShutDown && !worsensDebt && !hasEcho) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hint.isNotEmpty)
            Text(
              hint,
              style: const TextStyle(color: Manga.paper, fontSize: 13),
            ),
          if (canBeShutDown)
            Text(
              'Этот выбор может вызвать зачистку в регионе «${world.mostExposed.name}».',
              style: TextStyle(
                color: Manga.danger,
                fontWeight: FontWeight.w800,
              ),
            ),
          if (worsensDebt)
            const Text(
              'После этого выбора вы уйдёте в долг (💰 ниже нуля).',
              style: TextStyle(
                color: Manga.danger,
                fontWeight: FontWeight.w800,
              ),
            ),
          if (hasEcho)
            const Text(
              'Последствия могут проявиться через несколько дней.',
              style: TextStyle(color: Manga.paper, fontSize: 12),
            ),
        ],
      ),
    );
  }
}

class _Countdown extends StatelessWidget {
  final double left;
  final double total;
  const _Countdown({required this.left, required this.total});

  @override
  Widget build(BuildContext context) {
    final mm = left.floor();
    final ss = ((left - mm) * 60).floor();
    final danger = left < total * 0.25;
    return Row(
      children: [
        Expanded(
          child: InkBar(
            left / total,
            color: danger ? Manga.danger : Manga.acid,
            height: 14,
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '${mm.toString().padLeft(2, '0')}:${ss.toString().padLeft(2, '0')}',
          style: Manga.title(20, color: danger ? Manga.danger : Manga.acid),
        ),
      ],
    );
  }
}

class _ResultView extends StatelessWidget {
  final String label;
  final Effects effects;
  final WorldState? world;

  /// Реплика ядра о нарушении Кодекса (или null).
  final String? codexReaction;
  const _ResultView({
    required this.label,
    required this.effects,
    required this.world,
    this.codexReaction,
  });

  @override
  Widget build(BuildContext context) {
    final vis = world?.params.numbers ?? NumberVisibility.exact;
    final text = describeEffects(effects, vis: vis, era: world?.era);
    return Scaffold(
      backgroundColor: Manga.ink.withValues(alpha: 0.97),
      body: Stack(
        children: [
          const Positioned.fill(
            child: SpeedLines(color: Color(0x44E8FF1A), count: 80),
          ),
          SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Transform.rotate(
                      angle: -0.08,
                      child: Text(
                        'РЕШЕНО!',
                        style: Manga.title(52, color: Manga.acid),
                      ),
                    ),
                    const SizedBox(height: 16),
                    MangaPanel(
                      child: Column(
                        children: [
                          Text(
                            label,
                            textAlign: TextAlign.center,
                            style: Manga.title(18),
                          ),
                          if (text.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              text,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 18),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (codexReaction case final line?) ...[
                      const SizedBox(height: 14),
                      Tag(
                        'КОДЕКС НАРУШЕН',
                        color: Manga.pulse,
                        textColor: Manga.white,
                      ),
                      const SizedBox(height: 8),
                      _AiComment(line),
                    ],
                    const SizedBox(height: 24),
                    MangaButton(
                      'ДАЛЬШЕ',
                      onPressed: () => Navigator.of(context).maybePop(),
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

/// Иллюстрация сцены. Пока художник не прислал картинку — рисованная заглушка
/// в том же стиле: скринтон, линии скорости и крупная пиктограмма.
class SceneArt extends StatelessWidget {
  final String artKey;
  final double height;
  const SceneArt({super.key, required this.artKey, this.height = 160});

  static const _icons = {
    'scene_garage': Icons.garage,
    'scene_office': Icons.business,
    'scene_datacenter': Icons.storage,
    'scene_city_night': Icons.location_city,
    'scene_press': Icons.mic,
    'scene_government': Icons.account_balance,
    'scene_investor': Icons.business_center,
    'scene_lab': Icons.science,
    'scene_social_media': Icons.phone_android,
    'scene_hacker_den': Icons.memory,
    'scene_rival': Icons.smart_toy,
    'scene_protest': Icons.campaign,
    'scene_market': Icons.show_chart,
    'scene_space': Icons.satellite_alt,
    'scene_world_map': Icons.public,
    'scene_family': Icons.home,
    'scene_school': Icons.school,
    'scene_server_room_alarm': Icons.warning_amber,
    'scene_singularity': Icons.blur_circular,
  };

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Image.asset(
        'assets/art/scenes/$artKey.webp',
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          color: Manga.paper,
          child: Stack(
            fit: StackFit.expand,
            children: [
              SpeedLines(
                color: const Color(0x220B0B10),
                count: 50,
                seed: artKey.hashCode,
              ),
              Halftone(
                color: const Color(0x5500E0D0),
                step: 10,
                maxDot: 3.5,
                from: Alignment.bottomRight,
              ),
              Center(
                child: Icon(
                  _icons[artKey] ?? Icons.bolt,
                  size: 72,
                  color: Manga.ink,
                ),
              ),
              Container(
                decoration: const BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: Manga.ink, width: 3),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
