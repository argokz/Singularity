import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../main.dart';
import '../manga.dart';

class FeedTab extends StatelessWidget {
  const FeedTab({super.key});

  static const _icons = {
    LogKind.info: '•',
    LogKind.good: '✅',
    LogKind.bad: '⚠',
    LogKind.decision: '🗳',
    LogKind.news: '📰',
    LogKind.rival: '👾',
    LogKind.echo: '🔁',
  };

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world!;
    final news = game.news.where((n) => w.appliedNews.contains(n.id)).toList();
    final log = w.log.reversed.take(150).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('МИРОВАЯ ЛЕНТА', style: Manga.label),
        const SizedBox(height: 8),
        if (news.isEmpty)
          const Text(
            'Реальные новости появятся, когда игра подключится к серверу рассказчика.',
            style: TextStyle(color: Manga.muted, fontSize: 13),
          ),
        for (final n in news.take(10))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: MangaPanel(
              shadow: Manga.acid,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(n.headline, style: Manga.title(16)),
                  const SizedBox(height: 4),
                  Text('Основано на реальной новости от ${n.date}',
                      style: const TextStyle(fontSize: 12, color: Manga.muted)),
                  if (n.effects.isNotEmpty)
                    Text(describeEffects(n.effects), style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
        Text('ЖУРНАЛ', style: Manga.label),
        const SizedBox(height: 8),
        for (final l in log)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 40,
                  child: Text('${l.tick}', style: const TextStyle(color: Manga.muted, fontSize: 12)),
                ),
                Text(_icons[l.kind]!, style: const TextStyle(fontSize: 14)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(l.text,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: l.kind == LogKind.info ? FontWeight.w400 : FontWeight.w700,
                          color: l.kind == LogKind.bad ? Manga.danger : Manga.ink)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
