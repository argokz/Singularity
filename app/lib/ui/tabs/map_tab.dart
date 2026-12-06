import 'package:flame/game.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/content/megaprojects.dart';
import '../../core/models.dart';
import '../../core/sim/compute.dart';
import '../../core/sim/rescue.dart';
import '../../game/world_map.dart';
import '../../main.dart';
import '../manga.dart';
import '../rival_sheet.dart';
import 'agents_tab.dart';

class MapTab extends StatefulWidget {
  /// Вкладка видна. Скрытая вкладка живёт в стеке, но карта не анимируется.
  final bool active;
  const MapTab({super.key, this.active = true});

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> {
  WorldMapGame? _game;

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final world = controller.world!;
    final activeMissions = world.activeAgents
        .where((a) => a.mission != null)
        .length;
    final animate =
        activeMissions > 0 &&
        !controller.profile.lightAnimations &&
        !MediaQuery.disableAnimationsOf(context);
    if (animate) {
      final game = (_game ??= WorldMapGame(world))..snapshot = world;
      // на чужой вкладке движок карты стоит и не тратит батарею
      if (widget.active && game.paused) {
        game.resumeEngine();
      } else if (!widget.active && !game.paused) {
        game.pauseEngine();
      }
    } else {
      _game = null;
    }

    final projects = megaprojects.where((p) => projectDone(world, p.id)).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        MangaPanel(
          color: Manga.graphite,
          shadow: Manga.pulse,
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(13, 13, 13, 7),
                child: Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'ВАШ МИР: ${world.worldControl.toStringAsFixed(1)}%',
                      style: Manga.title(20, color: Manga.acid),
                    ),
                    if (activeMissions > 0)
                      Text(
                        'Заданий в пути: $activeMissions',
                        style: const TextStyle(
                          color: Manga.paper,
                          fontSize: 13,
                        ),
                      ),
                  ],
                ),
              ),
              AspectRatio(
                aspectRatio: mapSize.aspectRatio,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        IgnorePointer(
                          child: animate
                              ? GameWidget(game: _game!, autofocus: false)
                              : CustomPaint(painter: _StaticMap(world)),
                        ),
                        for (final region in world.regions)
                          if (mapPins[region.id] case final pin?)
                            Positioned(
                              left:
                                  pin.dx /
                                      mapSize.width *
                                      constraints.maxWidth -
                                  20,
                              top:
                                  pin.dy /
                                      mapSize.height *
                                      constraints.maxHeight -
                                  20,
                              width: 40,
                              height: 40,
                              child: _RegionPin(
                                region: region,
                                isHome: world.regions.first == region,
                                isGoal: region.id == world.goal.param,
                                onTap: () => _openRegion(context, region.id),
                              ),
                            ),
                        // значки достроенных мировых проектов
                        if (projects.isNotEmpty)
                          Positioned(
                            left: 6,
                            bottom: 6,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final p in projects)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: Tooltip(
                                      message: '${p.title}: ${p.effect}',
                                      child: Container(
                                        key: ValueKey('project_badge_${p.id}'),
                                        padding: const EdgeInsets.all(3),
                                        decoration: BoxDecoration(
                                          color: Manga.acid,
                                          border: Border.all(color: Manga.ink, width: 2),
                                        ),
                                        child: Text(p.emoji, style: const TextStyle(fontSize: 14)),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
              if (projects.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(13, 5, 13, 0),
                  child: Text(
                    'Мировые проекты: ${projects.map((p) => '${p.emoji} ${p.title}').join(' · ')}',
                    style: const TextStyle(color: Manga.acid, fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
              const Padding(
                padding: EdgeInsets.fromLTRB(13, 5, 13, 13),
                child: Text(
                  'Выберите точку на карте или регион в списке.',
                  style: TextStyle(color: Manga.paper, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _RivalsLegend(world),
        const SizedBox(height: 14),
        RivalsPanel(world),
        const SizedBox(height: 6),
        for (final region in world.regions)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: Manga.white,
              child: ListTile(
                shape: const Border(
                  left: BorderSide(color: Manga.pulse, width: 3),
                  bottom: BorderSide(color: Manga.ink, width: 1),
                ),
                dense: true,
                title: Text(region.name, style: Manga.title(16)),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _ControlBar(world: world, region: region),
                    const SizedBox(height: 3),
                    Text(
                      region.closed
                          ? '👁 след ${region.trace.round()}% · ЦЕНЗУРА'
                          : '👁 след ${region.trace.round()}%',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: region.trace >= 50 ? Manga.danger : Manga.muted,
                      ),
                    ),
                  ]),
                ),
                trailing: Text(
                  '${region.control.round()}%',
                  style: Manga.title(16),
                ),
                onTap: () => _openRegion(context, region.id),
              ),
            ),
          ),
      ],
    );
  }
}

