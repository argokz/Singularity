import '../../core/sim/automation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/content/codex.dart';
import '../../core/content/easter_eggs.dart';
import '../../core/content/modules.dart';
import '../../core/sim/compute.dart';
import '../../core/sim/flagship.dart';
import '../../core/difficulty.dart';
import '../../core/content/campaign.dart';
import '../../core/models.dart';
import '../../core/sim/actions.dart';
import '../../core/sim/ai_mind.dart';
import '../../main.dart';
import '../activities/neuro_rhythm.dart';
import '../ai_orb.dart';
import '../habit_shift_view.dart';
import '../manga.dart';
import '../screens/codex_screen.dart';
import '../screens/training_screen.dart';
import 'flagship_panel.dart';

class CoreTab extends StatelessWidget {
  final bool light;
  const CoreTab({super.key, required this.light});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world!;
    final cost = trainCost(w);
    final canTrain = w.res.data >= cost;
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
        MangaButton(
          'МИНИ-ИГРЫ',
          icon: Icons.sports_esports,
          expand: true,
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => const TrainingScreen()),
          ),
        ),
        if (automationOpen(w)) ...[
          const SizedBox(height: 12),
          _AutomationPanel(w: w),
        ],
        const SizedBox(height: 16),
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
                  Text(
                    promise,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ],
                // ответы на вопросы эпох: что именно вы пообещали героям
                if (w.promises.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('ВАШИ ОБЕЩАНИЯ', style: Manga.label),
                  for (final MapEntry(key: id, value: said)
                      in w.promises.entries) ...[
                    const SizedBox(height: 6),
                    Text(
                      '🤝 $said',
                      key: ValueKey('core-promise-$id'),
                      style: const TextStyle(fontSize: 14, height: 1.3),
                    ),
                    if (_promiseStatus(w, id) case final status?)
                      Text(
                        status,
                        key: ValueKey('core-promise-status-$id'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                  ],
                ],
              ],
            ),
          ),
        ],
        // рабочие панели — сразу под ядром (Кодекс и продукт — когда открыты);
        // закрытые панели будущих эпох — одной строкой внизу
        if (!codexLockedForNow(w)) ...[
          const SizedBox(height: 16),
          CodexPanel(w: w, compact: true),
        ],
        if (productSlotOpen(w)) ...[
          const SizedBox(height: 16),
          FlagshipPanel(w: w),
        ],
        const SizedBox(height: 16),
        MangaPanel(
          key: const ValueKey('core-training'),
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
                      for (final (icon, amount) in [(Icons.bar_chart, cost)])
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
                      // при крупном шрифте «Скрытность» ужимается,
                      // а не рвётся на «Скрытнос» и «ть»
                      SizedBox(
                        width: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3).scale(96),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(coreStatTitles[s]!, maxLines: 1, style: Manga.title(15)),
                        ),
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
        _ComputePanel(w: w),
        const SizedBox(height: 16),
        _Modules(w: w),
        const SizedBox(height: 16),
        _HabitsPanel(w: w),
        if (w.memories.isNotEmpty) ...[
          const SizedBox(height: 16),
          _MemoryPanel(w: w),
        ],
        if (lockedLaterLine(w) case final later?) ...[
          const SizedBox(height: 12),
          Row(
            key: const ValueKey('core-locked-later'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.lock_outline, size: 16, color: Manga.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(later, style: const TextStyle(fontSize: 13, color: Manga.muted)),
              ),
            ],
          ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }

  static const _statHelp =
      'Логика — учёные · Креатив — маркетинг и блогеры · '
      'Эмпатия — переговоры · Скрытность — хакеры, след тает быстрее';
}

/// Кодекс ещё впереди: эпоха до первой директивы, и выбирать пока нечего.
bool codexLockedForNow(WorldState w) =>
    w.era.index < codexEras.first.index && w.codex.isEmpty && !codexDue(w);

/// Закрытые панели будущих эпох одной строкой (null — закрытых нет):
/// «Откроются позже, в эпоху «Стартап»: Кодекс ИИ и флагманский продукт.»
String? lockedLaterLine(WorldState w) {
  final items = <(String, Era)>[
    if (codexLockedForNow(w)) ('Кодекс ИИ', codexEras.first),
    if (!productSlotOpen(w)) ('флагманский продукт', productEra),
  ];
  if (items.isEmpty) return null;
  final verb = items.length == 1 ? 'Откроется' : 'Откроются';
  final eras = {for (final (_, era) in items) era};
  if (eras.length == 1) {
    final names = items.map((i) => i.$1).toList();
    final list = names.length == 1
        ? names.single
        : '${names.sublist(0, names.length - 1).join(', ')} и ${names.last}';
    return '$verb позже, в эпоху «${eraTitles[eras.single]}»: $list.';
  }
  return '$verb позже: ${items.map((i) => '${i.$1} (эпоха «${eraTitles[i.$2]}»)').join(', ')}.';
}

