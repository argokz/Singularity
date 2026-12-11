import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/activities/city_pilots.dart';
import '../../core/activities/night_route.dart';
import '../../core/activities/route_audit.dart';
import '../../core/activities/route_case.dart';
import '../../core/difficulty.dart';
import '../../core/content/campaign.dart';
import '../../core/content/easter_eggs.dart';
import '../../core/sim/ai_mind.dart';
import '../../core/sim/codex_rules.dart';
import '../../core/sim/core_proposals.dart';
import '../../core/sim/habit_shift.dart';
import '../../core/sim/last_bus.dart' show lastBusEventId, lastBusCoreFlag;
import '../../core/sim/route_signature.dart';
import '../../core/sim/load_shift.dart';
import '../../core/sim/witness_hearing.dart';
import '../../core/content/codex.dart';
import '../../core/content/ai_lines.dart';
import '../../core/l10n.dart';
import '../../core/models.dart';
import '../../core/sim/balance.dart';
import '../../core/sim/actions.dart' show kindnessReturn, kindnessReturnDays;
import '../../main.dart';
import '../../services/game_audio.dart';
import '../activities/city_pilots_screen.dart';
import '../activities/night_route_screen.dart';
import '../activities/load_shift_screen.dart';
import '../activities/witness_hearing_screen.dart';
import '../activities/route_audit_screen.dart';
import '../activities/council_screen.dart';
import '../../core/sim/council.dart' show isCouncilCard;
import '../activities/route_case_screen.dart';
import '../../core/content/countries.dart';
import '../../game/impact.dart';
import '../../game/map_changes.dart'
    show HomeMapState, homeMapCaption, homeMapState;
