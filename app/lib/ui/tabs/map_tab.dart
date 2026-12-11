import '../../core/l10n.dart';
import '../../core/sim/mandate.dart';
import '../../core/sim/route_signature.dart';
import '../../core/sim/load_shift.dart';
import '../../core/sim/witness_hearing.dart';
import 'package:flame/game.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/content/agent_portraits.dart';
import '../../core/content/megaprojects.dart';
import '../../core/content/world_content.dart' show agentClasses;
import '../../core/models.dart';
import '../../core/sim/compute.dart';
import '../../core/sim/rescue.dart';
import '../../game/map_changes.dart';
import '../../game/world_map.dart';
import '../../main.dart';
import '../manga.dart';
import '../spread_layer.dart';
import '../rival_sheet.dart';
import '../route_signature_dossier.dart';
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

    final projects = megaprojects
        .where((p) => projectDone(world, p.id))
        .toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // «Сингулярность»: карта становится шкалой того, что люди доверили ИИ
        if (world.era == Era.singularity || world.mandates.isNotEmpty) ...[
          _MandatePanel(world: world),
          const SizedBox(height: 14),
        ],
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
                      tr('ВАШ МИР: ${world.worldControl.toStringAsFixed(1)}%', 'YOUR WORLD: ${world.worldControl.toStringAsFixed(1)}%'),
                      style: Manga.title(20, color: Manga.acid),
                    ),
                    if (activeMissions > 0)
                      Text(
                        tr('Заданий в пути: $activeMissions', 'Missions underway: $activeMissions'),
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
                    final sx = constraints.maxWidth / mapSize.width;
                    final sy = constraints.maxHeight / mapSize.height;
                    final home = world.regions.isEmpty
                        ? null
                        : mapPins[world.regions.first.id];
                    final homeState = homeMapState(world);
                    final sos = sosByRegion(world);
                    // плашка итога и SOS встают туда, где не закрывают
                    // соседние точки регионов
                    Offset onScreen(Offset p) => Offset(p.dx * sx, p.dy * sy);
                    final bounds = constraints.biggest;
                    final discs = [
                      for (final r in world.regions)
                        if (mapPins[r.id] case final p?) pinDisc(onScreen(p)),
                    ];
                    final badge = homeState == null || home == null
                        ? null
                        : placeMarker(
                            onScreen(home),
                            const Size(_badgeWidth, _badgeHeight),
                            bounds,
                            discs,
                            gap: mapHit / 2,
                          );
                    final sosAt = <String, Rect>{};
                    for (final id in sos.keys) {
                      if (mapPins[id] case final p?) {
                        sosAt[id] = placeMarker(
                          onScreen(p),
                          const Size.square(mapHit),
                          bounds,
                          [...discs, ?badge, ...sosAt.values],
                          gap: mapPinDisc / 2,
                          aboveFirst: true,
                        );
                      }
                    }
                    final signature = home == null || !routeSignatureOpen(world)
                        ? null
                        : placeMarker(
                            onScreen(home),
                            const Size.square(mapHit),
                            bounds,
                            [...discs, ?badge, ...sosAt.values],
                            gap: mapPinDisc / 2,
                          );
                    final smooth =
                        !controller.profile.lightAnimations &&
                        !MediaQuery.disableAnimationsOf(context);
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        IgnorePointer(
                          child: animate
                              ? GameWidget(game: _game!, autofocus: false)
                              : CustomPaint(painter: _StaticMap(world)),
                        ),
                        // точки-смартфоны: где ядро уже живёт, рост вспыхивает
                        SpreadLayer(world: world, animate: smooth),
                        for (final region in world.regions)
                          if (mapPins[region.id] case final pin?)
                            Positioned(
                              left: pin.dx * sx - mapHit / 2,
                              top: pin.dy * sy - mapHit / 2,
                              width: mapHit,
                              height: mapHit,
                              child: _RegionPin(
                                key: ValueKey('region_pin_${region.id}'),
                                world: world,
                                region: region,
                                isHome: world.regions.first == region,
                                isGoal: region.id == world.goal.param,
                                onTap: () => _openRegion(context, region.id),
                              ),
                            ),
                        // агенты в пути: аватар едет по дуге задания
                        for (final agent in travellingAgents(world))
                          if (agentMapPosition(world, agent) case final at?)
                            AnimatedPositioned(
                              key: ValueKey('agent_avatar_${agent.id}'),
                              duration: smooth
                                  ? const Duration(milliseconds: 700)
                                  : Duration.zero,
                              curve: Curves.easeInOut,
                              left: at.dx * sx - _avatarSize / 2,
                              top: at.dy * sy - _avatarSize / 2,
                              width: _avatarSize,
                              height: _avatarSize,
                              child: IgnorePointer(
                                child: _AgentAvatar(world: world, agent: agent),
                              ),
                            ),
                        // окно вызволения: SOS и сколько дней осталось
                        for (final MapEntry(key: id, value: rect)
                            in sosAt.entries)
                          Positioned.fromRect(
                            rect: rect,
                            child: _SosMarker(
                              key: ValueKey('sos_$id'),
                              region: world.region(id)?.name ?? '',
                              days: sos[id]!,
                              onTap: () => _openRegion(context, id),
                            ),
                          ),
                        if (signature != null)
                          Positioned.fromRect(
                            rect: signature,
                            child: _RouteSignatureMapMarker(world: world),
                          ),
                        // итог дела о вечернем рейсе на родном городе
                        if (homeState != null && badge != null)
                          Positioned.fromRect(
                            rect: badge,
                            child: _HomeStateBadge(
                              key: ValueKey('home_state_${homeState.name}'),
                              world: world,
                              state: homeState,
                              onTap: () => showHomeStatePanel(context),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
              // значки достроенных мировых проектов (под картой: не
              // закрывают точки регионов)
              if (projects.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(9, 6, 9, 0),
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final p in projects)
                        Tooltip(
                          message: '${p.title}: ${p.effect}',
                          triggerMode: TooltipTriggerMode.tap,
                          child: SizedBox.square(
                            key: ValueKey('project_badge_${p.id}'),
                            dimension: mapHit,
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: Manga.acid,
                                  border: Border.all(
                                    color: Manga.ink,
                                    width: 2,
                                  ),
                                ),
                                child: Text(
                                  p.emoji,
                                  style: const TextStyle(fontSize: 16),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              if (projects.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(13, 5, 13, 0),
                  child: Text(
                    '${tr('Мировые проекты', 'World projects')}: ${projects.map((p) => '${p.emoji} ${p.title}').join(' · ')}',
                    style: const TextStyle(
                      color: Manga.acid,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(13, 5, 13, 13),
                child: Text(
                  tr('Выберите точку на карте или регион в списке.', 'Pick a point on the map or a region in the list.'),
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _ControlBar(world: world, region: region),
                      const SizedBox(height: 3),
                      Text(
                        region.closed
                            ? tr('👁 след ${region.trace.round()}% · ЦЕНЗУРА', '👁 trace ${region.trace.round()}% · CENSORED')
                            : tr('👁 след ${region.trace.round()}%', '👁 trace ${region.trace.round()}%'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: region.trace >= 50
                              ? Manga.danger
                              : Manga.muted,
                        ),
                      ),
                    ],
                  ),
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

/// Минимальная зона касания значка на карте (dp).
const mapHit = 48.0;
const _avatarSize = 32.0;
const _badgeWidth = 72.0;
const _badgeHeight = 48.0;

class _RegionPin extends StatelessWidget {
  final WorldState world;
  final Region region;
  final bool isHome;
  final bool isGoal;
  final VoidCallback onTap;

  const _RegionPin({
    super.key,
    required this.world,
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
    final owner = regionOwner(region);
    final ownerText = switch (owner) {
      '' => tr('свободно', 'free'),
      'you' => tr('ваш', 'yours'),
      final id => switch (world.rivals.where((r) => r.id == id).firstOrNull?.name) {
          final String name => tr('у соперника «$name»', 'held by $name'),
          null => tr('у соперника', 'held by a rival'),
        },
    };
    final marks = [
      if (isHome) tr('штаб', 'HQ'),
      if (isGoal) tr('цель', 'goal'),
      if (region.closed) tr('цензура', 'censored'),
    ];
    return IconButton(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: mapHit, height: mapHit),
      tooltip: '${region.name}: ${region.control.round()}%',
      onPressed: onTap,
      // чей регион и особые метки — и для экранного диктора
      icon: Semantics(
        value: [ownerText, ...marks].join(', '),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Manga.ink, width: 2),
              ),
              child: SizedBox.square(
                dimension: 25,
                child: Icon(
                  isHome ? Icons.home : (isGoal ? Icons.flag : Icons.circle),
                  size: isHome || isGoal ? 15 : 7,
                  color: Manga.ink,
                ),
              ),
            ),
            // чей регион — значком, а не только цветом
            if (owner.isNotEmpty)
              Positioned(
                right: -7,
                bottom: -5,
                child: _OwnerTag(world: world, owner: owner),
              ),
          ],
        ),
      ),
    );
  }
}

/// Метка владельца: чип — вы, буква — соперник (как в легенде).
class _OwnerTag extends StatelessWidget {
  final WorldState world;
  final String owner;

  const _OwnerTag({required this.world, required this.owner});

  @override
  Widget build(BuildContext context) {
    final you = owner == 'you';
    return Container(
      width: 15,
      height: 15,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: you ? mapPlayer : mapRivalColor(world, owner),
        border: Border.all(color: Manga.ink, width: 1.5),
      ),
      child: you
          ? const Icon(Icons.memory, size: 10, color: Manga.ink)
          : Text(
              rivalMark(world, owner),
              textScaler: TextScaler.noScaling,
              style: const TextStyle(
                fontSize: 9,
                height: 1,
                fontWeight: FontWeight.w900,
                color: Manga.ink,
              ),
            ),
    );
  }
}

/// Аватар агента в пути: портрет класса в манга-кружке и первая буква
/// имени (у агентов нет своих портретов).
class _AgentAvatar extends StatelessWidget {
  final WorldState world;
  final Agent agent;

  const _AgentAvatar({required this.world, required this.agent});

  @override
  Widget build(BuildContext context) {
    final m = agent.mission!;
    final days = (m.endTick - world.tick).clamp(0, 9999);
    final initial = agent.name.trim().isEmpty
        ? '?'
        : agent.name.trim()[0].toUpperCase();
    final pixels = (_avatarSize * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(1, 384);
    return Semantics(
      label:
          '${agent.name} (${agentClasses[agent.cls]?.title ?? ''}) '
          '${tr('в пути', 'en route')}: ${world.region(m.regionId)?.name ?? ''}, '
          '${tr('осталось $days дн.', '$days d left')}',
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Manga.graphite,
              border: Border.all(color: Manga.ink, width: 2),
              boxShadow: const [BoxShadow(color: mapPlayer, spreadRadius: 1.5)],
            ),
            child: ClipOval(
              child: Image.asset(
                agentPortraitAsset(agentPortraitOf(world, agent)),
                fit: BoxFit.cover,
                width: _avatarSize,
                height: _avatarSize,
                cacheWidth: pixels,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => Center(
                  child: Text(
                    agentClasses[agent.cls]?.emoji ?? initial,
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: -5,
            bottom: -4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: Manga.acid,
                border: Border.all(color: Manga.ink, width: 1.5),
              ),
              child: Text(
                initial,
                textScaler: TextScaler.noScaling,
                style: const TextStyle(
                  fontSize: 10,
                  height: 1.1,
                  fontWeight: FontWeight.w900,
                  color: Manga.ink,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// SOS над регионом, где открыто окно вызволения: дни — цифрой.
class _SosMarker extends StatelessWidget {
  final String region;
  final int days;
  final VoidCallback onTap;

  const _SosMarker({
    super.key,
    required this.region,
    required this.days,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tr('SOS: $region, окно вызволения ещё $days дн.', 'SOS: $region, rescue window open for $days more d.'),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: BoxDecoration(
              color: mapDanger,
              border: Border.all(color: Manga.ink, width: 2),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'SOS',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1,
                    fontWeight: FontWeight.w900,
                    color: Manga.ink,
                  ),
                ),
                Text(
                  tr('$days дн.', '$days d'),
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(
                    fontSize: 10,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    color: Manga.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Значок к состоянию города: форма, а не только картинка и цвет.
IconData homeStateIcon(HomeMapState state) => switch (state) {
  HomeMapState.litStop => Icons.lightbulb,
  HomeMapState.closedStop => Icons.block,
  HomeMapState.hearing => Icons.groups,
};

/// Иллюстрация итога дела на родном городе. Касание — почему так.
class _HomeStateBadge extends StatelessWidget {
  final WorldState world;
  final HomeMapState state;
  final VoidCallback onTap;

  const _HomeStateBadge({
    super.key,
    required this.world,
    required this.state,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pixels = (_badgeWidth * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(1, 384);
    return Semantics(
      button: true,
      label:
          tr('${state.title}. ${homeMapCaption(world, state)} Коснитесь, чтобы узнать почему.', '${state.title}. ${homeMapCaption(world, state)} Tap to find out why.'),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                border: Border.all(color: Manga.ink, width: 2),
              ),
              child: Image.asset(
                state.asset,
                fit: BoxFit.cover,
                cacheWidth: pixels,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => ColoredBox(
                  color: Manga.graphite,
                  child: Icon(homeStateIcon(state), color: Manga.paper),
                ),
              ),
            ),
            Positioned(
              left: -4,
              top: -4,
              child: Container(
                decoration: BoxDecoration(
                  color: state == HomeMapState.litStop
                      ? mapEvening
                      : Manga.paper,
                  border: Border.all(color: Manga.ink, width: 1.5),
                ),
                child: Icon(homeStateIcon(state), size: 12, color: Manga.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Почему родной город выглядит так: картинка, подпись и факты дела
/// из памяти ядра.
class HomeStateExplainer extends StatelessWidget {
  final WorldState world;
  final HomeMapState state;

  const HomeStateExplainer({
    super.key,
    required this.world,
    required this.state,
  });

  @override
  Widget build(BuildContext context) {
    final reasons = homeMapReasons(world);
    return Column(
      key: const ValueKey('home_state_explainer'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(homeStateIcon(state), size: 20),
            const SizedBox(width: 6),
            Expanded(child: Text(state.title, style: Manga.title(18))),
          ],
        ),
        const SizedBox(height: 8),
        AspectRatio(
          aspectRatio: 3 / 2,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border.all(color: Manga.ink, width: Manga.border),
            ),
            child: Image.asset(
              state.asset,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) =>
                  const ColoredBox(color: Manga.graphite),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          homeMapCaption(world, state),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          tr('ПОЧЕМУ ТАК — ПАМЯТЬ ЯДРА', 'WHY IT LOOKS LIKE THIS — CORE MEMORY'),
          style: Manga.title(13, color: Manga.pulse),
        ),
        for (final r in reasons)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('• $r', style: const TextStyle(fontSize: 14)),
          ),
      ],
    );
  }
}

/// Короткая панель «почему город так выглядит» (касание плашки на карте).
Future<void> showHomeStatePanel(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Manga.paper,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) {
      final world = GameScope.of(sheet).world;
      final state = world == null ? null : homeMapState(world);
      if (world == null || state == null) return const SizedBox.shrink();
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: HomeStateExplainer(world: world, state: state),
        ),
      );
    },
  );
}

class _RouteSignatureMapMarker extends StatelessWidget {
  final WorldState world;
  const _RouteSignatureMapMarker({required this.world});

  @override
  Widget build(BuildContext context) {
    final badge = routeSignatureBadge(world);
    return IconButton(
      key: const ValueKey('route-signature-map'),
      onPressed: () => showRouteSignatureDossier(context),
      tooltip: switch (world.witnessCase) {
        final hearing? => '${witnessCaseTitle()} · ${witnessCaseStatus(hearing)}',
        null when loadShiftOffered(world) => '${loadShiftTitle()} · ${loadShiftMapStatus(world)}',
        _ => '${routeSignatureTitle()} · ${routeSignatureStatus(world)}',
      },
      padding: EdgeInsets.zero,
      icon: Icon(badge.icon, size: 18),
      style: IconButton.styleFrom(
        backgroundColor: badge.color,
        foregroundColor: Manga.ink,
        side: const BorderSide(color: Manga.ink, width: 2),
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
        _LegendEntry(
          color: mapPlayer,
          label: tr('Вы', 'You'),
          tag: _OwnerTag(world: world, owner: 'you'),
        ),
        _LegendEntry(color: Manga.paper, label: tr('Свободно', 'Free')),
        if (world.routes.isNotEmpty)
          _LegendEntry(
            color: mapEvening,
            // рейсы партии по именам: вечерний, ночная смена, пересадка
            label: world.routes.map((r) => r.title).toSet().join(' · '),
            dashed: true,
          ),
        if (sosByRegion(world).isNotEmpty)
          _LegendEntry(color: mapDanger, label: tr('SOS — окно вызволения', 'SOS — rescue window')),
        for (final rival in world.rivals)
          Tooltip(
            message: rivalStatus(world, rival),
            child: _LegendEntry(
              color: mapRivalColor(world, rival.id),
              label:
                  '${rival.name} · ${world.rivalWorldControl(rival.id).toStringAsFixed(1)}%',
              tag: _OwnerTag(world: world, owner: rival.id),
            ),
          ),
      ],
    );
  }
}

class _LegendEntry extends StatelessWidget {
  final Color color;
  final String label;

  /// Значок вместо цветного квадрата (тот же, что на точке карты).
  final Widget? tag;

  /// Пунктир — как линия рейса на карте.
  final bool dashed;

  const _LegendEntry({
    required this.color,
    required this.label,
    this.tag,
    this.dashed = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        tag ??
            (dashed
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < 3; i++)
                        Container(
                          width: 5,
                          height: 5,
                          margin: const EdgeInsets.only(right: 2),
                          decoration: BoxDecoration(
                            color: color,
                            border: Border.all(color: Manga.ink),
                          ),
                        ),
                    ],
                  )
                : Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      color: color,
                      border: Border.all(color: Manga.ink),
                    ),
                  )),
        const SizedBox(width: 5),
        // при крупном шрифте длинная подпись переносится, а не вылезает за экран
        Flexible(child: Text(label, style: const TextStyle(fontSize: 12))),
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
          tr('Доля игрока ${region.control.round()} процентов. Доля соперников ${region.rivalTotal.round()} процентов', 'Player share ${region.control.round()} percent. Rivals share ${region.rivalTotal.round()} percent'),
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
          ? tr('дружелюбны', 'friendly')
          : (region.stance <= -20 ? tr('враждебны', 'hostile') : tr('нейтральны', 'neutral'));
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
                tr('Вы ${region.control.round()}% · соперники ${region.rivalTotal.round()}% · свободно ${region.free.round()}%', 'You ${region.control.round()}% · rivals ${region.rivalTotal.round()}% · free ${region.free.round()}%'),
              ),
              Text(
                tr('Власти $stance · регулирование ${region.regulation.round()}/100', 'Authorities $stance · regulation ${region.regulation.round()}/100'),
              ),
              Text(
                '📱 ${phonesOf(region)} · 🖥 ${serversOf(region)} · 🏭 ${region.datacenters} → ⚡ ${regionFlops(region, phoneFlopsMult(world)).round()} FLOPS',
              ),
              Text(
                region.closed
                    ? (translatorOpensBorders(world)
                          ? tr('👁 След ${region.trace.round()}% — ЦЕНЗУРА: данных вдвое меньше, но переводчик проводит вас через границы', '👁 Trace ${region.trace.round()}% — CENSORED: half the data, but the translator gets you across borders')
                          : tr('👁 След ${region.trace.round()}% — ЦЕНЗУРА: границы закрыты, распространения нет, данных вдвое меньше', '👁 Trace ${region.trace.round()}% — CENSORED: borders closed, no spreading, half the data'))
                    : tr('👁 След ${region.trace.round()}% (на 50% — цензура, на 100% — зачистка)', '👁 Trace ${region.trace.round()}% (at 50% — censorship, at 100% — a purge)'),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: region.trace >= 50 ? Manga.danger : Manga.ink,
                ),
              ),
              if (region.id == world.regions.first.id)
                Text(tr('Штаб: ${world.startCity}', 'HQ: ${world.startCity}')),
              for (final route in world.routes)
                if (route.regionId == region.id) Text('🚌 ${route.title}'),
              if (region.id == world.regions.firstOrNull?.id && routeSignatureOpen(world))
                TextButton.icon(
                  onPressed: () => showRouteSignatureDossier(sheet),
                  icon: Icon(routeSignatureBadge(world).icon),
                  label: Text(routeSignatureStatus(world)),
                ),
              // повторное касание родного города: почему он так выглядит
              if (region.id == world.regions.first.id)
                if (homeMapState(world) case final state?)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: HomeStateExplainer(world: world, state: state),
                  ),
              const SizedBox(height: 8),
              for (final agent in missions)
                Text(
                  tr('${agent.name} · осталось ${agent.mission!.endTick - world.tick} дн.', '${agent.name} · ${agent.mission!.endTick - world.tick} d left'),
                ),
              for (final r in rescues)
                Builder(
                  builder: (_) {
                    final captured = world.agent(r.agentId);
                    if (captured == null) return const SizedBox.shrink();
                    final rescuer = rescuerOf(world, captured.id);
                    final canGo =
                        rescuer == null &&
                        world.activeAgents.any(
                          (a) => a.isIdle && rescueClasses.contains(a.cls),
                        );
                    return Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: MangaPanel(
                        color: Manga.graphite,
                        shadow: Manga.pulse,
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              tr('«ВЫЗВОЛЕНИЕ»: ${captured.name}', '"RESCUE": ${captured.name}'),
                              style: Manga.title(15, color: Manga.paper),
                            ),
                            Text(
                              rescuer == null
                                  ? tr('Окно открыто ещё ${rescueDaysLeft(world, r)} дн. Нужен хакер или дипломат.', 'Window open for ${rescueDaysLeft(world, r)} more d. Needs a hacker or diplomat.')
                                  : tr('Идёт ${rescuer.name} · ещё ${rescuer.mission!.endTick - world.tick} дн.', '${rescuer.name} is on the way · ${rescuer.mission!.endTick - world.tick} d left'),
                              style: const TextStyle(
                                color: Manga.paper,
                                fontSize: 13,
                              ),
                            ),
                            if (rescuer == null) ...[
                              const SizedBox(height: 8),
                              MangaButton(
                                canGo
                                    ? tr('ВЫЗВОЛИТЬ', 'RESCUE')
                                    : tr('НЕТ СВОБОДНОГО ХАКЕРА ИЛИ ДИПЛОМАТА', 'NO FREE HACKER OR DIPLOMAT'),
                                fontSize: 14,
                                expand: true,
                                onPressed: canGo
                                    ? () =>
                                          Navigator.of(sheet)
                                              .pop('rescue:${captured.id}')
                                    : null,
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              const SizedBox(height: 16),
              MangaButton(
                available
                    ? tr('ОТПРАВИТЬ АГЕНТА', 'SEND AGENT')
                    : (world.activeAgents.isEmpty
                          ? tr('СНАЧАЛА НАЙМИТЕ АГЕНТА', 'HIRE AN AGENT FIRST')
                          : tr('ВСЕ АГЕНТЫ ЗАНЯТЫ', 'ALL AGENTS BUSY')),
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


/// «Что люди доверили ИИ»: шесть сфер жизни и как ядро их взяло.
class _MandatePanel extends StatelessWidget {
  final WorldState world;
  const _MandatePanel({required this.world});

  @override
  Widget build(BuildContext context) {
    final score = mandateScore(world);
    final total = PlanetDomain.values.length;
    return MangaPanel(
      key: const Key('mandate-panel'),
      shadow: Manga.acid,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('ЧТО ЛЮДИ ДОВЕРИЛИ ИИ', 'WHAT PEOPLE TRUSTED TO AI'), style: Manga.label),
          const SizedBox(height: 4),
          Text(
            tr('${score.trusted} из $total сфер', '${score.trusted} of $total areas') +
                (score.covert > 0
                    ? tr(' · ещё ${score.covert} взято тайно', ' · ${score.covert} more taken in secret')
                    : ''),
            key: const Key('mandate-score'),
            style: Manga.title(18),
          ),
          const SizedBox(height: 8),
          ClipRect(
            child: SizedBox(
              height: 12,
              child: Row(
                children: [
                  for (final d in PlanetDomain.values)
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        color: switch (mandateOf(world, d)) {
                          MandateLevel.full => Manga.acid,
                          MandateLevel.help => Manga.teal,
                          MandateLevel.covert => Manga.pulse,
                          null => Manga.muted,
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (final d in PlanetDomain.values)
                Text(
                  '${d.emoji} ${d.title}: ${switch (mandateOf(world, d)) {
                    final l? => l.label,
                    null when world.mandates.containsKey(d.name) => tr('людям', 'kept by people'),
                    null => tr('ждёт', 'waiting'),
                  }}',
                  style: const TextStyle(fontSize: 13),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