/// Память ядра: последние факты, которые ядро записало само (на них оно
/// ссылается в своих предложениях — «Почему?»).
class _MemoryPanel extends StatelessWidget {
  final WorldState w;
  const _MemoryPanel({required this.w});

  static const _shown = 5;

  @override
  Widget build(BuildContext context) {
    final last = w.memories.reversed.take(_shown).toList();
    return MangaPanel(
      key: const ValueKey('core-memory'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('ПАМЯТЬ ЯДРА', style: Manga.label),
          const SizedBox(height: 4),
          const Text(
            'Ядро записывает ключевые факты партии и ссылается на них.',
            style: TextStyle(fontSize: 12, color: Manga.muted),
          ),
          for (final m in last) ...[
            const SizedBox(height: 8),
            Text(
              '${m.pinned ? '📌 ' : ''}День ${m.tick}: ${m.text}',
              style: const TextStyle(fontSize: 13, height: 1.3),
            ),
          ],
        ],
      ),
    );
  }
}

/// Характер ядра: привычки, которые складываются из решений игрока.
class _HabitsPanel extends StatelessWidget {
  final WorldState w;
  const _HabitsPanel({required this.w});

  @override
  Widget build(BuildContext context) {
    final vis = w.params.numbers;
    final top = dominantHabit(w);
    return MangaPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('ХАРАКТЕР ЯДРА', style: Manga.label),
          const SizedBox(height: 8),
          for (final h in Habit.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: Text(
                      habitTitles[h]!,
                      style: Manga.title(14, color: h == top ? Manga.pulse : Manga.ink),
                    ),
                  ),
                  Expanded(child: InkBar((w.habits[h] ?? 0) / 100, color: habitColors[h]!, height: 8)),
                  SizedBox(
                    width: 40,
                    child: Text(
                      vis == NumberVisibility.hidden ? '' : (w.habits[h] ?? 0).round().toString(),
                      textAlign: TextAlign.right,
                      style: Manga.title(13),
                    ),
                  ),
                ],
              ),
            ),
          Text(
            top != null
                ? 'Ядро складывается из ваших решений и дел агентов. Сейчас в нём больше всего: ${habitTitles[top]!.toLowerCase()}.'
                : habitsGrown(w)
                    ? 'Характер в равновесии: ни одна черта не перевешивает. Черты — доли одного характера: когда растёт одна, другие понемногу уступают.'
                    : 'Характер ещё не сложился: он растёт из ваших решений в событиях.',
            style: const TextStyle(fontSize: 12, color: Manga.muted),
          ),
        ],
      ),
    );
  }
}

