import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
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
            describeEffects(effects).isNotEmpty ? describeEffects(effects) : tr('Без наград и без штрафов.', 'No rewards and no penalties.'),
            textAlign: TextAlign.center,
            style: Manga.title(18, color: Manga.paper),
          ),
          const SizedBox(height: 20),
          MangaButton(tr('ГОТОВО', 'DONE'), onPressed: () => Navigator.of(context).pop()),
        ],
      );
}

/// Шапка быстрой мини-игры: попадания ✔, промахи ✘ и остаток времени.
/// Значки различаются формой, а не только цветом; при крупном шрифте
/// счёт ужимается, но время справа видно всегда.
class HitMissBar extends StatelessWidget {
  final int hits;
  final int misses;
  final double secondsLeft;
  const HitMissBar({super.key, required this.hits, required this.misses, required this.secondsLeft});

  @override
  Widget build(BuildContext context) => DenseText(
    child: Row(
      children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('✔ $hits', style: Manga.title(20, color: Manga.teal)),
                const SizedBox(width: 16),
                Text('✘ $misses', style: Manga.title(20, color: Manga.danger)),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(tr('${secondsLeft.toStringAsFixed(1)} с', '${secondsLeft.toStringAsFixed(1)} s'), style: Manga.title(20, color: Manga.paper)),
      ],
    ),
  );
}