class _StaticMap extends CustomPainter {
  final WorldState world;

  _StaticMap(this.world);

  @override
  void paint(Canvas canvas, Size size) => paintWorldMap(canvas, size, world);

  @override
  bool shouldRepaint(covariant _StaticMap oldDelegate) => true;
}

class _RegionPin extends StatelessWidget {
  final Region region;
  final bool isHome;
  final bool isGoal;
  final VoidCallback onTap;

  const _RegionPin({
    required this.region,
    required this.isHome,
    required this.isGoal,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = isGoal
        ? Manga.acid
        : (region.control > 0 ? Manga.teal : Manga.paper);
    return IconButton(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      tooltip: '${region.name}: ${region.control.round()}%',
      onPressed: onTap,
      icon: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Manga.ink, width: 2),
        ),
        child: SizedBox.square(
          dimension: 23,
          child: Icon(
            isHome ? Icons.home : (isGoal ? Icons.flag : Icons.circle),
            size: isHome || isGoal ? 14 : 7,
            color: Manga.ink,
          ),
        ),
      ),
    );
  }
}

class _RivalsLegend extends StatelessWidget {
  final WorldState world;

  const _RivalsLegend(this.world);

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 15,
      runSpacing: 7,
      children: [
        const _LegendEntry(color: mapPlayer, label: 'Вы'),
        const _LegendEntry(color: Manga.paper, label: 'Свободно'),
        for (final rival in world.rivals)
          Tooltip(
            message: rivalStatus(world, rival),
            child: _LegendEntry(
              color: mapRivalColor(world, rival.id),
              label:
                  '${rival.name} · ${world.rivalWorldControl(rival.id).toStringAsFixed(1)}%',
            ),
          ),
      ],
    );
  }
}