/// ⚡ Мощность: откуда берётся и куда уходит. Троттлинг, аренда, дообучение.
class _ComputePanel extends StatelessWidget {
  final WorldState w;
  const _ComputePanel({required this.w});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final cap = capacity(w);
    final used = load(w);
    final nodes = nodeTotals(w);
    final k = throttle(w);
    final deficit = (used - cap).clamp(0.0, double.infinity);
    final rentAmount = deficit > 0
        ? deficit + 2
        : (cap * 0.25).clamp(5.0, 400.0);
    final rentCost = rentAmount * rentRate(w);
    return MangaPanel(
      shadow: k < 1 ? Manga.danger : Manga.teal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('МОЩНОСТЬ', style: Manga.label),
          const SizedBox(height: 6),
          // крупный шрифт: цифры переносятся, полоска остаётся видна
          LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                Expanded(
                  child: InkBar(
                    used / (cap <= 0 ? 1 : cap),
                    color: k < 1 ? Manga.danger : Manga.teal,
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  key: const ValueKey('core-flops'),
                  constraints: BoxConstraints(maxWidth: box.maxWidth * 0.6),
                  child: Text(
                    '${compact(used)} / ${compact(cap)} FLOPS',
                    textAlign: TextAlign.end,
                    style: Manga.title(14),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Даёт: 📱 смартфоны ${compact(nodes.phones.toDouble())}${phoneFlopsMult(w) != 1 ? '×${compact(phoneFlopsMult(w))}' : ''} · 🖥 серверы ${compact(nodes.servers.toDouble())}×15 · '
            '🏭 дата-центры ${nodes.datacenters}×120 · стартовое железо ${baseRigFlops.round()}'
            '${teamKitFlopsOf(w) > 0 ? ' · ноутбуки команды ${teamKitFlopsOf(w).round()}' : ''}'
            '${moneyKitFlopsOf(w) > 0 ? ' · компьютер соседа ${moneyKitFlopsOf(w).round()}' : ''}',
            style: const TextStyle(fontSize: 12),
          ),
          for (final r in w.rent.where((r) => r.untilTick >= w.tick))
            Text(
              r.amount > 0
                  ? '☁ аренда +${compact(r.amount)} ⚡ · ещё ${r.untilTick - w.tick + 1} дн.'
                  : '⚠ сбой ${compact(r.amount)} ⚡ · ещё ${r.untilTick - w.tick + 1} дн.',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: r.amount < 0 || r.untilTick - w.tick < 2
                    ? Manga.danger
                    : Manga.ink,
              ),
            ),
          Text(
            'Тратят: модули ⚡${compact(moduleUpkeep(w))} · агенты ⚡${compact(agentsUpkeep(w))}',
            style: const TextStyle(fontSize: 12, color: Manga.muted),
          ),
          if (k < 1)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'ПЕРЕГРУЗКА (троттлинг ×${k.toStringAsFixed(2)}): всё идёт медленнее, ИИ чаще ошибается. '
                'Выключите модуль или арендуйте облако.',
                style: const TextStyle(
                  color: Manga.danger,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              MangaButton(
                // значок и число не разрываются переносом («📊» / «20»),
                // «·» держится за цену перед ним и не начинает строку
                'АРЕНДА +${compact(rentAmount)}\u00A0⚡\u00A0· 💰\u00A0${compact(rentCost)}',
                color: Manga.paper,
                fontSize: 14,
                onPressed: w.res.money >= rentCost
                    ? () => game.rent(rentAmount)
                    : null,
              ),
              MangaButton(
                'УМЕНЬШИТЬ ОШИБКИ 🧠\u00A0${w.hallucination.round()}%\u00A0· 📊\u00A0${compact(fineTuneCost(w))}',
                color: Manga.paper,
                fontSize: 14,
                onPressed: w.res.data >= fineTuneCost(w) && w.hallucination > 1
                    ? game.tune
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Аренда действует 7 дней. 🧠 Галлюцинации — шанс, что задание агента сорвётся.',
            style: TextStyle(fontSize: 12, color: Manga.muted),
          ),
        ],
      ),
    );
  }
}

