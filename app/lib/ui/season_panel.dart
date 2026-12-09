import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../core/content/seasons.dart';
import 'manga.dart';

/// Сезон недели: название от рассказчика, новость, из которой он вырос, и
/// само правило (числа — от игры).
class SeasonPanel extends StatelessWidget {
  final Season season;

  /// Подпись снизу: в меню — что правило действует в новых партиях.
  final String? note;
  const SeasonPanel({super.key, required this.season, this.note});

  @override
  Widget build(BuildContext context) => MangaPanel(
        key: const ValueKey('season_panel'),
        color: Manga.graphite,
        shadow: Manga.teal,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('🌦 СЕЗОН НЕДЕЛИ', '🌦 SEASON OF THE WEEK'), style: Manga.label.copyWith(color: Manga.teal)),
          const SizedBox(height: 4),
          Text(season.title, style: Manga.title(18, color: Manga.acid)),
          if (season.headline.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('📰 ${season.headline}',
                style: const TextStyle(color: Manga.paper, fontSize: 13, fontStyle: FontStyle.italic)),
          ],
          if (season.text.isNotEmpty && season.text != season.rule.text) ...[
            const SizedBox(height: 4),
            Text(season.text, style: const TextStyle(color: Manga.paper, fontSize: 13)),
          ],
          const SizedBox(height: 6),
          Text(tr('Правило: ${season.rule.text}', 'Rule: ${season.rule.text}'),
              style: const TextStyle(color: Manga.paper, fontSize: 13, fontWeight: FontWeight.w700)),
          if (note != null) ...[
            const SizedBox(height: 4),
            Text(note!, style: const TextStyle(color: Manga.muted, fontSize: 12)),
          ],
        ]),
      );
}

/// Сезон этой партии из сохранённого мира.
Season? seasonOfRun(String mod, String title, String text, String headline) {
  final rule = seasonRule(mod);
  if (rule == null) return null;
  return Season(
    week: '',
    mod: mod,
    title: title.isEmpty ? rule.title : title,
    text: text.isEmpty ? rule.text : text,
    headline: headline,
  );
}
