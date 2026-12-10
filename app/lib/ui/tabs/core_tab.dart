import '../../core/l10n.dart';
import '../../core/content/world_content.dart' show founderLabel;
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
import '../../core/sim/core_character.dart';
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
          tr('МИНИ-ИГРЫ', 'MINI-GAMES'),
          icon: Icons.sports_esports,
          expand: true,
          onPressed: () async {
            final resume = game.pauseForMenu();
            await Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const TrainingScreen()),
            );
            resume();
          },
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
                  Text(tr('ВАШИ ОБЕЩАНИЯ', 'YOUR PROMISES'), style: Manga.label),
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
                  Text(tr('ТРЕНИРОВКА ЯДРА', 'CORE TRAINING'), style: Manga.label),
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
                        tooltip: tr('Тренировать: ${coreStatTitles[s]}', 'Train: ${coreStatTitles[s]}'),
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

  static String get _statHelp =>
      tr('Логика — учёные · Креатив — маркетинг и блогеры · Эмпатия — переговоры · Скрытность — хакеры, след тает быстрее', 'Logic — scientists · Creativity — marketing and bloggers · Empathy — negotiations · Stealth — hackers, trace fades faster');
}

/// Кодекс ещё впереди: эпоха до первой директивы, и выбирать пока нечего.
bool codexLockedForNow(WorldState w) =>
    w.era.index < codexEras.first.index && w.codex.isEmpty && !codexDue(w);

