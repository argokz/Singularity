import 'package:material_ui/material_ui.dart';

import '../../core/content/world_content.dart';
import '../../core/difficulty.dart';
import '../../core/content/campaign.dart';
import '../../core/models.dart';
import '../../core/sim/actions.dart';
import '../../main.dart';
import '../../core/activities/activities.dart';
import '../activities/data_sort.dart';
import '../activities/hack.dart';
import '../activities/neuro_rhythm.dart';
import '../activities/turing.dart';
import '../ai_orb.dart';
import '../manga.dart';

class CoreTab extends StatelessWidget {
  final bool light;
  const CoreTab({super.key, required this.light});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world!;
    final cost = trainCost(w);
    final canTrain = w.res.compute >= cost.compute && w.res.data >= cost.data;
    final vis = w.params.numbers;

    Future<void> train(CoreStat s) async {
      final q = await Navigator.of(context).push<double>(
        MaterialPageRoute(
          builder: (_) => NeuroRhythmScreen(statTitle: coreStatTitles[s]!),
        ),
      );
      if (q != null) await game.train(s, q);
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (w.era == Era.garage && !game.profile.firstShiftDismissed) ...[
          _FirstShift(world: w, onDismiss: game.dismissFirstShift),
          const SizedBox(height: 16),
        ],
        _CorePortrait(
          w: w,
          animate: !light && !MediaQuery.disableAnimationsOf(context),
        ),
        if (campaignBrief(w) case final brief?) ...[
          const SizedBox(height: 14),
          MangaPanel(
            shadow: Manga.pulse,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(brief, style: const TextStyle(fontSize: 14)),
                for (final promise in campaignPromises(w)) ...[
                  const SizedBox(height: 8),
                  Text(promise, style: const TextStyle(fontWeight: FontWeight.w800)),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        MangaPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Text('ТРЕНИРОВКА ЯДРА', style: Manga.label),
                  Wrap(
                    spacing: 10,
                    children: [
                      for (final (icon, amount) in [
                        (Icons.bolt, cost.compute),
                        (Icons.bar_chart, cost.data),
                      ])
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(icon, size: 15),
                            Text(
                              showResource(amount, vis, w.era),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              for (final s in CoreStat.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 96,
                        child: Text(coreStatTitles[s]!, style: Manga.title(15)),
                      ),
                      Expanded(child: InkBar(w.core[s] / 100)),
                      SizedBox(
                        width: 40,
                        child: Text(
                          vis == NumberVisibility.hidden
                              ? ''
                              : w.core[s].round().toString(),
                          textAlign: TextAlign.right,
                          style: Manga.title(14),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        tooltip: 'Тренировать: ${coreStatTitles[s]}',
                        style: IconButton.styleFrom(
                          backgroundColor: Manga.acid,
                          foregroundColor: Manga.ink,
                          shape: const RoundedRectangleBorder(
                            side: BorderSide(color: Manga.ink, width: 2),
                          ),
                        ),
                        onPressed: canTrain ? () => train(s) : null,
                        icon: const Icon(Icons.fitness_center, size: 20),
                      ),
                    ],
                  ),
                ),
              Text(
                _statHelp,
                style: const TextStyle(fontSize: 12, color: Manga.muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _Activities(w: w),
        const SizedBox(height: 16),
        MangaPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('ПОДРАБОТКА', style: Manga.label),
              const SizedBox(height: 4),
              Text(
                'Продать вычисления: 1 ⚡ = ${sellRate(w).toStringAsFixed(2)} 💰. Немного привлекает внимание.',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final share in [0.25, 0.5])
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: MangaButton(
                        '${(share * 100).round()}% ⚡',
                        color: Manga.paper,
                        fontSize: 15,
                        onPressed: w.res.compute >= 4
                            ? () => game.sell(w.res.compute * share)
                            : null,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _Research(w: w),
        if (game.toast != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              game.toast!,
              style: const TextStyle(
                color: Manga.danger,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        const SizedBox(height: 24),
      ],
    );
  }

  static const _statHelp =
      'Логика — вычисления и учёные · Креатив — маркетинг и блогеры · '
      'Эмпатия — переговоры · Скрытность — хакеры и снижение подозрения';
}

class _Research extends StatelessWidget {
  final WorldState w;
  const _Research({required this.w});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final current = w.researching == null ? null : techById(w.researching!);
    final visible = techs.where((t) => t.era.index <= w.era.index + 1).toList();
    return MangaPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('ИССЛЕДОВАНИЯ', style: Manga.label),
          if (current != null) ...[
            const SizedBox(height: 8),
            Text(
              '🔬 ${current.title}: готово через ${w.researchDoneTick - w.tick} тик.',
              style: Manga.title(15),
            ),
          ],
          const SizedBox(height: 8),
          for (final t in visible)
            Builder(
              builder: (context) {
                final done = w.research.contains(t.id);
                final blocker = researchBlocker(w, t);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${done ? '✅ ' : ''}${t.title}',
                              style: Manga.title(15),
                            ),
                            Text(
                              t.description,
                              style: const TextStyle(fontSize: 12),
                            ),
                            if (!done)
                              Text(
                                blocker ??
                                    '⚡ ${compact(t.costCompute)}  📊 ${compact(t.costData)}  ⏳ ${t.ticks}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Manga.muted,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (!done)
                        TextButton(
                          onPressed: blocker == null
                              ? () => game.research(t.id)
                              : null,
                          child: const Text('Изучить'),
                        ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _FirstShift extends StatelessWidget {
  final WorldState world;
  final VoidCallback onDismiss;

  const _FirstShift({required this.world, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final suggestion = switch (world.goal.templateId) {
      'garage_money' => 'В «Подработке» можно обменять вычисления на кредиты.',
      'garage_agents' => 'Откройте «Агенты» и соберите команду.',
      'garage_home' =>
        'Создайте агента и отправьте его в домашний регион с «Карты».',
      _ => 'Попробуйте тренировку ядра. Каждая характеристика помогает в своих заданиях.',
    };
    return MangaPanel(
      color: Manga.acid,
      shadow: Manga.pulse,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('ПЕРВАЯ СМЕНА', style: Manga.title(18))),
              IconButton(
                onPressed: onDismiss,
                tooltip: 'Скрыть подсказку',
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Text(suggestion, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 5),
          const Text(
            'Задания можно выбирать в любое время. Сроки идут в часы из вашего расписания.',
          ),
        ],
      ),
    );
  }
}

class _CorePortrait extends StatelessWidget {
  final WorldState w;
  final bool animate;

  const _CorePortrait({required this.w, required this.animate});

  static const _scene = {
    Era.garage: 'scene_garage',
    Era.startup: 'scene_office',
    Era.corporation: 'scene_datacenter',
    Era.singularity: 'scene_singularity',
  };


  @override
  Widget build(BuildContext context) {
    return MangaPanel(
      color: Manga.graphite,
      shadow: Manga.pulse,
      padding: EdgeInsets.zero,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned.fill(
            child: ComicReveal(
              key: ValueKey(w.era),
              animate: animate,
              child: Image.asset(
                'assets/art/scenes/${_scene[w.era]}.webp',
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                color: Manga.ink.withValues(alpha: 0.72),
                colorBlendMode: BlendMode.srcATop,
              ),
            ),
          ),
          const Positioned.fill(
            child: ClipRect(
              child: Halftone(
                color: Color(0x55E8FF1A),
                step: 13,
                maxDot: 3,
                from: Alignment.topRight,
              ),
            ),
          ),
          Positioned(
            top: -35,
            bottom: -35,
            right: -10,
            width: 100,
            child: Transform(
              transform: Matrix4.skewX(-0.26),
              child: const ColoredBox(color: Manga.pulse),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            child: LayoutBuilder(
              builder: (context, limits) {
                final portrait = AiOrb(
                  size: limits.maxWidth < 275 ? 94 : 124,
                  animate: animate,
                  mood: moodFor(
                    suspicion: w.res.suspicion,
                    morality: w.morality,
                  ),
                );
                final details = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      w.core.name,
                      style: Manga.title(29, color: Manga.paper),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      w.startCity,
                      style: Manga.title(15, color: Manga.acid),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Основатель: ${w.founderTrait}',
                      style: const TextStyle(color: Manga.paper, fontSize: 12),
                    ),
                  ],
                );
                if (limits.maxWidth < 220) {
                  return Column(children: [portrait, details]);
                }
                return Row(
                  children: [
                    Expanded(child: details),
                    portrait,
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Activities extends StatelessWidget {
  final WorldState w;
  const _Activities({required this.w});

  static const _icons = {
    Activity.dataSort: Icons.swipe,
    Activity.hack: Icons.lan,
    Activity.turing: Icons.record_voice_over,
  };

  Widget _screen(Activity a) => switch (a) {
    Activity.dataSort => const DataSortScreen(),
    Activity.hack => const HackScreen(),
    Activity.turing => const TuringScreen(),
  };

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    return MangaPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('АКТИВНОСТИ', style: Manga.label),
          const SizedBox(height: 4),
          const Text(
            'Стоимость списывается при старте. Сбежать посреди игры — значит проиграть её.',
            style: TextStyle(fontSize: 12, color: Manga.muted),
          ),
          for (final a in Activity.values)
            Builder(
              builder: (context) {
                final info = activityInfos[a]!;
                final blocker = activityBlocker(w, a);
                return Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(
                    children: [
                      Icon(_icons[a], size: 28),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(info.title, style: Manga.title(16)),
                            Text(
                              info.description,
                              style: const TextStyle(fontSize: 12),
                            ),
                            Text(
                              blocker ??
                                  '⚡ ${compact(activityCost(w, a))} · перезарядка ${info.cooldownTicks} тик.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: blocker == null
                                    ? Manga.muted
                                    : Manga.danger,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      MangaButton(
                        'ИГРАТЬ',
                        fontSize: 14,
                        onPressed: blocker != null
                            ? null
                            : () async {
                                if (!await game.beginActivityRun(a)) return;
                                if (!context.mounted) return;
                                await Navigator.of(context).push(
                                  MaterialPageRoute(builder: (_) => _screen(a)),
                                );
                              },
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
