import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../manga.dart';

/// Итог мини-игры: крупная надпись и эффекты.
class ActivityResult extends StatelessWidget {
  final String headline;
  final String subtitle;
  final Effects effects;
  final bool good;
  const ActivityResult(
      {super.key, required this.headline, required this.subtitle, required this.effects, required this.good});

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Transform.rotate(
            angle: -0.06,
            child: Text(headline, style: Manga.title(42, color: good ? Manga.acid : Manga.danger)),
          ),
          const SizedBox(height: 10),
          Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(color: Manga.paper, fontSize: 15)),
          const SizedBox(height: 10),
          Text(
            describeEffects(effects).isNotEmpty ? describeEffects(effects) : 'Без наград и без штрафов.',
            textAlign: TextAlign.center,
            style: Manga.title(18, color: Manga.paper),
          ),
          const SizedBox(height: 20),
          MangaButton('ГОТОВО', onPressed: () => Navigator.of(context).pop()),
        ],
      );
}
