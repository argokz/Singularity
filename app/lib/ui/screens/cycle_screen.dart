import 'package:material_ui/material_ui.dart';

import '../../core/content/contacts.dart';
import '../../core/content/fusion.dart';
import '../../core/content/modules.dart';
import '../../core/l10n.dart';
import '../../core/models.dart';
import '../../core/sim/compute.dart';
import '../../core/sim/megaprojects.dart' show projectsOpen;
import '../../core/sim/operations.dart';
import '../../core/sim/schedule.dart';
import '../../main.dart';
import '../manga.dart';
import '../manga_page.dart';
import '../tabs/megaprojects_panel.dart';
import 'codex_screen.dart' show CodexPanel;
import 'event_card.dart' show SceneArt;
import '../../core/content/contact_arcs.dart';

/// Тактическая пауза: итоги цикла, Синтез-ядро, Связи и операции.
/// Время стоит, пока экран открыт.
class CycleScreen extends StatelessWidget {
  const CycleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world;
    if (w == null) return const SizedBox.shrink();
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        backgroundColor: Manga.paper,
        appBar: AppBar(
          backgroundColor: Manga.ink,
          foregroundColor: Manga.paper,
          // длинный заголовок на узком телефоне ужимается, а не обрезается
          title: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(cycleScreenTitle(w), style: Manga.title(18, color: Manga.acid)),
          ),
          bottom: TabBar(
            isScrollable: true,
            labelColor: Manga.acid,
            unselectedLabelColor: Manga.paper,
            indicatorColor: Manga.acid,
            tabs: [
              Tab(text: tr('ИТОГИ', 'SUMMARY')),
              Tab(text: tr('СИНТЕЗ', 'FUSION')),
              Tab(text: tr('СВЯЗИ', 'CONTACTS')),
              Tab(text: tr('ОПЕРАЦИИ', 'OPERATIONS')),
            ],
          ),
        ),
        body: TabBarView(children: [
          _Summary(w: w),
          _Fusion(w: w),
          _Contacts(w: w),
          _Operations(w: w),
        ]),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: MangaButton(tr('ПРОДОЛЖИТЬ', 'CONTINUE'), expand: true, icon: Icons.play_arrow,
                onPressed: () => Navigator.of(context).maybePop()),
          ),
        ),
      ),
    );
  }
}

/// Заголовок экрана паузы. Пока первый цикл не закончился, итогов ещё нет:
/// «ТАКТИЧЕСКАЯ ПАУЗА · ДЕНЬ 4», а не «ИТОГИ ЦИКЛА 0».
String cycleScreenTitle(WorldState w) {
  if (w.mode != GameMode.session) return tr('СИНТЕЗ И СВЯЗИ', 'FUSION AND CONTACTS');
  final finished = w.tick ~/ cycleDays;
  return finished < 1 ? tr('ТАКТИЧЕСКАЯ ПАУЗА · ДЕНЬ ${w.tick}', 'TACTICAL PAUSE · DAY ${w.tick}') : tr('ИТОГИ ЦИКЛА $finished · ДЕНЬ ${w.tick}', 'CYCLE $finished SUMMARY · DAY ${w.tick}');
}

