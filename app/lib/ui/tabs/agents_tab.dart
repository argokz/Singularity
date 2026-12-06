import 'package:material_ui/material_ui.dart';

import '../../core/content/world_content.dart';
import '../../core/difficulty.dart';
import '../../core/models.dart';
import '../../core/sim/actions.dart';
import '../../core/sim/missions.dart';
import '../../main.dart';
import '../manga.dart';

String chanceText(double c, NumberVisibility vis) => switch (vis) {
  NumberVisibility.exact => '${(c * 100).round()}%',
  NumberVisibility.ranges => '~${((c * 10).round() * 10)}%',
  NumberVisibility.hidden => c > 0.7 ? 'надёжно' : (c > 0.45 ? 'рискованно' : 'авантюра'),
};

class AgentsTab extends StatelessWidget {
  const AgentsTab({super.key});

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
        MangaButton(
          '+ СОЗДАТЬ АГЕНТА  (${w.activeAgents.length}/${agentLimit(w)})',
          expand: true,
          icon: Icons.person_add_alt_1,
          onPressed: () => _hireSheet(context),
        ),
        const SizedBox(height: 16),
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
                const Text(
                  'Создайте первого агента, чтобы поручать задания.',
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
              iconColor: Manga.paper,
              collapsedIconColor: Manga.paper,
              title: Text('ПОТЕРЯНЫ: ${lost.length}', style: Manga.title(15, color: Manga.paper)),
              children: [
                for (final a in lost)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: _AgentPortrait(cls: a.cls, size: 40),
                    title: Text(a.name, style: Manga.title(15, color: Manga.paper)),
                    subtitle: Text(
                      a.status == AgentStatus.captured
                          ? g(a.gender, 'пойман на задании', 'поймана на задании')
                          : g(a.gender, 'перешёл к сопернику', 'перешла к сопернику'),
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
      return const Padding(padding: EdgeInsets.all(24), child: Text('Игра окончена'));
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('НОВЫЙ АГЕНТ', style: Manga.title(22)),
            const SizedBox(height: 10),
            TextField(
              controller: name,
              maxLength: 24,
              decoration: const InputDecoration(hintText: 'Имя (можно пусто — придумаем)'),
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
                                      '💰 ${compact(cost.money)} · занимает ⚡ ${cost.flops.round()} FLOPS · содержание 💰 ${info.upkeep.round()}/день',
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
      AgentStatus.idle => g(a.gender, 'свободен', 'свободна'),
      AgentStatus.mission =>
        '${missionInfos[a.mission!.type]!.title} · ${w.region(a.mission!.regionId)?.name ?? ''} · ещё ${a.mission!.endTick - w.tick} дн.',
      AgentStatus.training => 'учится · ещё ${a.busyUntil - w.tick} дн.',
      AgentStatus.defected => g(a.gender, 'перешёл к сопернику', 'перешла к сопернику'),
      AgentStatus.captured => g(a.gender, 'пойман', 'поймана'),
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
                  _AgentPortrait(cls: a.cls, size: 96, animate: !game.profile.lightAnimations),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.name, style: Manga.title(21, color: Manga.paper)),
                          const SizedBox(height: 4),
                          Text('${info.title} · ур. ${a.level}', style: Manga.title(13, color: Manga.acid)),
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
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('❤ ', style: TextStyle(fontSize: 13)),
                Expanded(child: InkBar(a.loyalty / 100, height: 10, color: a.loyalty < 35 ? Manga.danger : Manga.teal)),
                const SizedBox(width: 8),
                Text('лояльность ${a.loyalty.round()}',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: a.loyalty < 35 ? Manga.danger : Manga.ink)),
              ],
            ),
            if (a.isActive && a.loyalty < 35)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Может уйти к сопернику. Обучение поднимет лояльность на 10.',
                    style: TextStyle(fontSize: 12, color: Manga.danger, fontWeight: FontWeight.w700)),
              ),
            const SizedBox(height: 6),
            Text(status, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            if (a.isIdle) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: MangaButton('НА ЗАДАНИЕ', fontSize: 15, onPressed: () => _missionSheet(context, a))),
                  const SizedBox(width: 12),
                  MangaButton(
                    'УЧИТЬ ❤+10 · 💰${compact(agentTrainingCost(w, a))}',
                    color: Manga.paper,
                    fontSize: 14,
                    onPressed: w.res.money >= agentTrainingCost(w, a) ? () => game.trainAgentAction(a.id) : null,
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
          'assets/art/agents/${cls.name}.webp',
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
          return const Padding(padding: EdgeInsets.all(24), child: Text('Агент больше не свободен'));
        }
        final regions = regionId == null ? w.regions : w.regions.where((r) => r.id == regionId).toList();
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.75,
          builder: (_, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.all(16),
            children: [
              Text('${agent.name}: ЗАДАНИЕ', style: Manga.title(22)),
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
              const SizedBox(height: 12),
              for (final r in regions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: MangaPanel(
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      await game.mission(a.id, type, r.id);
                    },
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.name, style: Manga.title(15)),
                              Text(
                                'вы ${r.control.round()}% · соперники ${r.rivalTotal.round()}% · '
                                '👁 ${r.trace.round()}%${r.closed ? ' ЦЕНЗУРА' : ''}',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: r.closed ? Manga.danger : Manga.ink,
                                    fontWeight: r.closed ? FontWeight.w700 : FontWeight.normal),
                              ),
                            ],
                          ),
                        ),
                        Text(chanceText(missionChance(w, agent, type, r), w.params.numbers), style: Manga.title(16)),
                      ],
                    ),
                  ),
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
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Нет свободных агентов')));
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
        Text('КОГО ОТПРАВИТЬ?', style: Manga.title(20)),
        const SizedBox(height: 10),
        for (final a in idle)
          ListTile(
            leading: _AgentPortrait(cls: a.cls, size: 44),
            title: Text(a.name, style: Manga.title(16)),
            subtitle: Text('${agentClasses[a.cls]!.title} · ур. ${a.level}'),
            onTap: () => Navigator.of(ctx).pop(a),
          ),
      ],
    ),
  );
  if (a != null && context.mounted) await _missionSheet(context, a, regionId: regionId);
}
