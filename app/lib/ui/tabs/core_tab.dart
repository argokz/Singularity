import 'package:material_ui/material_ui.dart';

import '../../core/content/world_content.dart';
import '../../core/difficulty.dart';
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
      final q = await Navigator.of(context).push<double>(MaterialPageRoute(
          builder: (_) => NeuroRhythmScreen(statTitle: coreStatTitles[s]!)));
      if (q != null) await game.train(s, q);
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Center(
          child: AiOrb(
            size: 170,
            animate: !light,
            mood: moodFor(suspicion: w.res.suspicion, morality: w.morality),
          ),
        ),
        Center(child: Text(w.core.name, style: Manga.title(26))),
        Center(
          child: Text('${w.startCity} · основатель: ${w.founderTrait}',
              style: const TextStyle(color: Manga.muted, fontSize: 13)),
        ),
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
                  Text('⚡ ${showResource(cost.compute, vis, w.era)}  📊 ${showResource(cost.data, vis, w.era)}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 10),
              for (final s in CoreStat.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(children: [
                    SizedBox(width: 96, child: Text(coreStatTitles[s]!, style: Manga.title(15))),
                    Expanded(child: InkBar(w.core[s] / 100)),
                    SizedBox(
                      width: 40,
                      child: Text(vis == NumberVisibility.hidden ? '' : w.core[s].round().toString(),
                          textAlign: TextAlign.right, style: Manga.title(14)),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      tooltip: 'Тренировать: ${coreStatTitles[s]}',
                      style: IconButton.styleFrom(
                          backgroundColor: Manga.acid,
                          foregroundColor: Manga.ink,
                          shape: const RoundedRectangleBorder(
                              side: BorderSide(color: Manga.ink, width: 2))),
                      onPressed: canTrain ? () => train(s) : null,
                      icon: const Icon(Icons.fitness_center, size: 20),
                    ),
                  ]),
                ),
              Text(_statHelp, style: const TextStyle(fontSize: 12, color: Manga.muted)),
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
              Text('Продать вычисления: 1 ⚡ = ${sellRate(w).toStringAsFixed(2)} 💰. Немного привлекает внимание.',
                  style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 10),
              Row(children: [
                for (final share in [0.25, 0.5])
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: MangaButton('${(share * 100).round()}% ⚡',
                        color: Manga.paper,
                        fontSize: 15,
                        onPressed: w.res.compute >= 4 ? () => game.sell(w.res.compute * share) : null),
                  ),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _Research(w: w),
        if (game.toast != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(game.toast!, style: const TextStyle(color: Manga.danger, fontWeight: FontWeight.w800)),
          ),
        const SizedBox(height: 24),
      ],
    );
  }

  static const _statHelp =
      'Логика — доход ⚡ и учёные · Креатив — маркетинг и блогеры · '
      'Эмпатия — переговоры · Скрытность — хакеры и снижение 👁';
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
            Text('🔬 ${current.title}: готово через ${w.researchDoneTick - w.tick} тик.',
                style: Manga.title(15)),
          ],
          const SizedBox(height: 8),
          for (final t in visible)
            Builder(builder: (context) {
              final done = w.research.contains(t.id);
              final blocker = researchBlocker(w, t);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${done ? '✅ ' : ''}${t.title}', style: Manga.title(15)),
                        Text(t.description, style: const TextStyle(fontSize: 12)),
                        if (!done)
                          Text(
                              blocker ??
                                  '⚡ ${compact(t.costCompute)}  📊 ${compact(t.costData)}  ⏳ ${t.ticks}',
                              style: const TextStyle(fontSize: 12, color: Manga.muted)),
                      ],
                    ),
                  ),
                  if (!done)
                    TextButton(
                      onPressed: blocker == null ? () => game.research(t.id) : null,
                      child: const Text('Изучить'),
                    ),
                ]),
              );
            }),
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
          const Text('Стоимость списывается при старте. Сбежать посреди игры — значит проиграть её.',
              style: TextStyle(fontSize: 12, color: Manga.muted)),
          for (final a in Activity.values)
            Builder(builder: (context) {
              final info = activityInfos[a]!;
              final blocker = activityBlocker(w, a);
              return Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(children: [
                  Icon(_icons[a], size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(info.title, style: Manga.title(16)),
                        Text(info.description, style: const TextStyle(fontSize: 12)),
                        Text(blocker ?? '⚡ ${compact(activityCost(w, a))} · перезарядка ${info.cooldownTicks} тик.',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: blocker == null ? Manga.muted : Manga.danger)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  MangaButton('ИГРАТЬ',
                      fontSize: 14,
                      onPressed: blocker != null
                          ? null
                          : () async {
                              if (!await game.beginActivityRun(a)) return;
                              if (!context.mounted) return;
                              await Navigator.of(context)
                                  .push(MaterialPageRoute(builder: (_) => _screen(a)));
                            }),
                ]),
              );
            }),
        ],
      ),
    );
  }
}
