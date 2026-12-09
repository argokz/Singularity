import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../core/content/agent_portraits.dart';
import '../../core/content/world_content.dart';
import '../../core/difficulty.dart';
import '../../core/models.dart';
import '../../core/sim/actions.dart';
import '../../core/sim/missions.dart';
import '../../core/sim/partners.dart';
import '../../core/sim/rescue.dart';
import '../../main.dart';
import '../manga.dart';
import '../../core/sim/agent_dreams.dart';
import '../../core/sim/deadline_cards.dart' show ruDays;

String chanceText(double c, NumberVisibility vis) => switch (vis) {
  NumberVisibility.exact => '${(c * 100).round()}%',
  NumberVisibility.ranges => '~${((c * 10).round() * 10)}%',
  NumberVisibility.hidden => c > 0.7 ? tr('надёжно', 'safe') : (c > 0.45 ? tr('рискованно', 'risky') : tr('авантюра', 'long shot')),
};

class AgentsTab extends StatelessWidget {
  const AgentsTab({super.key});

  /// Кнопка найма. На лимите она приглушена и объясняет, почему.
  List<Widget> _hireButton(BuildContext context, WorldState w) {
    final count = '${w.activeAgents.length}/${agentLimit(w)}';
    if (w.activeAgents.length < agentLimit(w)) {
      return [
        MangaButton(
          tr('СОЗДАТЬ АГЕНТА  ($count)', 'CREATE AGENT  ($count)'),
          expand: true,
          icon: Icons.person_add_alt_1,
          onPressed: () => _hireSheet(context),
        ),
      ];
    }
    return [
      MangaButton(tr('КОМАНДА ПОЛНАЯ  ($count)', 'TEAM FULL  ($count)'), expand: true, icon: Icons.groups),
      const SizedBox(height: 6),
      Text(
        w.era == Era.singularity
            ? tr('Мест для новых агентов больше нет.', 'No more room for new agents.')
            : tr('Новые места появятся в следующей эпохе.', 'New slots open in the next era.'),
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 13, color: Manga.muted),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world!;
    // потерянные агенты не мешают списку: они в свёрнутом блоке внизу
    final agents = w.activeAgents.toList();
    final lost = w.agents.where((a) => !a.isActive).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ..._hireButton(context, w),
        const SizedBox(height: 16),
        for (final r in w.rescues) ...[
          _RescueCard(key: ValueKey('rescue_${r.agentId}'), rescue: r),
          const SizedBox(height: 14),
        ],
        if (agents.isEmpty)
          MangaPanel(
            color: Manga.graphite,
            shadow: Manga.pulse,
            child: Column(
              children: [
                LayoutBuilder(
                  builder: (context, limits) {
                    const gap = 4.0;
                    final size = ((limits.maxWidth - gap * 4) / 5).clamp(1.0, 86.0);
                    return Wrap(
                      spacing: gap,
                      children: [for (final cls in AgentClass.values) _AgentPortrait(cls: cls, size: size)],
                    );
                  },
                ),
                const SizedBox(height: 14),
                Text(
                  tr('Создайте первого агента, чтобы поручать задания.', 'Create your first agent to give out missions.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Manga.paper),
                ),
              ],
            ),
          ),
        for (final a in agents) ...[_AgentCard(key: ValueKey(a.id), a: a), const SizedBox(height: 14)],
        if (lost.isNotEmpty)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              iconColor: Manga.ink,
              collapsedIconColor: Manga.ink,
              title: Text(tr('ПОТЕРЯНЫ: ${lost.length}', 'LOST: ${lost.length}'), style: Manga.title(15, color: Manga.ink)),
              children: [
                for (final a in lost)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: _AgentPortrait(cls: agentPortraitOf(w, a), size: 40),
                    title: Text(a.name, style: Manga.title(15, color: Manga.ink)),
                    subtitle: Text(
                      a.status == AgentStatus.captured
                          ? g(a.gender, tr('пойман на задании', 'caught on a mission'), tr('поймана на задании', 'caught on a mission')) +
                                (rescueFor(w, a.id) != null ? tr(' · можно вызволить', ' · can be rescued') : '')
                          : g(a.gender, tr('перешёл к сопернику', 'defected to a rival'), tr('перешла к сопернику', 'defected to a rival')),
                      style: const TextStyle(color: Manga.muted),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _hireSheet(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Manga.paper,
    shape: const RoundedRectangleBorder(),
    builder: (_) => const _HireSheet(),
  );
}

/// Шторка найма. Своё состояние держит поле имени: шторка подписана на
/// контроллер и перестраивается, пока часы идут (и во время закрытия).
class _HireSheet extends StatefulWidget {
  const _HireSheet();

  @override
  State<_HireSheet> createState() => _HireSheetState();
}

class _HireSheetState extends State<_HireSheet> {
  final name = TextEditingController();

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Подписка на контроллер: пока шторка открыта, часы идут — цены и запреты
    // должны пересчитываться, а не застывать на момент открытия.
    final w = GameScope.of(context).world;
    if (w == null || !w.isAlive) {
      return Padding(padding: EdgeInsets.all(24), child: Text(tr('Игра окончена', 'Game over')));
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('НОВЫЙ АГЕНТ', 'NEW AGENT'), style: Manga.title(22)),
            const SizedBox(height: 10),
            TextField(
              controller: name,
              maxLength: 24,
              decoration: InputDecoration(hintText: tr('Имя (можно пусто — придумаем)', 'Name (leave empty — we\'ll make one up)')),
            ),
            for (final info in agentClasses.values)
              Builder(
                builder: (_) {
                  final blocker = hireBlocker(w, info.cls);
                  final cost = hireCost(w, info.cls);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: MangaPanel(
                      onTap: blocker == null
                          ? () async {
                              Navigator.of(context).pop();
                              await GameScope.read(context).hire(info.cls, name.text);
                            }
                          : null,
                      color: blocker == null ? Manga.white : const Color(0xFFE6E1D6),
                      child: Row(
                        children: [
                          _AgentPortrait(cls: info.cls, size: 66),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(info.title, style: Manga.title(17)),
                                Text(info.description, style: const TextStyle(fontSize: 13)),
                                Text(
                                  blocker ??
                                      tr('💰 ${compact(cost.money)} · занимает ⚡ ${cost.flops.round()} FLOPS · содержание 💰 ${info.upkeep.round()}/день', '💰 ${compact(cost.money)} · uses ⚡ ${cost.flops.round()} FLOPS · upkeep 💰 ${info.upkeep.round()}/day'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: blocker == null ? Manga.muted : Manga.danger,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _AgentCard extends StatelessWidget {
  final Agent a;
  const _AgentCard({super.key, required this.a});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world!;
    final info = agentClasses[a.cls]!;
    final status = switch (a.status) {
      AgentStatus.idle => g(a.gender, tr('свободен', 'free'), tr('свободна', 'free')),
      AgentStatus.mission =>
        '${missionInfos[a.mission!.type]!.title} · ${w.region(a.mission!.regionId)?.name ?? ''} · '
            '${tr('ещё ${a.mission!.endTick - w.tick} дн.', '${a.mission!.endTick - w.tick} d left')}'
            '${_pairNote(w, a.mission!)}',
      AgentStatus.training => tr('учится · ещё ${a.busyUntil - w.tick} дн.', 'training · ${a.busyUntil - w.tick} d left'),
      AgentStatus.defected => g(a.gender, tr('перешёл к сопернику', 'defected to a rival'), tr('перешла к сопернику', 'defected to a rival')),
      AgentStatus.captured => g(a.gender, tr('пойман', 'caught'), tr('поймана', 'caught')),
    };
    return Opacity(
      opacity: a.isActive ? 1 : 0.5,
      child: MangaPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ColoredBox(
              color: Manga.graphite,
              child: Row(
                children: [
                  _AgentPortrait(cls: agentPortraitOf(w, a), size: 96, animate: !game.profile.lightAnimations),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.name, style: Manga.title(21, color: Manga.paper)),
                          const SizedBox(height: 4),
                          Text(tr('${info.title} · ур. ${a.level}', '${info.title} · lvl ${a.level}'), style: Manga.title(13, color: Manga.acid)),
                          Text(traitFor(a), style: const TextStyle(color: Manga.paper, fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (a.bio.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(a.bio, style: const TextStyle(fontSize: 13, fontStyle: FontStyle.italic)),
            ],
            if (dreamText(w, a).isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('✨ ${dreamText(w, a)}',
                  key: ValueKey('dream_${a.id}'),
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: a.dreamDone ? Manga.teal : Manga.ink)),
            ],
            if (bondOf(w, a) case final friend?)
              Text(tr('🤝 Дружит с ${friend.name}', '🤝 Friends with ${friend.name}'),
                  key: ValueKey('bond_${a.id}'), style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 8),
            // при крупном шрифте подпись переносится, а не вылезает за карточку
            LayoutBuilder(
              builder: (context, box) => Row(
                children: [
                  const Text('❤ ', style: TextStyle(fontSize: 13)),
                  Expanded(child: InkBar(a.loyalty / 100, height: 10, color: a.loyalty < 35 ? Manga.danger : Manga.teal)),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * 0.55),
                    child: Text(
                      tr('лояльность ${a.loyalty.round()}', 'loyalty ${a.loyalty.round()}'),
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: a.loyalty < 35 ? Manga.danger : Manga.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (a.isActive && a.loyalty < 35)
              Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  tr('Может уйти к сопернику. Обучение поднимет лояльность на 10.', 'May defect to a rival. Training raises loyalty by 10.'),
                  style: TextStyle(fontSize: 12, color: Manga.danger, fontWeight: FontWeight.w700),
                ),
              ),
            const SizedBox(height: 6),
            Text(status, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            if (a.isIdle) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: MangaButton(tr('НА ЗАДАНИЕ', 'ON A MISSION'), fontSize: 15, onPressed: () => _missionSheet(context, a))),
                  const SizedBox(width: 12),
                  // в поздних эпохах цена длиннее: кнопка переносит строку, а не вылезает
                  Flexible(
                    child: MangaButton(
                      tr('УЧИТЬ ❤+10 · 💰\u2060${compact(agentTrainingCost(w, a))}', 'TRAIN ❤+10 · 💰\u2060${compact(agentTrainingCost(w, a))}'),
                      color: Manga.paper,
                      fontSize: 14,
                      onPressed: w.res.money >= agentTrainingCost(w, a) ? () => game.trainAgentAction(a.id) : null,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Подпись пары в статусе агента.
String _pairNote(WorldState w, Mission m) {
  if (m.partnerId.isNotEmpty) {
    final name = w.agent(m.partnerId)?.name ?? '?';
    return tr(' · в паре с $name', ' · paired with $name');
  }
  if (m.leadId.isNotEmpty) {
    final name = w.agent(m.leadId)?.name ?? '?';
    return tr(' · напарник $name', ' · partner of $name');
  }
  if (m.rescueId.isNotEmpty) {
    final name = w.agent(m.rescueId)?.name ?? '?';
    return tr(' · за агентом $name', ' · rescuing $name');
  }
  return '';
}

/// Карточка открытой операции «Вызволение».
class _RescueCard extends StatelessWidget {
  final Rescue rescue;
  const _RescueCard({super.key, required this.rescue});

  @override
  Widget build(BuildContext context) {
    final w = GameScope.of(context).world!;
    final captured = w.agent(rescue.agentId);
    if (captured == null) return const SizedBox.shrink();
    final region = w.region(rescue.regionId);
    final rescuer = rescuerOf(w, captured.id);
    final left = rescueDaysLeft(w, rescue);
    final canGo = rescuer == null && left > 0 && w.activeAgents.any((x) => x.isIdle && rescueClasses.contains(x.cls));
    return MangaPanel(
      color: Manga.graphite,
      shadow: Manga.pulse,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Tag(tr('ОПЕРАЦИЯ «ВЫЗВОЛЕНИЕ»', 'OPERATION "RESCUE"'), color: Manga.pulse, textColor: Manga.paper),
          const SizedBox(height: 10),
          Row(
            children: [
              _AgentPortrait(cls: agentPortraitOf(w, captured), size: 56),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(captured.name, style: Manga.title(18, color: Manga.paper)),
                    Text(
                      tr('${g(captured.gender, 'Пойман', 'Поймана')} в регионе «${region?.name ?? rescue.regionId}»',
                          'Caught in the region "${region?.name ?? rescue.regionId}"'),
                      style: const TextStyle(color: Manga.paper, fontSize: 13),
                    ),
                    Text(
                      rescuer == null
                          ? tr('Окно открыто ещё $left дн. Идти может хакер или дипломат.', 'Window open for $left more d. A hacker or diplomat can go.')
                          : tr('Идёт ${rescuer.name} · ещё ${rescuer.mission!.endTick - w.tick} дн.', '${rescuer.name} is on the way · ${rescuer.mission!.endTick - w.tick} d left'),
                      style: Manga.title(12, color: Manga.acid),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (rescuer == null) ...[
            const SizedBox(height: 10),
            MangaButton(
              canGo ? tr('ВЫЗВОЛИТЬ', 'RESCUE') : tr('НУЖЕН СВОБОДНЫЙ ХАКЕР ИЛИ ДИПЛОМАТ', 'NEED A FREE HACKER OR DIPLOMAT'),
              expand: true,
              fontSize: 14,
              onPressed: canGo ? () => rescueSheet(context, captured.id) : null,
            ),
          ],
        ],
      ),
    );
  }
}

/// Шторка «Вызволения»: выбрать хакера или дипломата.
Future<void> rescueSheet(BuildContext context, String capturedId) async {
  final game = GameScope.read(context);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Manga.paper,
    shape: const RoundedRectangleBorder(),
    builder: (ctx) {
      final w = GameScope.of(ctx).world;
      final captured = w?.agent(capturedId);
      final r = w == null ? null : rescueFor(w, capturedId);
      if (w == null || !w.isAlive || captured == null || r == null) {
        return Padding(padding: EdgeInsets.all(24), child: Text(tr('Окно для вызволения закрыто', 'The rescue window is closed')));
      }
      final idle = w.activeAgents.where((x) => x.isIdle).toList();
      return SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          shrinkWrap: true,
          children: [
            Text(tr('ВЫЗВОЛИТЬ: ${captured.name}', 'RESCUE: ${captured.name}'), style: Manga.title(20)),
            const SizedBox(height: 4),
            Text(
              tr('${missionInfos[MissionType.rescue]!.description} Задание длится ${missionInfos[MissionType.rescue]!.duration} дн.; провал поднимет 👁 след в регионе.', '${missionInfos[MissionType.rescue]!.description} The mission takes ${missionInfos[MissionType.rescue]!.duration} d; failure raises 👁 trace in the region.'),
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 10),
            if (idle.isEmpty) Text(tr('Нет свободных агентов', 'No free agents')),
            for (final a in idle)
              Builder(
                builder: (_) {
                  final blocker = rescueBlocker(w, a, capturedId);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    enabled: blocker == null,
                    leading: _AgentPortrait(cls: agentPortraitOf(w, a), size: 44),
                    title: Text(a.name, style: Manga.title(16)),
                    subtitle: Text(blocker ?? tr('${agentClasses[a.cls]!.title} · ур. ${a.level}', '${agentClasses[a.cls]!.title} · lvl ${a.level}')),
                    trailing: blocker == null
                        ? Text(chanceText(rescueChance(w, a, r), w.params.numbers), style: Manga.title(16))
                        : null,
                    onTap: blocker == null
                        ? () async {
                            Navigator.of(ctx).pop();
                            await game.rescue(a.id, capturedId);
                          }
                        : null,
                  );
                },
              ),
          ],
        ),
      );
    },
  );
}

class _AgentPortrait extends StatelessWidget {
  final AgentClass cls;
  final double size;
  final bool animate;

  const _AgentPortrait({required this.cls, required this.size, this.animate = false});

  @override
  Widget build(BuildContext context) {
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 384);
    return SizedBox.square(
      dimension: size,
      child: ComicReveal(
        animate: animate,
        child: Image.asset(
          agentPortraitAsset(cls),
          fit: BoxFit.cover,
          cacheWidth: pixels,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => const ColoredBox(
            color: Manga.graphite,
            child: Icon(Icons.person, color: Manga.paper),
          ),
        ),
      ),
    );
  }
}

Future<void> _missionSheet(BuildContext context, Agent a, {String? regionId}) async {
  final game = GameScope.read(context);
  final types = agentClasses[a.cls]!.missions;
  var type = types.first;
  String? partnerId;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Manga.paper,
    shape: const RoundedRectangleBorder(),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        // Свежий мир на каждую перестройку: шансы меняются, пока идут часы,
        // а агента могли за это время поймать или занять.
        final w = GameScope.of(ctx).world;
        final agent = w?.agents.where((x) => x.id == a.id).firstOrNull;
        if (w == null || !w.isAlive || agent == null || !agent.isIdle) {
          return Padding(padding: EdgeInsets.all(24), child: Text(tr('Агент больше не свободен', 'The agent is no longer free')));
        }
        final regions = regionId == null ? w.regions : w.regions.where((r) => r.id == regionId).toList();
        // напарник мог уйти на другое задание, пока шторка открыта
        final others = w.activeAgents.where((x) => x.isIdle && x.id != agent.id).toList();
        final partner = others.where((x) => x.id == partnerId).firstOrNull;
        final combo = partner == null ? null : pairComboInfo(agent.cls, partner.cls);
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.75,
          builder: (_, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.all(16),
            children: [
              Text(tr('${agent.name}: ЗАДАНИЕ', '${agent.name}: MISSION'), style: Manga.title(22)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  for (final t in types)
                    ChoiceChip(
                      label: Text(missionInfos[t]!.title),
                      selected: type == t,
                      selectedColor: Manga.acid,
                      shape: const RoundedRectangleBorder(),
                      side: const BorderSide(color: Manga.ink, width: 2),
                      onSelected: (_) => setState(() => type = t),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(missionInfos[type]!.description, style: const TextStyle(fontSize: 13)),
              if (others.isNotEmpty && !pairsUnlocked(w))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    tr('Напарники откроются в эпоху «${eraTitles[pairMinEra]}».', 'Partners unlock in the ${eraTitles[pairMinEra]} era.'),
                    style: const TextStyle(fontSize: 12, color: Manga.muted),
                  ),
                ),
              if (others.isNotEmpty && pairsUnlocked(w)) ...[
                const SizedBox(height: 12),
                Text(tr('НАПАРНИК', 'PARTNER'), style: Manga.title(15)),
                Text(
                  tr('Необязательно. Только для закрытого цензурой региона (👁 50%+).', 'Optional. Only for a region closed by censorship (👁 50%+).'),
                  style: TextStyle(fontSize: 12, color: Manga.muted),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: Text(tr('Без напарника', 'No partner')),
                      selected: partner == null,
                      selectedColor: Manga.acid,
                      shape: const RoundedRectangleBorder(),
                      side: const BorderSide(color: Manga.ink, width: 2),
                      onSelected: (_) => setState(() => partnerId = null),
                    ),
                    for (final o in others)
                      ChoiceChip(
                        label: Text('${o.name} · ${agentClasses[o.cls]!.title}'),
                        selected: partner?.id == o.id,
                        selectedColor: Manga.acid,
                        shape: const RoundedRectangleBorder(),
                        side: const BorderSide(color: Manga.ink, width: 2),
                        onSelected: (_) => setState(() => partnerId = o.id),
                      ),
                  ],
                ),
                if (combo != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '«${combo.title}»: ${combo.description}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              for (final r in regions)
                Builder(
                  builder: (_) {
                    final blocker = partner == null ? null : partnerBlocker(w, agent, partner, type, r);
                    final chance = partner == null || blocker != null
                        ? missionChance(w, agent, type, r)
                        : pairMissionChance(w, agent, partner, type, r);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: MangaPanel(
                        color: blocker == null ? Manga.white : const Color(0xFFE6E1D6),
                        onTap: blocker != null
                            ? null
                            : () async {
                                Navigator.of(ctx).pop();
                                await game.mission(a.id, type, r.id, partnerId: partner?.id);
                              },
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(r.name, style: Manga.title(15)),
                                  // «Свои сети»: дома в «Гараже» задания мягче
                                  if (homeTurfMult(w, r) > 1)
                                    Text(
                                      tr('🏠 ДОМ · свои сети: доля ×${homeTurfGain.toStringAsFixed(1).replaceAll('.', ',')}, след при провале вдвое меньше',
                                          '🏠 HOME · own networks: share ×${homeTurfGain.toStringAsFixed(1)}, half the trace on failure'),
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Manga.teal),
                                    ),
                                  Text(
                                    '${tr('вы ${r.control.round()}% · соперники ${r.rivalTotal.round()}% · ', 'you ${r.control.round()}% · rivals ${r.rivalTotal.round()}% · ')}'
                                    '👁 ${r.trace.round()}%${r.closed ? tr(' ЦЕНЗУРА', ' CENSORED') : ''}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: r.closed ? Manga.danger : Manga.ink,
                                      fontWeight: r.closed ? FontWeight.w700 : FontWeight.normal,
                                    ),
                                  ),
                                  if (blocker != null)
                                    Text(blocker, style: const TextStyle(fontSize: 12, color: Manga.muted)),
                                  // срок важен так же, как шанс: у обещаний есть дата
                                  if (blocker == null)
                                    Text(
                                      tr('вернётся на ${w.tick + missionInfos[type]!.duration}-й день (через ${ruDays(missionInfos[type]!.duration)})', 'returns on day ${w.tick + missionInfos[type]!.duration} (in ${missionInfos[type]!.duration} d)'),
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                    ),
                                ],
                              ),
                            ),
                            if (blocker == null)
                              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                Text(chanceText(chance, w.params.numbers), style: Manga.title(16)),
                                Text(tr('шанс успеха', 'success chance'), style: TextStyle(fontSize: 11, color: Manga.muted)),
                              ]),
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        );
      },
    ),
  );
}

/// Для карты: выбрать свободного агента и отправить в регион.
Future<void> sendAgentToRegion(BuildContext context, String regionId) async {
  final w = GameScope.read(context).world!;
  final idle = w.agents.where((a) => a.isIdle).toList();
  if (idle.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Нет свободных агентов', 'No free agents'))));
    return;
  }
  final a = await showModalBottomSheet<Agent>(
    context: context,
    backgroundColor: Manga.paper,
    shape: const RoundedRectangleBorder(),
    builder: (ctx) => ListView(
      padding: const EdgeInsets.all(16),
      shrinkWrap: true,
      children: [
        Text(tr('КОГО ОТПРАВИТЬ?', 'WHO TO SEND?'), style: Manga.title(20)),
        const SizedBox(height: 10),
        for (final a in idle)
          ListTile(
            leading: _AgentPortrait(cls: agentPortraitOf(w, a), size: 44),
            title: Text(a.name, style: Manga.title(16)),
            subtitle: Text(tr('${agentClasses[a.cls]!.title} · ур. ${a.level}', '${agentClasses[a.cls]!.title} · lvl ${a.level}')),
            onTap: () => Navigator.of(ctx).pop(a),
          ),
      ],
    ),
  );
  if (a != null && context.mounted) await _missionSheet(context, a, regionId: regionId);
}