/// Закрытые панели будущих эпох одной строкой (null — закрытых нет):
/// «Откроются позже, в эпоху «Стартап»: Кодекс ИИ и флагманский продукт.»
String? lockedLaterLine(WorldState w) {
  final items = <(String, Era)>[
    if (codexLockedForNow(w)) (tr('Кодекс ИИ', 'AI Codex'), codexEras.first),
    if (!productSlotOpen(w)) (tr('флагманский продукт', 'flagship product'), productEra),
  ];
  if (items.isEmpty) return null;
  final verb = items.length == 1 ? tr('Откроется', 'Unlocks') : tr('Откроются', 'Unlock');
  final eras = {for (final (_, era) in items) era};
  if (eras.length == 1) {
    final names = items.map((i) => i.$1).toList();
    final list = names.length == 1
        ? names.single
        : '${names.sublist(0, names.length - 1).join(', ')}${tr(' и ', ' and ')}${names.last}';
    return tr('$verb позже, в эпоху «${eraTitles[eras.single]}»: $list.',
        '$verb later, in the ${eraTitles[eras.single]} era: $list.');
  }
  final parts = items
      .map((i) => tr('${i.$1} (эпоха «${eraTitles[i.$2]}»)', '${i.$1} (${eraTitles[i.$2]} era)'))
      .join(', ');
  return tr('$verb позже: $parts.', '$verb later: $parts.');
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
          Text(tr('ПАМЯТЬ ЯДРА', 'CORE MEMORY'), style: Manga.label),
          const SizedBox(height: 4),
          Text(
            tr('Ядро записывает ключевые факты партии и ссылается на них.', 'The core records the key facts of the run and refers to them.'),
            style: TextStyle(fontSize: 12, color: Manga.muted),
          ),
          for (final m in last) ...[
            const SizedBox(height: 8),
            Text(
              '${m.pinned ? '📌 ' : ''}${tr('День ${m.tick}', 'Day ${m.tick}')}: ${m.text}',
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
          Text(tr('ХАРАКТЕР ЯДРА', 'CORE CHARACTER'), style: Manga.label),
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
                ? tr('Ядро складывается из ваших решений и дел агентов. Сейчас в нём больше всего: ${habitTitles[top]!.toLowerCase()}.', 'The core is shaped by your decisions and your agents\' deeds. Right now it leans most toward: ${habitTitles[top]!.toLowerCase()}.')
                : habitsGrown(w)
                    ? tr('Характер в равновесии: ни одна черта не перевешивает. Черты — доли одного характера: когда растёт одна, другие понемногу уступают.', 'Character in balance: no trait outweighs the rest. Traits are shares of one character: when one grows, the others give way a little.')
                    : tr('Характер ещё не сложился: он растёт из ваших решений в событиях.', 'The character has not formed yet: it grows from your choices in events.'),
            style: const TextStyle(fontSize: 12, color: Manga.muted),
          ),
          if (top != null) ...[
            const SizedBox(height: 6),
            Text(
              activePerk(w) == top
                  ? tr('Эффект характера: ${characterPerk(top)}', 'Character effect: ${characterPerk(top)}')
                  : tr(
                      'Когда «${habitTitles[top]!.toLowerCase()}» дорастёт до ${characterPerkMin.round()}, '
                          'появится эффект: ${characterPerk(top)}',
                      'Once "${habitTitles[top]!.toLowerCase()}" reaches ${characterPerkMin.round()}, '
                          'an effect appears: ${characterPerk(top)}'),
              key: const Key('character-perk'),
              style: TextStyle(
                  fontSize: 12, color: activePerk(w) == top ? Manga.ink : Manga.muted),
            ),
          ],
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
          Text(tr('МОЩНОСТЬ', 'COMPUTE'), style: Manga.label),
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
            '${tr('Даёт: 📱 смартфоны', 'Gives: 📱 phones')} ${compact(nodes.phones.toDouble())}${phoneFlopsMult(w) != 1 ? '×${compact(phoneFlopsMult(w))}' : ''} · '
            '${tr('🖥 серверы', '🖥 servers')} ${compact(nodes.servers.toDouble())}×15 · '
            '${tr('🏭 дата-центры', '🏭 data centers')} ${nodes.datacenters}×120 · '
            '${tr('стартовое железо', 'starter hardware')} ${baseRigFlops.round()}'
            '${teamKitFlopsOf(w) > 0 ? tr(' · ноутбуки команды ${teamKitFlopsOf(w).round()}', ' · team laptops ${teamKitFlopsOf(w).round()}') : ''}'
            '${moneyKitFlopsOf(w) > 0 ? tr(' · компьютер соседа ${moneyKitFlopsOf(w).round()}', " · neighbor's computer ${moneyKitFlopsOf(w).round()}") : ''}',
            style: const TextStyle(fontSize: 12),
          ),
          for (final r in w.rent.where((r) => r.untilTick >= w.tick))
            Text(
              r.amount > 0
                  ? tr('☁ аренда +${compact(r.amount)} ⚡ · ещё ${r.untilTick - w.tick + 1} дн.', '☁ rent +${compact(r.amount)} ⚡ · ${r.untilTick - w.tick + 1} d left')
                  : tr('⚠ сбой ${compact(r.amount)} ⚡ · ещё ${r.untilTick - w.tick + 1} дн.', '⚠ outage ${compact(r.amount)} ⚡ · ${r.untilTick - w.tick + 1} d left'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: r.amount < 0 || r.untilTick - w.tick < 2
                    ? Manga.danger
                    : Manga.ink,
              ),
            ),
          Text(
            tr('Тратят: модули ⚡${compact(moduleUpkeep(w))} · агенты ⚡${compact(agentsUpkeep(w))}', 'Used by: modules ⚡${compact(moduleUpkeep(w))} · agents ⚡${compact(agentsUpkeep(w))}'),
            style: const TextStyle(fontSize: 12, color: Manga.muted),
          ),
          if (k < 1)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tr('ПЕРЕГРУЗКА (троттлинг ×${k.toStringAsFixed(2)}): всё идёт медленнее, ИИ чаще ошибается. Выключите модуль или арендуйте облако.', 'OVERLOAD (throttling ×${k.toStringAsFixed(2)}): everything runs slower, the AI makes more mistakes. Turn off a module or rent cloud.'),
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
                tr('АРЕНДА +${compact(rentAmount)}\u00A0⚡\u00A0· 💰\u00A0${compact(rentCost)}', 'RENT +${compact(rentAmount)}\u00A0⚡\u00A0· 💰\u00A0${compact(rentCost)}'),
                color: Manga.paper,
                fontSize: 14,
                onPressed: w.res.money >= rentCost
                    ? () => game.rent(rentAmount)
                    : null,
              ),
              MangaButton(
                tr('УМЕНЬШИТЬ ОШИБКИ 🧠\u00A0${w.hallucination.round()}%\u00A0· 📊\u00A0${compact(fineTuneCost(w))}', 'CUT ERRORS 🧠\u00A0${w.hallucination.round()}%\u00A0· 📊\u00A0${compact(fineTuneCost(w))}'),
                color: Manga.paper,
                fontSize: 14,
                onPressed: w.res.data >= fineTuneCost(w) && w.hallucination > 1
                    ? game.tune
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            tr('Аренда действует 7 дней. 🧠 Галлюцинации — шанс, что задание агента сорвётся.', 'Rent lasts 7 days. 🧠 Hallucinations — chance that an agent mission fails.'),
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
          Text(tr('МОДУЛИ НЕЙРОСЕТИ', 'NEURAL MODULES'), style: Manga.label),
          if (learning != null) ...[
            const SizedBox(height: 8),
            Text(
              tr('🧬 Обучается модуль «${learning.title}»: ещё ${w.researchDoneTick - w.tick} дн.', '🧬 Training module "${learning.title}": ${w.researchDoneTick - w.tick} d left'),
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
                                  ? tr('Содержание: ⚡ ${compact(m.upkeep * upkeepMult)}', 'Upkeep: ⚡ ${compact(m.upkeep * upkeepMult)}') +
                                        (active ? tr(' · ВКЛЮЧЁН', ' · ON') : '') +
                                        (!active && m.aggressive && codexAggressionBlock(w) != null
                                            ? tr(' · запрещён Кодексом', ' · banned by the Codex')
                                            : '')
                                  : (blocker ??
                                        tr('📊 ${compact(learnCost(w, m))} · ${learnDays(w, m)} дн. обучения · ⚡ ${compact(m.upkeep)}', '📊 ${compact(learnCost(w, m))} · ${learnDays(w, m)} d of training · ⚡ ${compact(m.upkeep)}')),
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
                          child: Text(tr('Обучить', 'Train')),
                        ),
                    ],
                  ),
                );
              },
            ),
          Text(
            tr('⚠ — агрессивный модуль: сжигает 🛡 или оставляет след.', '⚠ — aggressive module: burns 🛡 or leaves a trace.'),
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
      'garage_money' => tr('Обучите «Биржевого бота» и включите его — он приносит кредиты каждый день.', 'Train the "Trading Bot" and turn it on — it earns credits every day.'),
      'garage_agents' =>
        tr('Откройте «Агенты» и соберите команду. Каждый агент занимает ⚡${agentFlopsAt(1).round()} мощности — друзья уже принесли ноутбуки, на троих хватит.', 'Open "Agents" and build a team. Each agent uses ⚡${agentFlopsAt(1).round()} compute — your friends already brought laptops, enough for three.'),
      'garage_home' =>
        tr('Наймите хакера и отправьте на «Проникновение» в домашний регион с «Карты». Там свои сети: доля растёт быстрее, а провал оставляет вдвое меньше следа.', 'Hire a hacker and send them on "Infiltration" into your home region from the "Map". Your own networks are there: your share grows faster, and a failure leaves half the trace.'),
      _ => tr('Попробуйте тренировку ядра. Каждая характеристика помогает в своих заданиях.', 'Try core training. Each stat helps in its own missions.'),
    };
    return MangaPanel(
      color: Manga.acid,
      shadow: Manga.pulse,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(tr('С ЧЕГО НАЧАТЬ', 'WHERE TO START'), style: Manga.title(18))),
              IconButton(
                onPressed: onDismiss,
                tooltip: tr('Скрыть подсказку', 'Hide tip'),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Text(suggestion, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 5),
          Text(
            world.mode == GameMode.session
                ? tr('Следите за ⚡: каждый включённый модуль и агент занимает мощность. Не хватает — ТРОТТЛИНГ.', 'Watch ⚡: every active module and agent uses compute. Not enough — THROTTLING.')
                : tr('Задания можно выбирать в любое время. Сроки идут в часы из вашего расписания.', 'You can pick missions any time. Deadlines run in hours from your schedule.'),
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
                  label: tr('Поговорить с ядром', 'Talk to the core'),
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
                      tr('За клавиатурой: ${w.founderTrait}', 'At the keyboard: ${founderLabel(w.founderTrait)}'),
                      style: const TextStyle(color: Manga.paper, fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      game.aiSaid == null
                          ? tr('Коснитесь ядра — оно расскажет, как дела.', 'Tap the core — it will tell you how things are.')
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
          Text(tr('🤖 АВТОМАТИКА', '🤖 AUTOMATION'), style: Manga.label),
          row(
            'auto-train',
            tr('Автотренировка', 'Auto-training'),
            tr('Раз в $autoTrainEvery дн. — самая слабая характеристика, вполсилы.', 'Every $autoTrainEvery d — the weakest stat, at half strength.'),
            w.autoTrain,
            (v) => game.setAutomation(train: v),
          ),
          row(
            'auto-sort',
            tr('Автосортировка данных', 'Auto data sorting'),
            tr('Когда «Сортировка» готова, ядро проходит её на средний результат.', 'When "Data Sorting" is ready, the core plays it for an average result.'),
            w.autoSort,
            (v) => game.setAutomation(sort: v),
          ),
          Text(
            // без цифр (Сингулярность) словесная оценка в числовой слот не встаёт
            w.params.numbers == NumberVisibility.hidden
                ? tr('Автоматика оставляет неприкосновенный запас 📊. Вручную выходит лучше.', 'Automation leaves an untouchable 📊 reserve. Doing it by hand works better.')
                : tr('Автоматика не трогает последние 📊 $reserve. Вручную выходит лучше.', 'Automation keeps the last 📊 $reserve. Doing it by hand works better.'),
            style: const TextStyle(fontSize: 12, color: Manga.muted),
          ),
        ],
      ),
    );
  }
}
