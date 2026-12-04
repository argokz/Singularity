import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../main.dart';
import '../manga.dart';
import 'agents_tab.dart';

/// Схематичная карта мира: регионы-плитки с долями контроля.
/// (Анимированная карта на Flame — следующим этапом.)
class MapTab extends StatelessWidget {
  const MapTab({super.key});

  static const _rivalColors = [Color(0xFFB04BFF), Manga.danger, Color(0xFF3D7BFF)];

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world!;
    Color rivalColor(String id) {
      final i = w.rivals.indexWhere((r) => r.id == id);
      return _rivalColors[i < 0 ? 0 : i % _rivalColors.length];
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        MangaPanel(
          color: Manga.ink,
          shadow: Manga.acid,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('ВАШ МИР: ${w.worldControl.toStringAsFixed(1)}%',
                  style: Manga.title(20, color: Manga.acid)),
              const SizedBox(height: 8),
              for (final r in w.rivals)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(children: [
                    Container(width: 12, height: 12, color: rivalColor(r.id)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        r.defeated
                            ? '${r.name} — повержен'
                            : '${r.name} (${rivalPersonalityTitles[r.personality]}) · мир ${w.rivalWorldControl(r.id).toStringAsFixed(1)}% · сила ${r.power.round()}'
                                '${w.tick < r.activeFrom ? ' · пока дремлет' : ''}',
                        style: const TextStyle(color: Manga.paper, fontSize: 13),
                      ),
                    ),
                  ]),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 14,
          crossAxisSpacing: 14,
          childAspectRatio: 1.15,
          children: [
            for (final r in w.regions)
              MangaPanel(
                padding: const EdgeInsets.all(10),
                shadow: r.id == w.goal.param ? Manga.acid : Manga.teal,
                onTap: () => sendAgentToRegion(context, r.id),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.name, maxLines: 2, style: Manga.title(14)),
                    const Spacer(),
                    // полоса долей: вы / соперники / свободно
                    Container(
                      height: 16,
                      decoration: BoxDecoration(border: Border.all(color: Manga.ink, width: 2)),
                      child: Row(children: [
                        if (r.control > 0.5) Expanded(flex: r.control.round().clamp(1, 100), child: Container(color: Manga.teal)),
                        for (final e in r.rivalControl.entries)
                          if (e.value > 0.5)
                            Expanded(flex: e.value.round().clamp(1, 100), child: Container(color: rivalColor(e.key))),
                        if (r.free > 0.5) Expanded(flex: r.free.round().clamp(1, 100), child: Container(color: Manga.white)),
                      ]),
                    ),
                    const SizedBox(height: 6),
                    Text('вы ${r.control.round()}%', style: Manga.title(16)),
                    Text(
                      '${r.stance >= 20 ? '🙂' : r.stance <= -20 ? '😠' : '😐'} власти · ⚖ ${r.regulation.round()}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        const Text('Нажмите на регион, чтобы отправить туда агента.',
            textAlign: TextAlign.center, style: TextStyle(color: Manga.muted, fontSize: 13)),
        const SizedBox(height: 24),
      ],
    );
  }
}