import '../ai_orb.dart';
import '../cast_portrait.dart';
import '../habit_shift_view.dart';
import '../live_scene.dart';
import '../manga.dart';
import '../manga_impact.dart';
import '../route_signature_dossier.dart';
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
  String? _outcome;

  /// Реплика ядра, если решение нарушило Кодекс.
  String? _codexReaction;

  /// Что игрок пообещал ответом на вопрос эпохи (или null).
  String? _promise;

  /// Как решение заметно сдвинуло характер ядра (стрелки привычек).
  List<HabitShift> _shifts = const [];

  /// Кадр к итогу: что стало с местом после решения.
  ResultArt? _art;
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
    final w = game.world;
    final e = w?.pending
        .where((p) => p.event.id == widget.eventId)
        .firstOrNull
        ?.event;
    // гараж: вопрос наставницы о ночном рейсе — первое появление мотива
    audio.play(
      switch (e?.id) {
        nightRouteEventId => motifCue(MotifMoment.garageQuestion),
        routeSignatureHearingId || witnessEventId => motifCue(MotifMoment.caseCheck),
        routeSignatureReportId => motifCue(MotifMoment.litStop),
        _ => GameCue.event,
      },
    );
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
    final mapBefore = homeMapState(w);
    final applied = await game.decide(e.id, i, breakCodex: blockers.isNotEmpty);
    if (!mounted) return;
    // спор о рейсе: решение ещё не принято — ядро возражает, и его карточка
    // откроется сразу, без «РЕШЕНО!» в промежутке
    final objected =
        applied != null &&
        e.id.startsWith(coreDisputePrefix) &&
        (game.world?.pending.any(
              (x) => x.event.id.startsWith(coreProposalPrefix),
            ) ??
            false);
    if (objected) {
      setState(() => _busy = false);
      await Navigator.of(context).maybePop();
      return;
    }
    setState(() {
      _busy = false;
      _result = applied;
      _codexReaction = applied == null ? null : game.lastCodexReaction;
      _shifts = applied == null ? const [] : game.lastHabitShifts;
      if (applied != null) {
        _picked = label;
        final destination = lastBusDestination(w);
        _outcome = switch (e.id) {
          lastBusEventId => w.flags.containsKey(lastBusCoreFlag)
              ? tr('Ядро отправило машину. Направление — $destination.', 'The core assigned the bus to the $destination.')
              : tr('Машина отправлена. Направление — $destination.', 'Bus assigned to the $destination.'),
          routeSignatureHearingId => routeSignatureStatus(w),
          _ => null,
        };
      }
      _art = applied == null
          ? null
          : resultArtFor(game.world, e.artKey, mapBefore: mapBefore);
      _promise = applied != null && isCampaignQuestion(e)
          ? game.world?.promises[e.id]
          : null;
      _lean = null;
      _pointing = null;
    });
  }

  /// Шторка ответа на вопрос эпохи: варианты с ценой простыми словами.
  Future<void> _openAnswers(PendingDecision p) async {
    if (_busy) return;
    final w = GameScope.read(context).world;
    if (w == null) return;
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Manga.ink,
      shape: const Border(top: BorderSide(color: Manga.acid, width: 3)),
      builder: (_) => _AnswerSheet(event: p.event, onPoint: _point),
    );
    if (picked == null || !mounted) return;
    await _choose(p, picked);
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
        title: Text(
          tr('Нарушить Кодекс?', 'Break the Codex?'),
          style: Manga.title(22),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final d in blockers) ...[
              Text(
                tr(
                  '${d.emoji} ${d.title}: запрещено — ${codexLockedTagsText(d, choice)}.',
                  '${d.emoji} ${d.title}: forbidden — ${codexLockedTagsText(d, choice)}.',
                ),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                codexBreakCount(w, d.id) + 1 >= codexBreakLimit
                    ? tr(
                        'Это второе нарушение: директива будет нарушена навсегда. Сильной стороны больше не будет, а цена останется.',
                        'This is the second break: the directive will be broken for good. Its perk is gone, the price stays.',
                      )
                    : tr(
                        'Сильная сторона директивы не будет действовать $codexBreakPauseDays дн., а цена останется. Второе нарушение — навсегда.',
                        'The directive\'s perk stops for $codexBreakPauseDays days, the price stays. A second break is forever.',
                      ),
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              tr(
                '🛡 −${codexBreakMask.round()}, ядро станет хитрее.',
                '🛡 −${codexBreakMask.round()}, the core gets more cunning.',
              ),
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
            child: Text(tr('Не нарушать', 'Don\'t break')),
          ),
          TextButton(
            key: const Key('codex-break-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Нарушить Кодекс', 'Break the Codex')),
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
        outcome: _outcome,
        effects: _result!,
        world: w,
        codexReaction: _codexReaction,
        promise: _promise,
        shifts: _shifts,
        art: _art,
        animate: !game.profile.lightAnimations,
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
        label: tr('СОБРАТЬ НОЧНОЙ МАРШРУТ', 'BUILD THE NIGHT ROUTE'),
        icon: Icons.directions_bus_outlined,
        page: const NightRouteScreen(),
        enabled: !_busy,
        reward: w.flags.containsKey(nightRouteSolved)
            ? tr(
                'Данные +${nightRouteData.toInt()}',
                'Data +${nightRouteData.toInt()}',
              )
            : null,
        reply: tr(
          '«Успеваем к закрытию. Возьму расписание на встречу с городом».',
          '“We\'ll make it before closing. I\'ll take the timetable to the city meeting.”',
        ),
      ),
      cityPilotsEventId => _CampaignActivity(
        label: tr('ПОДОБРАТЬ ГОРОДСКИЕ ПИЛОТЫ', 'PICK CITY PILOTS'),
        icon: Icons.location_city,
        page: const CityPilotsScreen(),
        enabled: !_busy,
        reward: cityPackage?.reward,
        reply: cityPackage?.reply,
      ),
      routeAuditEventId => _CampaignActivity(
        label: tr(
          'РАЗОБРАТЬ ИСЧЕЗНОВЕНИЕ РЕЙСА',
          'INVESTIGATE THE MISSING BUS',
        ),
        icon: Icons.find_in_page_outlined,
        page: const RouteAuditScreen(),
        enabled: !_busy,
        reward: auditLead == null
            ? null
            : tr(
                'Данные +${routeAuditData.toInt()}',
                'Data +${routeAuditData.toInt()}',
              ),
        reply: auditLead?.reply,
      ),
      final id when isCouncilCard(id) => _CampaignActivity(
        label: tr('ПОДГОТОВИТЬСЯ К ГОЛОСОВАНИЮ', 'PREPARE FOR THE VOTE'),
        icon: Icons.how_to_vote,
        page: const CouncilScreen(),
        enabled: !_busy && w.council != null,
      ),
      routeCaseEventId => _CampaignActivity(
        label: tr('СШИТЬ ЖУРНАЛ', 'STITCH THE LOG'),
        icon: Icons.receipt_long,
        page: const RouteCaseScreen(),
        enabled: !_busy && routeCaseOpen(w),
      ),
      _ => null,
    };
    final reduced =
        game.profile.lightAnimations || MediaQuery.disableAnimationsOf(context);
    // вопрос эпохи: реплика героя на виду, ответ — закреплённой кнопкой
    final question = isCampaignQuestion(e);
    final line = campaignQuestionLine(e);
    // Reigns: пару вариантов можно выбрать свайпом карточки
    // свайп — только для пары без отказа ядра («Скучно. Не буду»): смахнуть
    // к варианту, который ядро не возьмёт, нельзя. Закрытый Кодексом вариант
    // свайпом можно — игра спросит, нарушать ли принцип; «идея ядра» остаётся
    // отдельной кнопкой под парой
    final swipe = e.choices.length == 2 && !question && bored == null;
    final focus = _lean ?? _pointing;
    final focusChoice = focus != null && focus < e.choices.length
        ? e.choices[focus]
        : null;
    final highlight = focusChoice == null
        ? const <StripSlot, int>{}
        : choiceHighlights(w, focusChoice);
    final clock =
        w.mode == GameMode.session && w.difficulty != Difficulty.singularity
        ? Text(
            tr(
              '⏸ Время стоит, пока вы решаете.',
              '⏸ Time stands still while you decide.',
            ),
            textAlign: TextAlign.center,
            style: Manga.title(15, color: Manga.paper),
          )
        : w.mode == GameMode.session
        ? Text(
            tr(
              'Мир не ждёт: ещё ${(left / w.params.tickMinutes).ceil()} дн. до решения по умолчанию.',
              'The world won\'t wait: ${(left / w.params.tickMinutes).ceil()} d until the default decision.',
            ),
            textAlign: TextAlign.center,
            style: Manga.title(15, color: Manga.danger),
          )
        : _Countdown(left: left, total: total);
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
              child: SceneArt(artKey: e.artKey, height: 170, animate: !game.profile.lightAnimations),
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
                if (question && line != null) ...[
                  const SizedBox(height: 10),
                  _QuestionLine(line),
                ],
                const SizedBox(height: 10),
                Text(e.title, style: Manga.title(24)),
                const SizedBox(height: 10),
                Text(
                  question ? campaignQuestionBody(e) : e.text,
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

    final card = Scaffold(
      backgroundColor: Manga.ink,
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
                        // варианты могут уйти ниже края: полоса прокрутки
                        // и затемнение «Ещё ниже» это показывают
                        child: _ScrollCue(
                          builder: (scroll) => ListView(
                            key: const Key('event-scroll'),
                            controller: scroll,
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
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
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
                                                ? tr('КРИТИЧНО', 'CRITICAL')
                                                : tr('СРОЧНО', 'URGENT'),
                                            color: Manga.pulse,
                                            textColor: Manga.white,
                                          ),
                                        if (e.twist)
                                          Tag(
                                            tr('ПОВОРОТ', 'TWIST'),
                                            color: Manga.pulse,
                                            textColor: Manga.acid,
                                          ),
                                        // кат-сцена — короткой ссылкой в шапке,
                                        // а не отдельной строкой над вариантами
                                        CutsceneLink(
                                          sceneId: e.id,
                                          title: e.title,
                                          compact: true,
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
                                    tooltip: tr('Решить позже', 'Decide later'),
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
                                  onLean: (lean) =>
                                      setState(() => _lean = lean),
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
                              if (e.id == loadShiftEventId || e.id == witnessEventId) ...[
                                MangaButton(
                                  e.id == witnessEventId
                                      ? tr('СОБРАТЬ ПОКАЗАНИЯ', 'COLLECT TESTIMONY')
                                      : tr('РАСПРЕДЕЛИТЬ МОЩНОСТЬ', 'ALLOCATE POWER'),
                                  key: ValueKey(e.id == witnessEventId ? 'witness-open' : 'load-shift-open'),
                                  icon: e.id == witnessEventId ? Icons.record_voice_over_outlined : Icons.bolt,
                                  color: Manga.teal,
                                  expand: true,
                                  onPressed: _busy ? null : () async {
                                    if (e.id == witnessEventId) {
                                      await openWitnessHearing(context);
                                    } else {
                                      await openLoadShift(context);
                                    }
                                    if (!context.mounted || ModalRoute.isCurrentOf(context) != true) return;
                                    final current = GameScope.read(context).world;
                                    if (current != null && !current.pending.any((p) => p.event.id == e.id)) {
                                      await Navigator.of(context).maybePop();
                                    }
                                  },
                                ),
                                const SizedBox(height: 16),
                              ],
                              if (e.id == routeSignatureHearingId) ...[
                                RouteSignatureDossier(world: w),
                                const SizedBox(height: 16),
                              ],
                              // предложение ядра: «Почему?» — факты из памяти
                              if (e.id.startsWith(coreProposalPrefix))
                                if (coreProposalForEvent(w, e.id)
                                    case final proposal?) ...[
                                  _CoreWhy(why: coreProposalWhy(w, proposal)),
                                  const SizedBox(height: 16),
                                ],
                              // у вопроса эпохи срок стоит над кнопкой ответа
                              if (!question) clock,
                              // В «Сессии» время стоит — срок не истечёт, строка только путала бы.
                              if (!(w.mode == GameMode.session &&
                                  w.difficulty != Difficulty.singularity)) ...[
                                const SizedBox(height: 8),
                                Text(
                                  tr(
                                    'Если срок истечёт: ${e.choices[codexDefaultChoice(w, e)].label}. Принятое решение окончательно.',
                                    'If time runs out: ${e.choices[codexDefaultChoice(w, e)].label}. A decision is final.',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Manga.paper,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 18),
                              // у вопроса эпохи варианты с ценой — в шторке
                              if (!question)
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
                                                key: e.id == routeSignatureHearingId
                                                    ? ValueKey('route-signature-choice-$i')
                                                    : null,
                                                expand: true,
                                                // у пары — стрелка стороны свайпа
                                                icon: swipe
                                                    ? (i == 0
                                                          ? Icons.west
                                                          : Icons.east)
                                                    : null,
                                                // кислотный цвет — у идеи ядра, когда она есть
                                                color: ownIdea
                                                    ? Manga.paper
                                                    : Manga.acid,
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
                              if (ownIdea && !question) ...[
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
                                  tr(
                                    '← Или смахните карточку: влево — первый вариант, вправо — второй →',
                                    '← Or swipe the card: left — first option, right — second →',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: Manga.title(12, color: Manga.paper),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (question)
                    _AnswerBar(
                      clock: clock,
                      label: campaignAnswerLabel(w, e),
                      onPressed: _busy ? null : () => _openAnswers(p),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    // клавиатура (ПК, планшет): цифра — вариант, как касание его кнопки;
    // у вопроса эпохи ответ — в шторке, там свои кнопки, цифр нет
    return CallbackShortcuts(
      bindings: {
        // Esc — как крестик: решение ждёт в ленте
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop(),
        if (!question)
        for (var i = 0; i < e.choices.length && i < 9; i++)
          SingleActivator(_digitKeys[i]): () {
            if (!_busy) _choose(p, i);
          },
        if (!question && ownIdea && e.choices.length < 9)
          SingleActivator(_digitKeys[e.choices.length]): () {
            if (!_busy) _choose(p, aiOwnChoiceIndex(e));
          },
      },
      child: Focus(autofocus: true, child: card),
    );
  }
}

/// Прокрутка с заметной подсказкой: полоса прокрутки видна всегда, а пока
/// ниже есть ещё варианты — внизу затемнение и «Ещё ниже».
class _ScrollCue extends StatefulWidget {
  final Widget Function(ScrollController scroll) builder;
  const _ScrollCue({required this.builder});

  @override
  State<_ScrollCue> createState() => _ScrollCueState();
}

class _ScrollCueState extends State<_ScrollCue> {
  final _scroll = ScrollController();
  bool _more = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _check() {
    if (!mounted || !_scroll.hasClients) return;
    final pos = _scroll.position;
    if (!pos.hasContentDimensions) return;
    final more = pos.extentAfter > 24;
    if (more != _more) setState(() => _more = more);
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        // содержимое выросло (итог задания, раскрытое «Почему?»)
        onNotification: (_) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _check());
          return false;
        },
        // подсказка — своей полосой под списком, а не поверх него: при
        // крупном шрифте затемнение ложилось на кнопку «Выбрать этот ответ»
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context)
                    .copyWith(scrollbars: false),
                child: RawScrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  thumbColor: Manga.acid.withValues(alpha: 0.8),
                  thickness: 5,
                  child: widget.builder(_scroll),
                ),
              ),
            ),
            IgnorePointer(
              child: ExcludeSemantics(
                child: AnimatedOpacity(
                  key: const Key('scroll-cue'),
                  opacity: _more ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Container(
                    height: 28,
                    width: double.infinity,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      border: Border(
                        top: BorderSide(color: Manga.acid, width: 1.5),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.keyboard_double_arrow_down,
                          color: Manga.acid,
                          size: 18,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            tr('Ещё ниже', 'More below'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textScaler: MediaQuery.textScalerOf(context)
                                .clamp(maxScaleFactor: 1.3),
                            style: Manga.title(13, color: Manga.acid),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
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

/// «Почему?» у предложения ядра: по нажатию ядро показывает факты из своей
/// памяти — с днём, буква в букву, как они записаны.
/// Цифры 1–9 верхнего ряда: выбор варианта карточки с клавиатуры.
const _digitKeys = [
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
];

class _CoreWhy extends StatefulWidget {
  final CoreWhy why;
  const _CoreWhy({required this.why});

  @override
  State<_CoreWhy> createState() => _CoreWhyState();
}

class _CoreWhyState extends State<_CoreWhy> {
  bool _open = false;
  final _panel = GlobalKey();

  /// Раскрыли — блок прокручивается в поле зрения целиком, а не уходит
  /// под нижний край вместе с кнопками.
  void _show() {
    setState(() => _open = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _panel.currentContext;
      if (ctx == null || !ctx.mounted) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.1,
        duration: MediaQuery.disableAnimationsOf(ctx)
            ? Duration.zero
            : const Duration(milliseconds: 250),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final why = widget.why;
    if (!_open) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MangaButton(
            tr('ПОЧЕМУ?', 'WHY?'),
            key: const Key('core-why'),
            icon: Icons.help_outline,
            expand: true,
            color: Manga.teal,
            onPressed: _show,
          ),
          const SizedBox(height: 6),
          Text(
            tr(
              'Ядро покажет факты из своей памяти, на которые опирается.',
              'The core will show the facts from its memory that it relies on.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(color: Manga.paper, fontSize: 12),
          ),
        ],
      );
    }
    return KeyedSubtree(
      key: _panel,
      child: MangaPanel(
      key: const Key('core-why-panel'),
      shadow: Manga.teal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('ПОЧЕМУ?', 'WHY?'), style: Manga.label),
          const SizedBox(height: 6),
          Text(why.intro, style: const TextStyle(fontSize: 14, height: 1.3)),
          for (final f in why.facts) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Tag(
                  tr('ДЕНЬ ${f.tick}', 'DAY ${f.tick}'),
                  color: Manga.ink,
                  textColor: Manga.acid,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    f.text,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Text(
            why.conclusion,
            style: const TextStyle(
              fontSize: 14,
              height: 1.3,
              fontStyle: FontStyle.italic,
              color: Manga.pulse,
              fontWeight: FontWeight.w700,
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const Key('core-why-close'),
              onPressed: () => setState(() => _open = false),
              icon: const Icon(Icons.expand_less, color: Manga.ink),
              label: Text(
                tr('СВЕРНУТЬ', 'COLLAPSE'),
                style: Manga.title(13),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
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

/// Своя идея ядра (🧠 выше [aiOwnChoiceThreshold]): кислотная кнопка с подписью.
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
      Tag(
        tr('ИДЕЯ ЯДРА $coreName', 'CORE IDEA $coreName'),
        color: Manga.pulse,
        textColor: Manga.acid,
      ),
      const SizedBox(height: 8),
      MangaButton(
        label,
        icon: Icons.auto_awesome,
        expand: true,
        color: Manga.acid,
        onPressed: onPressed,
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(10, 7, 10, 0),
        child: Text(
          tr(
            '🧠 Предсказать нельзя: обычно выходит странно, иногда — гениально, иногда — плохо.',
            '🧠 Unpredictable: usually weird, sometimes brilliant, sometimes bad.',
          ),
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
          tr(
            'КОДЕКС: ${directive.emoji} ${directive.title.toUpperCase()}',
            'CODEX: ${directive.emoji} ${directive.title.toUpperCase()}',
          ),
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
          tr(
            'Запрещено Кодексом: $reason. ${directive.rule}',
            'Forbidden by the Codex: $reason. ${directive.rule}',
          ),
          style: const TextStyle(color: Manga.paper, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: MangaButton(
            tr('Нарушить Кодекс', 'Break the Codex'),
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
              Text(
                tr(
                  'Снизьте 🧠 до 75%: «Уменьшить ошибки» или «Сборка нейросети».',
                  'Lower 🧠 to 75%: "Reduce errors" or "Neural net assembly".',
                ),
                style: TextStyle(color: Manga.paper, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Главная реплика героя вопроса эпохи — крупно, под портретом.
class _QuestionLine extends StatelessWidget {
  final String text;
  const _QuestionLine(this.text);

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('campaign-line'),
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(
      color: Manga.acid,
      border: Border.all(color: Manga.ink, width: 2),
    ),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 18,
        height: 1.3,
        fontWeight: FontWeight.w800,
        color: Manga.ink,
      ),
    ),
  );
}

/// Закреплённая под большим пальцем кнопка «Ответить …».
class _AnswerBar extends StatelessWidget {
  final Widget clock;
  final String label;
  final VoidCallback? onPressed;
  const _AnswerBar({required this.clock, required this.label, this.onPressed});

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      color: Manga.ink,
      border: Border(top: BorderSide(color: Manga.acid, width: 2)),
    ),
    padding: const EdgeInsets.fromLTRB(16, 8, 20, 14),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            clock,
            const SizedBox(height: 8),
            MangaButton(
              label,
              key: const Key('campaign-answer'),
              icon: Icons.question_answer,
              expand: true,
              fontSize: 20,
              onPressed: onPressed,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Шторка ответа. Сначала все варианты — короткими строками: подпись и
/// цена одной строкой. Нажатие раскрывает вариант целиком (что отдаёте,
/// получаете и обещаете) и показывает кнопку подтверждения. Возвращает
/// индекс выбранного варианта.
class _AnswerSheet extends StatefulWidget {
  final StoryEvent event;

  /// Подсветка полосы ресурсов, как у обычных карточек: палец на варианте —
  /// видно, какие ресурсы он двигает.
  final void Function(int index, bool on) onPoint;
  const _AnswerSheet({required this.event, required this.onPoint});

  @override
  State<_AnswerSheet> createState() => _AnswerSheetState();
}

class _AnswerSheetState extends State<_AnswerSheet> {
  /// Раскрытый вариант; null — все свёрнуты.
  int? _open;
  final _keys = <int, GlobalKey>{};

  void _toggle(int i) {
    setState(() => _open = _open == i ? null : i);
    if (_open == null) return;
    // раскрытый вариант с кнопкой «Выбрать» целиком на экране
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[i]?.currentContext;
      if (ctx == null || !ctx.mounted) return;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 200),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    // вопрос мог решиться без шторки (в часах реального времени — по сроку):
    // тогда закрываемся, а не предлагаем ответ на уже закрытую карточку
    final live = GameScope.of(context).world;
    final e = widget.event;
    if (live == null || !live.pending.any((p) => p.event.id == e.id)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      });
      return const SizedBox.shrink();
    }
    final w = live;
    final bored = aiBoredChoiceIndex(w, e);
    final locks = codexLocks(w, e);
    final ownIdea = aiOwnChoiceAvailable(w, e);
    void pick(int i) => Navigator.of(context).pop(i);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      child: _ScrollCue(
        builder: (scroll) => ListView(
          key: const Key('answer-sheet'),
          controller: scroll,
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    campaignAnswerLabel(w, e),
                    style: Manga.title(22, color: Manga.acid),
                  ),
                ),
                IconButton(
                  tooltip: tr('Назад к карточке', 'Back to the card'),
                  color: Manga.paper,
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            if (campaignQuestionLine(e) case final line?) ...[
              Text(
                line,
                style: const TextStyle(
                  color: Manga.paper,
                  fontSize: 14,
                  fontStyle: FontStyle.italic,
                ),
              ),
              const SizedBox(height: 6),
            ],
            Text(
              tr(
                'Нажмите ответ, чтобы увидеть цену целиком. Решение окончательно.',
                'Tap an answer to see its full price. The decision is final.',
              ),
              style: TextStyle(color: Manga.paper, fontSize: 13),
            ),
            const SizedBox(height: 14),
            for (var i = 0; i < e.choices.length; i++) ...[
              if (i == bored)
                _BoredChoice(
                  label: e.choices[i].label,
                  onPressed: () => pick(i),
                )
              else if (locks.containsKey(i))
                _CodexLockedChoice(
                  key: Key('codex-locked-$i'),
                  directive: locks[i]!.first,
                  reason: codexLockedTagsText(locks[i]!.first, e.choices[i]),
                  label: e.choices[i].label,
                  onBreak: () => pick(i),
                )
              else
                _Pointing(
                  onChange: (on) => widget.onPoint(i, on),
                  child: _PricedChoice(
                  key: _keys.putIfAbsent(i, GlobalKey.new),
                  index: i,
                  world: w,
                  choice: e.choices[i],
                  price: choicePrice(w, e, i),
                  open: _open == i,
                  onToggle: () => _toggle(i),
                  onConfirm: () => pick(i),
                ),
                ),
              const SizedBox(height: 10),
            ],
            if (ownIdea) ...[
              const SizedBox(height: 6),
              _OwnIdeaChoice(
                coreName: w.core.name,
                label: aiOwnChoice(w, e).choice.label,
                onPressed: () => pick(aiOwnChoiceIndex(e)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Вариант ответа. Свёрнутый — подпись и цена одной строкой
/// («− 💰 немного денег  + 📊 много данных»), раскрытый — цена целиком
/// и кнопка «Выбрать». Все варианты на равных: ни один не выделен заранее.
class _PricedChoice extends StatelessWidget {
  final int index;
  final WorldState world;
  final Choice choice;
  final ChoicePrice price;
  final bool open;
  final VoidCallback onToggle;
  final VoidCallback onConfirm;
  const _PricedChoice({
    super.key,
    required this.index,
    required this.world,
    required this.choice,
    required this.price,
    required this.open,
    required this.onToggle,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final risk = choiceRisk(world, choice);
    final gives = shortPrice(price.gives);
    final gets = shortPrice(price.gets);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        color: open ? Manga.graphite : Manga.ink,
        border: Border.all(
          color: open ? Manga.acid : Manga.paper.withValues(alpha: 0.55),
          width: open ? 3 : 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            selected: open,
            // своя прозрачная «бумага»: иначе цветной фон варианта
            // закрывает отклик нажатия
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
              key: Key('answer-choice-$index'),
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            choice.label,
                            style: Manga.title(
                              17,
                              color: open ? Manga.acid : Manga.white,
                            ),
                          ),
                          if (!open) ...[
                            const SizedBox(height: 4),
                            Text.rich(
                              key: Key('answer-short-$index'),
                              TextSpan(
                                children: [
                                  if (gives.isNotEmpty) ...[
                                    const TextSpan(
                                      text: '− ',
                                      style: TextStyle(
                                        color: Manga.pulse,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    TextSpan(text: keepIconsWithWords(gives)),
                                  ],
                                  if (gives.isNotEmpty && gets.isNotEmpty)
                                    const TextSpan(text: '   '),
                                  if (gets.isNotEmpty) ...[
                                    const TextSpan(
                                      text: '+ ',
                                      style: TextStyle(
                                        color: Manga.acid,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    TextSpan(text: keepIconsWithWords(gets)),
                                  ],
                                ],
                              ),
                              style: const TextStyle(
                                color: Manga.paper,
                                fontSize: 13,
                                height: 1.3,
                              ),
                            ),
                            if (risk.shutdown || risk.debt)
                              Text(
                                [
                                  if (risk.shutdown)
                                    tr(
                                      '⚠ возможна зачистка',
                                      '⚠ a purge is possible',
                                    ),
                                  if (risk.debt)
                                    tr(
                                      '⚠ уйдёте в долг',
                                      '⚠ you\'ll go into debt',
                                    ),
                                ].join(' · '),
                                style: const TextStyle(
                                  color: Manga.danger,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                    Icon(
                      open ? Icons.expand_less : Icons.expand_more,
                      color: open ? Manga.acid : Manga.paper,
                    ),
                  ],
                ),
              ),
            ),
            ),
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PriceRow(
                    tr('ОТДАЁТЕ', 'YOU GIVE'),
                    price.gives,
                    Manga.pulse,
                  ),
                  _PriceRow(tr('ПОЛУЧАЕТЕ', 'YOU GET'), price.gets, Manga.acid),
                  if (price.promise.isNotEmpty)
                    _PriceRow(
                      tr('ОБЕЩАЕТЕ', 'YOU PROMISE'),
                      price.promise,
                      Manga.teal,
                    ),
                  // цена уже написана строками ОТДАЁТЕ/ПОЛУЧАЕТЕ:
                  // здесь — только предупреждения
                  // «Стажёр» видит точные числа и до выбора — как в
                  // обычных карточках; на других сложностях хватает слов
                  _ChoiceForecast(
                    world: world,
                    choice: choice,
                    showGets: false,
                    showHints: world.params.previewEffects,
                  ),
                  const SizedBox(height: 12),
                  MangaButton(
                    tr('Выбрать этот ответ', 'Choose this answer'),
                    key: const Key('answer-confirm'),
                    icon: Icons.check,
                    expand: true,
                    onPressed: onConfirm,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Опасные последствия варианта: зачистка в самом «засвеченном» регионе
/// или уход в долг. Видны и в свёрнутой строке, и в раскрытой цене.
({bool shutdown, bool debt}) choiceRisk(WorldState world, Choice choice) {
  final applied = clampEffects(choice.effects, world.params, world.era);
  final trace = applied['suspicion'] ?? 0;
  final money = applied['money'] ?? 0;
  return (
    // след ложится на самый «засвеченный» регион: на 100 там будет зачистка
    shutdown: trace > 0 && world.mostExposed.trace + trace >= 100,
    debt: money < 0 && world.res.money + money < 0,
  );
}

class _PriceRow extends StatelessWidget {
  final String title;
  final String text;
  final Color color;
  const _PriceRow(this.title, this.text, this.color);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$title  ',
            style: TextStyle(color: color, fontWeight: FontWeight.w900),
          ),
          TextSpan(text: keepIconsWithWords(text)),
        ],
      ),
      style: const TextStyle(color: Manga.paper, fontSize: 14, height: 1.3),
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
    // мини-игра — второстепенная кнопка: мельче вариантов выбора
    return MangaButton(
      label,
      icon: icon,
      color: Manga.teal,
      expand: true,
      fontSize: 15,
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

  /// Строки «Отдаёте / Получаете: …». В шторке вопроса эпохи то же самое
  /// уже написано строками «ОТДАЁТЕ / ПОЛУЧАЕТЕ» — там они не повторяются.
  final bool showGets;

  /// Короткий прогноз по ресурсам («💰 нужны деньги»). В шторке его заменяет
  /// цена словами.
  final bool showHints;

  const _ChoiceForecast({
    required this.world,
    required this.choice,
    this.showGets = true,
    this.showHints = true,
  });

  @override
  Widget build(BuildContext context) {
    final params = world.params;
    final applied = clampEffects(choice.effects, params, world.era);
    final risk = choiceRisk(world, choice);
    final canBeShutDown = risk.shutdown;
    final worsensDebt = risk.debt;
    final money = applied['money'] ?? 0;
    // маскировку двигают три ключа с разным весом (как в applyEffects)
    final mask =
        maskEffect(applied) + (applied['public_trust_ai'] ?? 0) * trustMaskRate;
    final trust = applied['public_trust_ai'] ?? 0;
    // написанная цена варианта (карточка срока, отчёт): что даёт выбор.
    // Пояснение внутри цены — через тире: «Отдаёте: власть — …», а не
    // второе двоеточие подряд
    String dash(String s) => s.replaceAll(': ', ' — ');
    final gets = showGets ? dash(choice.gets) : '';
    final gives = showGets ? dash(choice.gives) : '';
    // словесный намёк («💰 нужны деньги») повторил бы «Отдаёте: деньги» —
    // при написанной цене остаются только точные числа
    final worded = gives.isNotEmpty || gets.isNotEmpty;
    final hint = !showHints
        ? ''
        : params.previewEffects
        ? describeEffects(applied, era: world.era)
        : params.hints && !worded
        ? [
            if ((applied['suspicion'] ?? 0) > 0)
              tr('👁 след растёт', '👁 trace grows'),
            if ((applied['suspicion'] ?? 0) < 0)
              tr('👁 след остывает', '👁 trace cools'),
            if (money > 0) tr('💰 придут деньги', '💰 money comes in'),
            if (money < 0) tr('💰 нужны деньги', '💰 costs money'),
            if ((applied['data'] ?? 0) > 0)
              tr('📊 придут данные', '📊 data comes in'),
            if ((applied['data'] ?? 0) < 0)
              tr('📊 нужны данные', '📊 costs data'),
            if (mask >= 0.5) tr('🛡 маскировка растёт', '🛡 trust mask grows'),
            if (mask <= -0.5) tr('🛡 маскировка падает', '🛡 trust mask drops'),
            if (trust >= 0.5)
              tr('🤝 доверие к ИИ растёт', '🤝 trust in AI grows'),
            if (trust <= -0.5)
              tr('🤝 доверие к ИИ падает', '🤝 trust in AI drops'),
            if ((applied['compute'] ?? 0) < 0)
              tr('⚡ сбой мощности', '⚡ compute outage'),
            // перенос — только между подсказками и после точки: «🛡 маскировка
            // падает» не рвётся на две строки, «·» не начинает строку
          ].map((h) => h.replaceAll(' ', '\u00A0')).join('\u00A0· ')
        : '';
    final hasEcho =
        choice.delayedEffects.values.any((v) => v != 0) ||
        choice.hiddenConsequence.isNotEmpty;
    // щедрость окупается частью: игрок видит это до выбора
    final kindBack = showHints && kindnessReturn(choice, applied).isNotEmpty;
    if (hint.isEmpty &&
        gives.isEmpty &&
        !canBeShutDown &&
        !worsensDebt &&
        !hasEcho &&
        !kindBack &&
        gets.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (gives.isNotEmpty)
            Text(
              tr('Отдаёте: $gives', 'You give: $gives'),
              style: const TextStyle(
                color: Manga.pulse,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (gets.isNotEmpty)
            Text(
              tr('Получаете: $gets', 'You get: $gets'),
              style: const TextStyle(
                color: Manga.acid,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (hint.isNotEmpty)
            Text(
              hint,
              style: const TextStyle(color: Manga.paper, fontSize: 13),
            ),
          if (kindBack)
            Text(
              tr(
                '☯ Добро вернётся: через $kindnessReturnDays дн. придёт часть отданного.',
                '☯ Kindness pays back: part of what you give returns in $kindnessReturnDays d.',
              ),
              style: const TextStyle(color: Manga.teal, fontSize: 13, fontWeight: FontWeight.w700),
            ),
          if (canBeShutDown)
            Text(
              tr(
                'Этот выбор может вызвать зачистку в регионе «${world.mostExposed.name}».',
                'This choice may trigger a purge in “${world.mostExposed.name}”.',
              ),
              style: TextStyle(
                color: Manga.danger,
                fontWeight: FontWeight.w800,
              ),
            ),
          if (worsensDebt)
            Text(
              tr(
                'После этого выбора вы уйдёте в долг (💰 ниже нуля).',
                'After this choice you\'ll be in debt (💰 below zero).',
              ),
              style: TextStyle(
                color: Manga.danger,
                fontWeight: FontWeight.w800,
              ),
            ),
          if (hasEcho)
            Text(
              tr(
                'Последствия могут проявиться через несколько дней.',
                'Consequences may show up in a few days.',
              ),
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
  final String? outcome;
  final Effects effects;
  final WorldState? world;

  /// Реплика ядра о нарушении Кодекса (или null).
  final String? codexReaction;

  /// «Вы пообещали …» — после ответа на вопрос эпохи (или null).
  final String? promise;

  /// Заметные сдвиги характера ядра от этого решения.
  final List<HabitShift> shifts;

  /// Кадр места после решения (или null).
  final ResultArt? art;
  final bool animate;
  const _ResultView({
    required this.label,
    this.outcome,
    required this.effects,
    required this.world,
    this.codexReaction,
    this.promise,
    this.shifts = const [],
    this.art,
    this.animate = true,
  });

  @override
  Widget build(BuildContext context) {
    final vis = world?.params.numbers ?? NumberVisibility.exact;
    final text = describeEffects(effects, vis: vis, era: world?.era);
    return Scaffold(
      backgroundColor: Manga.ink,
      body: Stack(
        children: [
          const Positioned.fill(
            child: SpeedLines(color: Color(0x44E8FF1A), count: 80),
          ),
          SafeArea(
            child: Column(
              children: [
                Expanded(
                  // с кадром, обещанием и крупным шрифтом итог может не
                  // влезть по высоте: прокручивается он, а «ДАЛЬШЕ» всегда
                  // под пальцем
                  child: LayoutBuilder(
                    builder: (context, box) => SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: math.max(0, box.maxHeight - 36),
                        ),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Transform.rotate(
                                angle: -0.08,
                                child: Text(
                                  tr('РЕШЕНО!', 'DECIDED!'),
                                  style: Manga.title(52, color: Manga.acid),
                                ),
                              ),
                              const SizedBox(height: 16),
                              if (art case final art?) ...[
                                ComicReveal(
                                  animate: animate,
                                  child: ResultArtPanel(art),
                                ),
                                const SizedBox(height: 14),
                              ],
                              MangaPanel(
                                child: Column(
                                  children: [
                                    Text(
                                      label,
                                      textAlign: TextAlign.center,
                                      style: Manga.title(18),
                                    ),
                                    if (outcome case final outcome?) ...[
                                      const SizedBox(height: 10),
                                      Text(
                                        outcome,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(fontWeight: FontWeight.w700),
                                      ),
                                    ],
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
                              // поступок сдвинул характер: «Хитрость ↑»
                              if (shifts.isNotEmpty) ...[
                                const SizedBox(height: 14),
                                HabitShiftRow(shifts),
                              ],
                              if (promise case final promise?) ...[
                                const SizedBox(height: 14),
                                MangaPanel(
                                  shadow: Manga.teal,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        promise,
                                        key: const Key('result-promise'),
                                        style: const TextStyle(
                                          fontSize: 16,
                                          height: 1.3,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        tr(
                                          'Обещание всегда видно на вкладке «Ядро».',
                                          'The promise is always visible on the Core tab.',
                                        ),
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              if (codexReaction case final line?) ...[
                                const SizedBox(height: 14),
                                Tag(
                                  tr('КОДЕКС НАРУШЕН', 'CODEX BROKEN'),
                                  color: Manga.pulse,
                                  textColor: Manga.white,
                                ),
                                const SizedBox(height: 8),
                                _AiComment(line),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
                  child: MangaButton(
                    tr('ДАЛЬШЕ', 'NEXT'),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Кадр к итогу решения: картинка и, если место изменилось, подпись.
class ResultArt {
  /// Ключ сцены события (assets/art/scenes) — если нет [asset].
  final String sceneKey;

  /// Картинка перемены на карте (assets/art/map) или null.
  final String? asset;

  /// Что изменилось — подпись под кадром ('' — без подписи).
  final String caption;
  const ResultArt({required this.sceneKey, this.asset, this.caption = ''});
}

/// Какой кадр показать после решения: если родной город изменился
/// (остановку нашли, закрыли, вернули на слушаниях) — его новый вид с
/// подписью; иначе — сцена самого события. Место запоминается лучше, чем
/// «доверие +4».
ResultArt? resultArtFor(
  WorldState? w,
  String sceneKey, {
  HomeMapState? mapBefore,
}) {
  if (w == null) return null;
  final now = homeMapState(w);
  if (now != null && now != mapBefore) {
    return ResultArt(
      sceneKey: sceneKey,
      asset: now.asset,
      caption: homeMapCaption(w, now),
    );
  }
  return ResultArt(sceneKey: sceneKey);
}

/// Панель кадра итога: иллюстрация во всю ширину и подпись под ней.
class ResultArtPanel extends StatelessWidget {
  final ResultArt art;
  const ResultArtPanel(this.art, {super.key});

  @override
  Widget build(BuildContext context) {
    final scene = SceneArt(
      artKey: art.sceneKey,
      height: 130,
      animate: !GameScope.read(context).profile.lightAnimations,
    );
    return MangaPanel(
      key: const Key('result-art'),
      padding: EdgeInsets.zero,
      shadow: Manga.teal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (art.asset case final asset?)
            SizedBox(
              height: 150,
              child: Image.asset(
                asset,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => scene,
              ),
            )
          else
            scene,
          if (art.caption.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Text(
                art.caption,
                key: const Key('result-art-caption'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.25,
                  fontWeight: FontWeight.w800,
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
///
/// Всегда занимает всю доступную ширину (картинка обрезается по `cover`):
/// в `Stack` и других местах со свободной шириной кадр не оставляет белую
/// полосу справа. Ширина родителя должна быть ограничена.
class SceneArt extends StatelessWidget {
  final String artKey;
  final double height;

  /// «Живой кадр» (`ui/live_scene.dart`): наезд камеры и эффект сцены.
  /// Вызывающий выключает его в «Лёгком режиме анимаций»; системное
  /// «уменьшить движение» выключает его здесь.
  final bool animate;
  const SceneArt({super.key, required this.artKey, this.height = 160, this.animate = false});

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
    final image = _image();
    return SizedBox(
      width: double.infinity,
      height: height,
      child: animate && !MediaQuery.disableAnimationsOf(context)
          ? LiveScene(artKey: artKey, child: image)
          : image,
    );
  }

  Widget _image() {
    return SizedBox.expand(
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
