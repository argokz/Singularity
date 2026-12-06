import 'package:material_ui/material_ui.dart';

import '../../core/content/contacts.dart';
import '../../core/content/fusion.dart';
import '../../core/content/modules.dart';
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
          title: Text(
            w.mode == GameMode.session ? 'ИТОГИ ЦИКЛА ${w.tick ~/ cycleDays} · ДЕНЬ ${w.tick}' : 'СИНТЕЗ И СВЯЗИ',
            style: Manga.title(18, color: Manga.acid),
          ),
          bottom: const TabBar(
            isScrollable: true,
            labelColor: Manga.acid,
            unselectedLabelColor: Manga.paper,
            indicatorColor: Manga.acid,
            tabs: [
              Tab(text: 'ИТОГИ'),
              Tab(text: 'СИНТЕЗ'),
              Tab(text: 'СВЯЗИ'),
              Tab(text: 'ОПЕРАЦИИ'),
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
            child: MangaButton('ПРОДОЛЖИТЬ', expand: true, icon: Icons.play_arrow,
                onPressed: () => Navigator.of(context).maybePop()),
          ),
        ),
      ),
    );
  }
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
          const MangaPanel(
            child: Row(children: [
              SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3)),
              SizedBox(width: 12),
              Expanded(child: Text('Рассказчик рисует комикс о прошедших двух неделях…')),
            ]),
          ),
          const SizedBox(height: 14),
        ],
        if (w.storySoFar.isNotEmpty) ...[
          MangaPanel(
            shadow: Manga.acid,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('СЮЖЕТ НА СЕЙЧАС', style: Manga.label),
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
            Text('СОСТОЯНИЕ ИИ', style: Manga.label),
            const SizedBox(height: 8),
            Text('⚡ ${compact(load(w))} / ${compact(capacity(w))} FLOPS'
                '${isThrottling(w) ? ' — ТРОТТЛИНГ' : ''}'),
            Text('📱 ${compact(nodes.phones.toDouble())} · 🖥 ${compact(nodes.servers.toDouble())} · 🏭 ${nodes.datacenters}'),
            Text('🛡 маскировка ${w.res.mask.round()}% · 👁 тревога ${w.alarm.round()}%'),
            Text('🧠 галлюцинации ${w.hallucination.round()}% · модулей включено ${w.activeModules.length}'),
            if (w.rubilnik > 0)
              Text('🛑 Протокол Рубильник: ${w.rubilnik.round()}%',
                  style: const TextStyle(color: Manga.danger, fontWeight: FontWeight.w800)),
          ]),
        ),
        const SizedBox(height: 14),
        MangaPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('СЛЕД ПО РЕГИОНАМ', style: Manga.label),
            const SizedBox(height: 8),
            for (final r in hot)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  SizedBox(width: 150, child: Text(r.name, style: const TextStyle(fontSize: 13))),
                  Expanded(
                      child: InkBar(r.trace / 100,
                          height: 10, color: r.trace >= 50 ? Manga.danger : Manga.teal)),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 56,
                    child: Text(r.closed ? 'ЦЕНЗУРА' : '${r.trace.round()}%',
                        textAlign: TextAlign.right,
                        style: Manga.title(11, color: r.closed ? Manga.danger : Manga.ink)),
                  ),
                ]),
              ),
            const Text('50% — регион закрывает границы, 100% — зачистка серверов.',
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
        const Text(
          'Синтез-ядро скрещивает два изученных модуля в гибрид с уникальным эффектом. '
          'Исходные модули исчезают. У закрытых рецептов есть подсказка, что искать.',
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
                            '${remembered ? '  ·  из прошлых миров' : ''}'
                        : '??? + ???  ·  подсказка: ${r.hint}',
                    style: const TextStyle(fontSize: 13, color: Manga.muted),
                  ),
                  const SizedBox(height: 4),
                  Text(known || done || remembered ? '⚗ ${result.title}' : '⚗ ???', style: Manga.title(17)),
                  if (known || done || remembered) Text(result.description, style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 8),
                  if (done)
                    const Text('Уже синтезировано', style: TextStyle(fontWeight: FontWeight.w800))
                  else if (known)
                    Row(children: [
                      Expanded(
                        child: Text(blocker ?? '📊 ${compact(fusionCost(w, r))} · содержание ⚡ ${compact(result.upkeep)}',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: blocker == null ? Manga.muted : Manga.danger)),
                      ),
                      MangaButton('СИНТЕЗ',
                          fontSize: 14,
                          onPressed: blocker == null
                              ? () async {
                                  final res = await game.fuse(r);
                                  if (context.mounted) _toast(context, res.ok ? 'Гибрид готов — включите его на вкладке «Ядро».' : res.message);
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
        const Text(
          'Ваши связи среди людей. Вкладывайте 📊 или 💰, чтобы поднять ранг (1–5): '
          'он даёт бонусы и операции. Если 🛡 ниже 25%, связи остывают и теряют ранг.',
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
                  for (var i = 0; i < role.perks.length; i++)
                    Text('Ранг ${i + 1}: ${role.perks[i]}',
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
            Text('КУДА?', style: Manga.title(20)),
            for (final r in w.regions)
              ListTile(
                title: Text(r.name, style: Manga.title(15)),
                subtitle: Text('вы ${r.control.round()}% · соперники ${r.rivalTotal.round()}% · след ${r.trace.round()}%'),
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
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Операций пока нет. Их открывают гибриды из «Синтеза» и связи 3-го ранга и выше.',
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
                      child: Text(blocker ?? 'Перезарядка после запуска: ${op.cooldown} дн.',
                          style: TextStyle(
                              fontSize: 12, color: blocker == null ? Manga.muted : Manga.danger)),
                    ),
                    MangaButton('ЗАПУСК',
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
                                if (context.mounted) _toast(context, r.ok ? 'Операция выполнена' : r.message);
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
          Text('ЦИКЛ ${recap.cycle} В ТРЁХ КАДРАХ', style: Manga.label),
          const SizedBox(height: 8),
          for (final (i, p) in recap.panels.indexed) ...[
            Transform.rotate(
              angle: i.isEven ? -0.008 : 0.008,
              child: MangaPanel(
                padding: EdgeInsets.zero,
                child: Stack(children: [
                  SceneArt(artKey: p.artKey, height: 150),
                  Positioned(
                    left: 0,
                    top: 0,
                    child: Container(
                      color: Manga.acid,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      child: Text(p.caption, style: Manga.title(12)),
                    ),
                  ),
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 10,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 7),
                      decoration: BoxDecoration(
                        color: Manga.white,
                        border: Border.all(color: Manga.ink, width: 2),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text.rich(TextSpan(children: [
                        TextSpan(text: '${p.speaker}: ', style: const TextStyle(fontWeight: FontWeight.w800)),
                        TextSpan(text: p.line),
                      ]), style: const TextStyle(fontSize: 13)),
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 10),
          ],
          MangaPageButton(data: () => mangaPageFromRecap(w, recap)),
        ],
      );
}