void _toast(BuildContext context, String? message) {
  if (message == null || message.isEmpty) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

// ---------------------------------------------------------------------------

class _Summary extends StatelessWidget {
  final WorldState w;
  const _Summary({required this.w});

  @override
  Widget build(BuildContext context) {
    final hot = [...w.regions]..sort((a, b) => b.trace.compareTo(a.trace));
    final nodes = nodeTotals(w);
    final game = GameScope.of(context);
    final finished = w.tick ~/ cycleDays;
    final recap = w.recaps.where((r) => r.cycle == finished).firstOrNull;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (recap != null) ...[
          _Comic(w: w, recap: recap),
          const SizedBox(height: 14),
        ] else if (game.recapPending) ...[
          MangaPanel(
            child: Row(children: [
              SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3)),
              SizedBox(width: 12),
              Expanded(child: Text(tr('Рассказчик рисует комикс о прошедших двух неделях…', 'The narrator is drawing a comic about the past two weeks…'))),
            ]),
          ),
          const SizedBox(height: 14),
        ],
        // пока рассказчик пишет итог цикла — новый сюжет появляется по мере письма
        if (recap == null && game.recapPending && (game.recapDraft ?? '').isNotEmpty) ...[
          MangaPanel(
            shadow: Manga.acid,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('СЮЖЕТ НА СЕЙЧАС', 'THE STORY SO FAR'), style: Manga.label),
              const SizedBox(height: 6),
              Text('${game.recapDraft} ▍', style: const TextStyle(fontSize: 14, height: 1.35)),
            ]),
          ),
          const SizedBox(height: 14),
        ] else if (w.storySoFar.isNotEmpty) ...[
          MangaPanel(
            shadow: Manga.acid,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('СЮЖЕТ НА СЕЙЧАС', 'THE STORY SO FAR'), style: Manga.label),
              const SizedBox(height: 6),
              Text(w.storySoFar, style: const TextStyle(fontSize: 14, height: 1.35)),
            ]),
          ),
          const SizedBox(height: 14),
        ],
        CodexPanel(w: w),
        const SizedBox(height: 14),
        if (projectsOpen(w)) ...[
          MegaprojectsPanel(w: w),
          const SizedBox(height: 14),
        ],
        MangaPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('СОСТОЯНИЕ ИИ', 'AI STATUS'), style: Manga.label),
            const SizedBox(height: 8),
            Text('⚡ ${compact(load(w))} / ${compact(capacity(w))} FLOPS'
                '${isThrottling(w) ? tr(' — ТРОТТЛИНГ', ' — THROTTLING') : ''}'),
            Text('📱 ${compact(nodes.phones.toDouble())} · 🖥 ${compact(nodes.servers.toDouble())} · 🏭 ${nodes.datacenters}'),
            Text(tr('🛡 маскировка ${w.res.mask.round()}% · 👁 тревога ${w.alarm.round()}%', '🛡 mask ${w.res.mask.round()}% · 👁 alarm ${w.alarm.round()}%')),
            Text(tr('🧠 галлюцинации ${w.hallucination.round()}% · модулей включено ${w.activeModules.length}', '🧠 hallucinations ${w.hallucination.round()}% · modules on ${w.activeModules.length}')),
            if (w.rubilnik > 0)
              Text(tr('🛑 Протокол Рубильник: ${w.rubilnik.round()}%', '🛑 Protocol Rubilnik: ${w.rubilnik.round()}%'),
                  style: const TextStyle(color: Manga.danger, fontWeight: FontWeight.w800)),
          ]),
        ),
        const SizedBox(height: 14),
        MangaPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('СЛЕД ПО РЕГИОНАМ', 'TRACE BY REGION'), style: Manga.label),
            const SizedBox(height: 8),
            for (final r in hot) RegionTraceRow(region: r),
            Text(tr('50% — регион закрывает границы, 100% — зачистка серверов.', '50% — the region closes its borders, 100% — a server purge.'),
                style: TextStyle(fontSize: 12, color: Manga.muted)),
          ]),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _Fusion extends StatelessWidget {
  final WorldState w;
  const _Fusion({required this.w});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          tr('Синтез-ядро скрещивает два изученных модуля в гибрид с уникальным эффектом. Исходные модули исчезают. У закрытых рецептов есть подсказка, что искать.', 'The fusion core crosses two learned modules into a hybrid with a unique effect. The source modules disappear. Locked recipes come with a hint about what to look for.'),
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 12),
        for (final r in fusionRecipes)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Builder(builder: (context) {
              final known = recipeKnown(w, r);
              // открыт в прошлых мирах: знаем, что смешивать, но модули ещё нужно обучить
              final remembered = !known && game.profile.knownRecipes.contains(r.result);
              final result = moduleById(r.result)!;
              final done = w.research.contains(r.result);
              final blocker = fusionBlocker(w, r);
              return MangaPanel(
                shadow: done ? Manga.acid : Manga.teal,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    known || remembered
                        ? '${moduleById(r.a)!.title} + ${moduleById(r.b)!.title}'
                            '${remembered ? tr('  ·  из прошлых миров', '  ·  from past worlds') : ''}'
                        : tr('??? + ???  ·  подсказка: ${r.hint}', '??? + ???  ·  hint: ${r.hint}'),
                    style: const TextStyle(fontSize: 13, color: Manga.muted),
                  ),
                  const SizedBox(height: 4),
                  Text(known || done || remembered ? '⚗ ${result.title}' : '⚗ ???', style: Manga.title(17)),
                  if (known || done || remembered) Text(result.description, style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 8),
                  if (done)
                    Text(tr('Уже синтезировано', 'Already fused'), style: TextStyle(fontWeight: FontWeight.w800))
                  else if (known)
                    Row(children: [
                      Expanded(
                        child: Text(blocker ?? tr('📊 ${compact(fusionCost(w, r))} · содержание ⚡ ${compact(result.upkeep)}', '📊 ${compact(fusionCost(w, r))} · upkeep ⚡ ${compact(result.upkeep)}'),
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: blocker == null ? Manga.muted : Manga.danger)),
                      ),
                      MangaButton(tr('СИНТЕЗ', 'FUSE'),
                          fontSize: 14,
                          onPressed: blocker == null
                              ? () async {
                                  final res = await game.fuse(r);
                                  if (context.mounted) _toast(context, res.ok ? tr('Гибрид готов — включите его на вкладке «Ядро».', 'Hybrid ready — switch it on in the "Core" tab.') : res.message);
                                }
                              : null),
                    ]),
                ]),
              );
            }),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _Contacts extends StatelessWidget {
  final WorldState w;
  const _Contacts({required this.w});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          tr('Ваши связи среди людей. Вкладывайте 📊 или 💰, чтобы поднять ранг (1–5): он даёт бонусы и операции. Если 🛡 ниже 25%, связи остывают и теряют ранг.', 'Your contacts among people. Invest 📊 or 💰 to raise their rank (1–5): it grants bonuses and operations. If 🛡 drops below 25%, contacts cool off and lose rank.'),
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 12),
        for (final c in w.contacts)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Builder(builder: (context) {
              final role = roleOf(c);
              final cost = investCost(w, c);
              final byData = investBlocker(w, c, withData: true);
              final byMoney = investBlocker(w, c, withData: false);
              return MangaPanel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text(role.emoji, style: const TextStyle(fontSize: 28)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c.name, style: Manga.title(17)),
                        Text('${roleTitle(c)} · ${w.region(c.regionId)?.name ?? ''}',
                            style: const TextStyle(fontSize: 12)),
                      ]),
                    ),
                    Text('★' * c.rank + '☆' * (5 - c.rank), style: Manga.title(16, color: Manga.pulse)),
                  ]),
                  if (c.line.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text('«${c.line}»', style: const TextStyle(fontStyle: FontStyle.italic, fontSize: 13)),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    arcProgressText(c),
                    key: ValueKey('arc_${c.id}'),
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: c.arcOutcome == 'broken' ? Manga.danger : Manga.pulse),
                  ),
                  const SizedBox(height: 6),
                  for (var i = 0; i < role.perks.length; i++)
                    Text(tr('Ранг ${i + 1}: ${role.perks[i]}', 'Rank ${i + 1}: ${role.perks[i]}'),
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: i < c.rank ? FontWeight.w800 : FontWeight.w400,
                            color: i < c.rank ? Manga.ink : Manga.muted)),
                  if (c.rank < 5) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 10, runSpacing: 8, children: [
                      MangaButton('📊 ${compact(cost.data)}',
                          fontSize: 14,
                          color: Manga.paper,
                          onPressed: byData == null
                              ? () async {
                                  final res = await game.invest(c.id, withData: true);
                                  if (context.mounted) _toast(context, res.message);
                                }
                              : null),
                      MangaButton('💰 ${compact(cost.money)}',
                          fontSize: 14,
                          color: Manga.paper,
                          onPressed: byMoney == null
                              ? () async {
                                  final res = await game.invest(c.id, withData: false);
                                  if (context.mounted) _toast(context, res.message);
                                }
                              : null),
                    ]),
                  ],
                ]),
              );
            }),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _Operations extends StatelessWidget {
  final WorldState w;
  const _Operations({required this.w});

  Future<String?> _pickRegion(BuildContext context) => showModalBottomSheet<String>(
        context: context,
        backgroundColor: Manga.paper,
        shape: const RoundedRectangleBorder(),
        builder: (ctx) => ListView(
          padding: const EdgeInsets.all(16),
          shrinkWrap: true,
          children: [
            Text(tr('КУДА?', 'WHERE?'), style: Manga.title(20)),
            for (final r in w.regions)
              ListTile(
                title: Text(r.name, style: Manga.title(15)),
                subtitle: Text(tr('вы ${r.control.round()}% · соперники ${r.rivalTotal.round()}% · след ${r.trace.round()}%', 'you ${r.control.round()}% · rivals ${r.rivalTotal.round()}% · trace ${r.trace.round()}%')),
                onTap: () => Navigator.of(ctx).pop(r.id),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final ops = availableOperations(w);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (ops.isEmpty)
          Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              tr('Операций пока нет. Их открывают гибриды из «Синтеза» и связи 3-го ранга и выше.', 'No operations yet. They are unlocked by hybrids from "Fusion" and by rank 3+ contacts.'),
              textAlign: TextAlign.center,
            ),
          ),
        for (final op in ops)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Builder(builder: (context) {
              final blocker = operationBlocker(w, op);
              return MangaPanel(
                shadow: op.forbiddenByCodex ? Manga.danger : Manga.teal,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${op.title}${op.forbiddenByCodex ? ' ⚠' : ''}', style: Manga.title(17)),
                  Text(op.source, style: const TextStyle(fontSize: 12, color: Manga.muted)),
                  const SizedBox(height: 4),
                  Text(op.description, style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                      child: Text(blocker ?? tr('Перезарядка после запуска: ${op.cooldown} дн.', 'Cooldown after launch: ${op.cooldown} d'),
                          style: TextStyle(
                              fontSize: 12, color: blocker == null ? Manga.muted : Manga.danger)),
                    ),
                    MangaButton(tr('ЗАПУСК', 'LAUNCH'),
                        fontSize: 14,
                        onPressed: blocker != null
                            ? null
                            : () async {
                                String? region;
                                if (op.needsRegion) {
                                  region = await _pickRegion(context);
                                  if (region == null) return;
                                }
                                final r = await game.operate(op, regionId: region);
                                if (context.mounted) _toast(context, r.ok ? tr('Операция выполнена', 'Operation complete') : r.message);
                              }),
                  ]),
                ]),
              );
            }),
          ),
      ],
    );
  }
}

