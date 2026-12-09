import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../core/content/megaprojects.dart';
import '../../core/models.dart';
import '../../core/sim/compute.dart' show throttle;
import '../../core/sim/megaprojects.dart';
import '../../main.dart';
import '../manga.dart';

/// «Мировые проекты» эпохи «Сингулярность» — в «Ленте» вместо контрактов
/// и на экране итогов цикла.
class MegaprojectsPanel extends StatelessWidget {
  final WorldState w;
  const MegaprojectsPanel({super.key, required this.w});

  @override
  Widget build(BuildContext context) {
    final done = megaprojects.where((p) => projectDone(w, p.id)).length;
    return MangaPanel(
      shadow: Manga.acid,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(tr('МИРОВЫЕ ПРОЕКТЫ', 'WORLD PROJECTS'), style: Manga.label)),
            Text('$done / ${megaprojects.length}', style: Manga.title(14)),
          ]),
          const SizedBox(height: 6),
          Text(
            tr('В эпоху «Сингулярность» вместо контрактов человечество доверяет вам мегапроекты. Этап оплачивается 📊 и 💰, а потом несколько дней занимает ⚡ мощность. Одновременно строится только один этап. Готовый проект меняет мир навсегда.', 'In the Singularity era, humanity trusts you with megaprojects instead of contracts. A stage is paid with 📊 and 💰, then takes ⚡ compute for several days. Only one stage builds at a time. A finished project changes the world forever.'),
            style: TextStyle(fontSize: 13),
          ),
          for (final p in megaprojects) ...[
            const SizedBox(height: 12),
            _ProjectCard(w: w, p: p),
          ],
        ],
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  final WorldState w;
  final Megaproject p;
  const _ProjectCard({required this.w, required this.p});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final stagesDone = projectStagesDone(w, p.id);
    final finished = projectDone(w, p.id);
    final building = w.projectActive == p.id;
    final stage = nextStage(w, p);
    final blocker = stageBlocker(w, p.id);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: finished ? Manga.acid.withValues(alpha: 0.25) : Manga.white,
        border: Border.all(color: Manga.ink, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Text(p.emoji, style: const TextStyle(fontSize: 24)),
            const SizedBox(width: 8),
            Expanded(child: Text(p.title, style: Manga.title(17))),
            if (finished)
              Tag(tr('ЗАВЕРШЁН', 'COMPLETED'))
            else
              Text(building ? tr('этап ${stagesDone + 1} / ${p.stages.length}', 'stage ${stagesDone + 1} / ${p.stages.length}') : tr('готово $stagesDone / ${p.stages.length}', 'done $stagesDone / ${p.stages.length}'),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 4),
          Text(p.description, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 4),
          Text(tr('Итог: ${p.effect}', 'Result: ${p.effect}'),
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: finished ? FontWeight.w800 : FontWeight.w400,
                  color: finished ? Manga.ink : Manga.muted)),
          if (!finished && stage != null) ...[
            const SizedBox(height: 8),
            if (building) ...[
              Text(tr('Строится: «${stage.title}»', 'Building: "${stage.title}"'), style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              InkBar(stageProgress(w)),
              const SizedBox(height: 4),
              Text(
                tr('Занято ⚡ ${stage.flops.round()} · осталось ~${stageDaysLeft(w, throttle(w))} дн.',
                        'Using ⚡ ${stage.flops.round()} · ~${stageDaysLeft(w, throttle(w))} d left') +
                    (throttle(w) < 1 ? tr(' (троттлинг замедляет стройку)', ' (throttling slows the build)') : ''),
                style: const TextStyle(fontSize: 12),
              ),
            ] else ...[
              Builder(builder: (context) {
                final cost = stageCost(w, stage);
                return Text(
                  tr('Этап ${stagesDone + 1}: «${stage.title}» · 📊 ${compact(cost.data)} · 💰 ${compact(cost.money)} · ⚡ ${stage.flops.round()} на ${stage.days} дн.', 'Stage ${stagesDone + 1}: "${stage.title}" · 📊 ${compact(cost.data)} · 💰 ${compact(cost.money)} · ⚡ ${stage.flops.round()} for ${stage.days} d'),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                );
              }),
              if (blocker != null) ...[
                const SizedBox(height: 4),
                Text(blocker, style: const TextStyle(fontSize: 12, color: Manga.danger)),
              ],
              const SizedBox(height: 8),
              MangaButton(
                tr('ОПЛАТИТЬ ЭТАП', 'FUND STAGE'),
                fontSize: 14,
                onPressed: blocker == null ? () => game.fundProject(p.id) : null,
              ),
            ],
          ],
        ],
      ),
    );
  }
}