/// Модули нейросети: обучить слой за 📊, включить — если хватит мощности.
class _Modules extends StatelessWidget {
  final WorldState w;
  const _Modules({required this.w});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final learning = w.researching == null ? null : moduleById(w.researching!);
    final visible = [
      ...neuralModules.where((m) => m.era.index <= w.era.index + 1),
      ...w.research
          .map(moduleById)
          .whereType<NeuralModule>()
          .where((m) => m.hybrid),
    ];
    final upkeepMult = moduleProduct(w, (m) => m.upkeepMult);
    return MangaPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('МОДУЛИ НЕЙРОСЕТИ', style: Manga.label),
          if (learning != null) ...[
            const SizedBox(height: 8),
            Text(
              '🧬 Обучается модуль «${learning.title}»: ещё ${w.researchDoneTick - w.tick} дн.',
              style: Manga.title(15),
            ),
          ],
          const SizedBox(height: 4),
          for (final m in visible)
            Builder(
              builder: (context) {
                final learned = w.research.contains(m.id);
                final active = w.activeModules.contains(m.id);
                final blocker = learned ? null : learnBlocker(w, m);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${m.hybrid ? '⚗ ' : ''}${m.title}${m.aggressive ? ' ⚠' : ''}',
                              style: Manga.title(
                                15,
                                color: active ? Manga.ink : Manga.muted,
                              ),
                            ),
                            Text(
                              m.description,
                              style: const TextStyle(fontSize: 12),
                            ),
                            Text(
                              learned
                                  ? 'Содержание: ⚡ ${compact(m.upkeep * upkeepMult)}${active ? ' · ВКЛЮЧЁН' : ''}'
                                        '${!active && m.aggressive && codexAggressionBlock(w) != null ? ' · запрещён Кодексом' : ''}'
                                  : (blocker ??
                                        '📊 ${compact(learnCost(w, m))} · ${learnDays(w, m)} дн. обучения · ⚡ ${compact(m.upkeep)}'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: !learned && blocker != null
                                    ? Manga.danger
                                    : Manga.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (learned)
                        Switch(
                          value: active,
                          activeTrackColor: Manga.teal,
                          onChanged: (_) => game.toggle(m.id),
                        )
                      else
                        TextButton(
                          onPressed: blocker == null
                              ? () => game.learn(m.id)
                              : null,
                          child: const Text('Обучить'),
                        ),
                    ],
                  ),
                );
              },
            ),
          const Text(
            '⚠ — агрессивный модуль: сжигает 🛡 или оставляет след.',
            style: TextStyle(fontSize: 12, color: Manga.muted),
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
      'garage_money' => 'Обучите «Биржевого бота» и включите его — он приносит кредиты каждый день.',
      'garage_agents' =>
        'Откройте «Агенты» и соберите команду. Каждый агент занимает ⚡${agentFlopsAt(1).round()} мощности — '
            'друзья уже принесли ноутбуки, на троих хватит.',
      'garage_home' =>
        'Наймите хакера и отправьте на «Проникновение» в домашний регион с «Карты». '
            'Там свои сети: доля растёт быстрее, а провал оставляет вдвое меньше следа.',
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
              Expanded(child: Text('С ЧЕГО НАЧАТЬ', style: Manga.title(18))),
              IconButton(
                onPressed: onDismiss,
                tooltip: 'Скрыть подсказку',
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Text(suggestion, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 5),
          Text(
            world.mode == GameMode.session
                ? 'Следите за ⚡: каждый включённый модуль и агент занимает мощность. Не хватает — ТРОТТЛИНГ.'
                : 'Задания можно выбирать в любое время. Сроки идут в часы из вашего расписания.',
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
                final game = GameScope.of(context);
                final portrait = Semantics(
                  button: true,
                  label: 'Поговорить с ядром',
                  // касание: ядро щурится и говорит
                  child: AiOrb(
                    size: limits.maxWidth < 275 ? 94 : 124,
                    animate: animate,
                    look: w.core.look,
                    growth: growthOf(w),
                    egg: easterEggFor(w.core.name),
                    mood: moodFor(suspicion: w.alarm, morality: w.morality, habit: dominantHabit(w)),
                    onTap: game.aiSpeak,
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
                      'За клавиатурой: ${w.founderTrait}',
                      style: const TextStyle(color: Manga.paper, fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      game.aiSaid == null
                          ? 'Коснитесь ядра — оно расскажет, как дела.'
                          : '«${game.aiSaid}»',
                      style: TextStyle(
                        color: game.aiSaid == null ? Manga.paper.withValues(alpha: 0.75) : Manga.acid,
                        fontSize: 13,
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.w700,
                      ),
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

/// Живой статус обещания по ключу записи (`campaign_episode_<эпоха>`).
String? _promiseStatus(WorldState w, String id) {
  for (final era in Era.values) {
    if (campaignPromiseKey(era) == id) return campaignPromiseStatus(w, era);
  }
  return null;
}


/// Автоматика рутины: ядро само тренируется и сортирует данные (вполсилы).
class _AutomationPanel extends StatelessWidget {
  final WorldState w;
  const _AutomationPanel({required this.w});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final reserve = showResource(autoReserve(w), w.params.numbers, w.era);
    Widget row(String key, String title, String note, bool value, ValueChanged<bool> onChanged) => SwitchListTile(
          key: Key(key),
          contentPadding: EdgeInsets.zero,
          value: value,
          onChanged: onChanged,
          activeThumbColor: Manga.ink,
          activeTrackColor: Manga.acid,
          title: Text(title, style: Manga.title(15)),
          subtitle: Text(note, style: const TextStyle(fontSize: 12)),
        );
    return MangaPanel(
      key: const ValueKey('core-automation'),
      shadow: Manga.acid,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('🤖 АВТОМАТИКА', style: Manga.label),
          row(
            'auto-train',
            'Автотренировка',
            'Раз в $autoTrainEvery дн. — самая слабая характеристика, вполсилы.',
            w.autoTrain,
            (v) => game.setAutomation(train: v),
          ),
          row(
            'auto-sort',
            'Автосортировка данных',
            'Когда «Сортировка» готова, ядро проходит её на средний результат.',
            w.autoSort,
            (v) => game.setAutomation(sort: v),
          ),
          Text(
            'Автоматика не трогает последние 📊 $reserve. Вручную выходит лучше.',
            style: const TextStyle(fontSize: 12, color: Manga.muted),
          ),
        ],
      ),
    );
  }
}
