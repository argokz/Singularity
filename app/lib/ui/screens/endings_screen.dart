import 'package:material_ui/material_ui.dart';

import '../../core/content/endings.dart';
import '../../core/l10n.dart';
import '../../main.dart';
import '../../services/save_service.dart';
import '../manga.dart';

/// Коллекция концовок профиля: открытые — с названием, неизвестные — «???»
/// с расплывчатой подсказкой, секретная — «???» без подсказки.
class EndingsScreen extends StatelessWidget {
  const EndingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final profile = GameScope.of(context).profile;
    return Scaffold(
      backgroundColor: Manga.ink,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: EndingsCollection(profile: profile),
          ),
        ),
      ),
    );
  }
}

class EndingsCollection extends StatelessWidget {
  final Profile profile;
  const EndingsCollection({super.key, required this.profile});

  @override
  Widget build(BuildContext context) {
    final found = profile.endings.map(normalizeEndingId).toSet();
    final times = <String, int>{};
    for (final h in profile.history) {
      if (h.ending.isEmpty) continue;
      final id = normalizeEndingId(h.ending);
      times[id] = (times[id] ?? 0) + 1;
    }
    Widget section(String title, Iterable<EndingDef> defs) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 14),
            Text(title, style: Manga.label.copyWith(color: Manga.acid)),
            const SizedBox(height: 8),
            for (final d in defs)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _EndingTile(def: d, found: found.contains(d.id), times: times[d.id] ?? 0),
              ),
          ],
        );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(children: [
          IconButton(
            tooltip: tr('Назад', 'Back'),
            icon: const Icon(Icons.arrow_back, color: Manga.paper),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Text(tr('КОНЦОВКИ · ${endingsFound(found)} / $endingsTotal', 'ENDINGS · ${endingsFound(found)} / $endingsTotal'),
                style: Manga.title(24, color: Manga.acid)),
          ),
        ]),
        const SizedBox(height: 6),
        Text(
          tr('Финал зависит от характера ядра и от ваших решений. Если они расходятся, ядро в конце поступает по-своему.', 'The finale depends on the core\'s character and on your decisions. If they disagree, the core acts its own way in the end.'),
          style: TextStyle(color: Manga.paper, fontSize: 14, height: 1.35),
        ),
        section(tr('ПОБЕДЫ', 'VICTORIES'), endingDefs.where((d) => d.won)),
        section(tr('ЭПИЛОГИ ПОРАЖЕНИЙ', 'DEFEAT EPILOGUES'), endingDefs.where((d) => !d.won)),
      ],
    );
  }
}

class _EndingTile extends StatelessWidget {
  final EndingDef def;
  final bool found;
  final int times;
  const _EndingTile({required this.def, required this.found, required this.times});

  @override
  Widget build(BuildContext context) {
    // секретная концовка до открытия не выдаёт даже подсказку
    final hint = def.secret && !found ? '' : def.hint;
    final secretLook = def.secret && found;
    return MangaPanel(
      key: ValueKey('ending_tile_${def.id}'),
      color: found ? (secretLook ? Manga.graphite : Manga.white) : Manga.graphite,
      shadow: found ? (secretLook ? Manga.teal : Manga.acid) : Manga.muted,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(
              found ? def.title : '???',
              style: Manga.title(18, color: found ? (secretLook ? Manga.teal : Manga.ink) : Manga.paper),
            ),
          ),
          if (found && times > 0)
            Text('×$times', style: Manga.title(14, color: secretLook ? Manga.teal : Manga.pulse)),
          if (!found) const Icon(Icons.lock_outline, color: Manga.muted, size: 18),
        ]),
        if (hint.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(hint,
              style: TextStyle(
                  color: found ? (secretLook ? Manga.paper : Manga.ink) : Manga.muted, fontSize: 13, height: 1.3)),
        ],
      ]),
    );
  }
}