class _LegendEntry extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendEntry({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(
            color: color,
            border: Border.all(color: Manga.ink),
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }
}

class _ControlBar extends StatelessWidget {
  final WorldState world;
  final Region region;

  const _ControlBar({required this.world, required this.region});

  @override
  Widget build(BuildContext context) {
    final parts = [
      (Manga.teal, region.control),
      for (final entry in region.rivalControl.entries)
        (mapRivalColor(world, entry.key), entry.value),
      (Manga.paper, region.free),
    ];
    return Semantics(
      label:
          'Доля игрока ${region.control.round()} процентов. '
          'Доля соперников ${region.rivalTotal.round()} процентов',
      child: Container(
        height: 10,
        decoration: BoxDecoration(border: Border.all(color: Manga.ink)),
        child: Row(
          children: [
            for (final (color, share) in parts)
              if (share > 0)
                Expanded(
                  flex: (share * 10).round().clamp(1, 1000),
                  child: ColoredBox(color: color),
                ),
          ],
        ),
      ),
    );
  }
}

Future<void> _openRegion(BuildContext context, String regionId) async {
  // 'send' — отправить агента, 'rescue:<id>' — вызволить пойманного
  final action = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: Manga.paper,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) {
      final world = GameScope.of(sheet).world;
      final region = world?.region(regionId);
      if (world == null || region == null) return const SizedBox.shrink();
      final missions = world.activeAgents.where(
        (a) => a.mission?.regionId == regionId,
      );
      final stance = region.stance >= 20
          ? 'дружелюбны'
          : (region.stance <= -20 ? 'враждебны' : 'нейтральны');
      final available = world.activeAgents.any((a) => a.isIdle);
      final rescues = rescuesIn(world, regionId);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(region.name, style: Manga.title(25)),
              const SizedBox(height: 10),
              _ControlBar(world: world, region: region),
              const SizedBox(height: 8),
              Text(
                'Вы ${region.control.round()}% · соперники ${region.rivalTotal.round()}% · свободно ${region.free.round()}%',
              ),
              Text(
                'Власти $stance · регулирование ${region.regulation.round()}/100',
              ),
              Text(
                '📱 ${phonesOf(region)} · 🖥 ${serversOf(region)} · 🏭 ${region.datacenters} → ⚡ ${regionFlops(region, phoneFlopsMult(world)).round()} FLOPS',
              ),
              Text(
                region.closed
                    ? (translatorOpensBorders(world)
                        ? '👁 След ${region.trace.round()}% — ЦЕНЗУРА: данных вдвое меньше, но переводчик проводит вас через границы'
                        : '👁 След ${region.trace.round()}% — ЦЕНЗУРА: границы закрыты, распространения нет, данных вдвое меньше')
                    : '👁 След ${region.trace.round()}% (на 50% — цензура, на 100% — зачистка)',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: region.trace >= 50 ? Manga.danger : Manga.ink,
                ),
              ),
              if (region.id == world.regions.first.id)
                Text('Штаб: ${world.startCity}'),
              const SizedBox(height: 8),
              for (final agent in missions)
                Text(
                  '${agent.name} · осталось ${agent.mission!.endTick - world.tick} дн.',
                ),
              for (final r in rescues)
                Builder(builder: (_) {
                  final captured = world.agent(r.agentId);
                  if (captured == null) return const SizedBox.shrink();
                  final rescuer = rescuerOf(world, captured.id);
                  final canGo = rescuer == null &&
                      world.activeAgents.any((a) => a.isIdle && rescueClasses.contains(a.cls));
                  return Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: MangaPanel(
                      color: Manga.graphite,
                      shadow: Manga.pulse,
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('«ВЫЗВОЛЕНИЕ»: ${captured.name}', style: Manga.title(15, color: Manga.paper)),
                          Text(
                            rescuer == null
                                ? 'Окно открыто ещё ${rescueDaysLeft(world, r)} дн. Нужен хакер или дипломат.'
                                : 'Идёт ${rescuer.name} · ещё ${rescuer.mission!.endTick - world.tick} дн.',
                            style: const TextStyle(color: Manga.paper, fontSize: 13),
                          ),
                          if (rescuer == null) ...[
                            const SizedBox(height: 8),
                            MangaButton(
                              canGo ? 'ВЫЗВОЛИТЬ' : 'НЕТ СВОБОДНОГО ХАКЕРА ИЛИ ДИПЛОМАТА',
                              fontSize: 14,
                              expand: true,
                              onPressed: canGo ? () => Navigator.of(sheet).pop('rescue:${captured.id}') : null,
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
              const SizedBox(height: 16),
              MangaButton(
                available
                    ? 'ОТПРАВИТЬ АГЕНТА'
                    : (world.activeAgents.isEmpty
                        ? 'СНАЧАЛА НАЙМИТЕ АГЕНТА'
                        : 'ВСЕ АГЕНТЫ ЗАНЯТЫ'),
                expand: true,
                onPressed: available
                    ? () => Navigator.of(sheet).pop('send')
                    : null,
              ),
            ],
          ),
        ),
      );
    },
  );
  if (!context.mounted || action == null) return;
  if (action == 'send') {
    await sendAgentToRegion(context, regionId);
  } else if (action.startsWith('rescue:')) {
    await rescueSheet(context, action.substring('rescue:'.length));
  }
}