/// Комикс-итог цикла: три панели с картинкой, подписью и облачком.
class _Comic extends StatelessWidget {
  final WorldState w;
  final CycleRecap recap;
  const _Comic({required this.w, required this.recap});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('ЦИКЛ ${recap.cycle} В ТРЁХ КАДРАХ', 'CYCLE ${recap.cycle} IN THREE PANELS'), style: Manga.label),
          const SizedBox(height: 8),
          for (final (i, p) in recap.panels.indexed) ...[
            CycleComicPanel(panel: p, index: i),
            const SizedBox(height: 10),
          ],
          MangaPageButton(data: () => mangaPageFromRecap(w, recap)),
        ],
      );
}

/// Кадр комикса цикла: картинка на всю ширину, жёлтая подпись сверху
/// (переносится: при обычном шрифте 90 знаков — три строки, при крупном
/// до [captionMaxLines]) и облачко реплики снизу. Кадр не ниже
/// [minHeight] и растёт вместе с текстом — при крупном шрифте ничего
/// не обрезается и не вылезает за рамку.
class CycleComicPanel extends StatelessWidget {
  final RecapPanel panel;
  final int index;
  static const minHeight = 150.0;

  /// Кадр растёт вместе с текстом, поэтому подпись в 90 знаков видна
  /// целиком и при крупном шрифте (2.0 — до шести строк).
  static const captionMaxLines = 6;
  const CycleComicPanel({super.key, required this.panel, required this.index});

