import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../core/models.dart';
import '../core/sim/route_signature.dart';
import '../core/sim/load_shift.dart';
import '../core/sim/witness_hearing.dart';
import '../main.dart';
import 'manga.dart';
import 'activities/load_shift_screen.dart';
import 'activities/witness_hearing_screen.dart';

({IconData icon, Color color}) routeSignatureBadge(WorldState world) {
  if (world.witnessCase case final hearing?) {
    return hearing.verdict == null
        ? (icon: Icons.record_voice_over_outlined, color: Manga.acid)
        : (icon: Icons.gavel, color: Manga.teal);
  }
  if (loadShiftOffered(world)) {
    final contract = LoadShiftContract.of(world);
    final progress = contract?.puzzle.progress(world.loadShiftOrders);
    if (progress != null && progress.finished) {
      if (loadShiftRecoveryUntil(world, progress) != null) {
        return (icon: Icons.build_outlined, color: Manga.paper);
      }
      return (icon: Icons.bolt, color: Manga.teal);
    }
    return (icon: Icons.bolt, color: Manga.acid);
  }
  if (!routeSignatureSettled(world)) {
    return (icon: Icons.folder_open, color: Manga.acid);
  }
  return switch (RouteSignatureVerdict.of(world)) {
    RouteSignatureVerdict.correction => (
      icon: Icons.edit_calendar,
      color: Manga.acid,
    ),
    RouteSignatureVerdict.audit => (
      icon: Icons.directions_bus,
      color: Manga.teal,
    ),
    RouteSignatureVerdict.pilot => (icon: Icons.gavel, color: Manga.paper),
    null => (icon: Icons.folder_open, color: Manga.acid),
  };
}

Future<void> showRouteSignatureDossier(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) {
        final world = GameScope.of(sheet).world;
        if (world == null) return const SizedBox.shrink();
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: RouteSignatureDossier(world: world, showStatus: true),
          ),
        );
      },
    );

class RouteSignatureDossier extends StatelessWidget {
  final WorldState world;
  final bool showStatus;
  const RouteSignatureDossier({
    super.key,
    required this.world,
    this.showStatus = false,
  });

  @override
  Widget build(BuildContext context) {
    final records = routeSignatureEvidence(world);
    final badge = routeSignatureBadge(world);
    final shift = showStatus && loadShiftOffered(world)
        ? LoadShiftContract.of(world)
        : null;
    final progress = shift?.puzzle.progress(world.loadShiftOrders);
    return MangaPanel(
      color: Manga.paper,
      shadow: Manga.teal,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showStatus) ...[
            Text(routeSignatureTitle(), style: Manga.title(24)),
            const SizedBox(height: 8),
            Text(
              routeSignatureStatus(world),
              key: const ValueKey('route-signature-status'),
              style: Manga.title(17),
            ),
            if (shift != null && progress != null) ...[
              const Divider(height: 24),
              Text(loadShiftTitle(), style: Manga.title(18)),
              Text(
                loadShiftMapStatus(world),
                key: const ValueKey('load-shift-map-status'),
              ),
              if (progress.finished)
                for (final line in loadShiftResultLines(shift, progress))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(line, style: const TextStyle(fontSize: 13)),
                  )
              else ...[
                const SizedBox(height: 8),
                MangaButton(
                  progress.turn == 0
                      ? tr('ОТКРЫТЬ СМЕНУ', 'OPEN SHIFT')
                      : tr('ПРОДОЛЖИТЬ СМЕНУ', 'RESUME SHIFT'),
                  key: const ValueKey('load-shift-map-open'),
                  color: Manga.teal,
                  icon: Icons.bolt,
                  expand: true,
                  onPressed: () => openLoadShift(context),
                ),
              ],
            ],
            if (world.witnessCase case final hearing?) ...[
              const Divider(height: 24),
              Text(witnessCaseTitle(), style: Manga.title(18)),
              Text(
                tr(
                  'Дело открыто в день ${hearing.openedDay}',
                  'Opened on day ${hearing.openedDay}',
                ),
                style: const TextStyle(fontSize: 13),
              ),
              Text(
                witnessCaseStatus(hearing),
                key: const ValueKey('witness-map-status'),
              ),
              if (hearing.verdict case final verdict?)
                Text(witnessMotion(world, verdict).title)
              else ...[
                const SizedBox(height: 8),
                MangaButton(
                  hearing.interviews.isEmpty
                      ? tr('ОТКРЫТЬ ДЕЛО', 'OPEN CASE')
                      : tr('ПРОДОЛЖИТЬ ДЕЛО', 'RESUME CASE'),
                  key: const ValueKey('witness-map-open'),
                  icon: Icons.record_voice_over_outlined,
                  color: Manga.teal,
                  expand: true,
                  onPressed: () => openWitnessHearing(context),
                ),
              ],
              for (final interview in hearing.interviews)
                ExpansionTile(
                  key: ValueKey('witness-map-evidence-${interview.role.name}'),
                  tilePadding: EdgeInsets.zero,
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  title: Text(
                    witnessName(hearing, interview.role, interview.source),
                    style: Manga.title(15),
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(witnessStatement(world, interview)),
                    ),
                  ],
                ),
            ],
            const SizedBox(height: 16),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(badge.icon, size: 20, color: Manga.ink),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('ДОКУМЕНТЫ ПО РЕЙСУ', 'ROUTE DOCUMENTS'),
                  style: Manga.label,
                ),
              ),
            ],
          ),
          for (final record in records)
            ExpansionTile(
              key: ValueKey('route-evidence-${record.id.name}'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 12),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              title: Text(record.title, style: Manga.title(16)),
              subtitle: Text(
                tr(
                  'День ${record.day} · ${record.source}',
                  'Day ${record.day} · ${record.source}',
                ),
              ),
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Text(
                    record.text,
                    style: const TextStyle(height: 1.35),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