  @override
  Widget build(BuildContext context) => Transform.rotate(
        key: ValueKey('cycle_comic_panel_$index'),
        angle: index.isEven ? -0.008 : 0.008,
        child: MangaPanel(
          padding: EdgeInsets.zero,
          child: Stack(children: [
            Positioned.fill(child: SceneArt(artKey: panel.artKey, height: double.infinity)),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: minHeight),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (panel.caption.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 24),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: Container(
                          key: ValueKey('cycle_comic_caption_$index'),
                          color: Manga.acid,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          child: Text(panel.caption,
                              maxLines: captionMaxLines, overflow: TextOverflow.ellipsis, style: Manga.title(12)),
                        ),
                      ),
                    ),
                  // окно на картинку между подписью и облачком
                  const SizedBox(height: 48),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 7),
                      decoration: BoxDecoration(
                        color: Manga.white,
                        border: Border.all(color: Manga.ink, width: 2),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text.rich(TextSpan(children: [
                        if (panel.speaker.isNotEmpty)
                          TextSpan(text: '${panel.speaker}: ', style: const TextStyle(fontWeight: FontWeight.w800)),
                        TextSpan(text: panel.line),
                      ]), style: const TextStyle(fontSize: 13)),
                    ),
                  ),
                ],
              ),
            ),
          ]),
        ),
      );
}

/// Строка «След по регионам»: название, шкала и процент. Между названием и
/// шкалой всегда есть зазор; длинное название переносится на вторую строку,
/// а не упирается в шкалу.
class RegionTraceRow extends StatelessWidget {
  final Region region;
  const RegionTraceRow({super.key, required this.region});

  @override
  Widget build(BuildContext context) {
    final r = region;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(children: [
        Expanded(
          flex: 3,
          child: Text(r.name,
              key: ValueKey('region_trace_name_${r.id}'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, height: 1.15)),
        ),
        const SizedBox(width: 10),
        Expanded(
            flex: 2,
            child: InkBar(r.trace / 100,
                key: ValueKey('region_trace_bar_${r.id}'),
                height: 10,
                color: r.trace >= 50 ? Manga.danger : Manga.teal)),
        const SizedBox(width: 8),
        SizedBox(
          width: 56,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(r.closed ? tr('ЦЕНЗУРА', 'CENSORED') : '${r.trace.round()}%',
                style: Manga.title(11, color: r.closed ? Manga.danger : Manga.ink)),
          ),
        ),
      ]),
    );
  }
}
