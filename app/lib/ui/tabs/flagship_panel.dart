import 'package:material_ui/material_ui.dart';

import '../../core/content/products.dart';
import '../../core/difficulty.dart';
import '../../core/models.dart';
import '../../core/sim/flagship.dart';
import '../../main.dart';
import '../manga.dart';

/// «Витрина приложений» на вкладке «Ядро»: флагманский продукт, его
/// рейтинг у пользователей и что он даёт прямо сейчас.
class FlagshipPanel extends StatelessWidget {
  final WorldState w;
  const FlagshipPanel({super.key, required this.w});

  @override
  Widget build(BuildContext context) {
    if (!productSlotOpen(w)) {
      return MangaPanel(
        shadow: Manga.teal,
        child: Text(
          'ФЛАГМАНСКИЙ ПРОДУКТ · витрина приложений откроется в эпоху «${eraTitles[productEra]}».',
          style: Manga.label,
        ),
      );
    }
    final game = GameScope.of(context);
    final active = activeProduct(w);
    final numbers = w.params.numbers != NumberVisibility.hidden;
    final wait = productCooldownLeft(w);
    final cost = productSwitchCost(w);
    return MangaPanel(
      shadow: Manga.teal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('ФЛАГМАНСКИЙ ПРОДУКТ', style: Manga.label),
          const SizedBox(height: 6),
          if (active == null)
            const Text(
              'Витрина приложений открыта. Выберите одно приложение для людей: '
              'оно меняет доход и то, о чём чаще рассказывают события.',
              style: TextStyle(fontSize: 13),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: Text('${active.emoji} ${active.title}', style: Manga.title(19)),
                ),
                Semantics(
                  label: 'Рейтинг ${w.productRating.toStringAsFixed(1)} из 5',
                  child: ExcludeSemantics(
                    child: Text(
                      '${productStars(w.productRating)}'
                      '${numbers ? ' ${w.productRating.toStringAsFixed(1)}' : ''}',
                      style: Manga.title(16, color: w.productRating < 2.5 ? Manga.danger : Manga.pulse),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'В день: ${productEffectNow(w, numbers: numbers)}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            Text(
              wait > 0 ? 'Сменить продукт можно через $wait дн.' : 'Можно сменить за 💰${cost.round()}.',
              style: const TextStyle(fontSize: 12, color: Manga.muted),
            ),
          ],
          const SizedBox(height: 8),
          for (final p in products)
            _ProductTile(
              p: p,
              active: active?.id == p.id,
              blocker: active?.id == p.id ? null : productBlocker(w, p.id),
              action: active == null ? 'Запустить' : 'Сменить',
              hint: active == null ? 'Запустить «${p.title}»' : 'Сменить на «${p.title}» за 💰${cost.round()}',
              onLaunch: () => game.launch(p.id),
            ),
          const Text(
            'Рейтинг 1–5★ меняется каждый день: его поднимают свободная ⚡, точность (мало 🧠) '
            'и подходящие продукту характеристики ядра. Чем выше рейтинг, тем больше доход.',
            style: TextStyle(fontSize: 12, color: Manga.muted),
          ),
        ],
      ),
    );
  }
}

class _ProductTile extends StatelessWidget {
  final Product p;
  final bool active;
  final String? blocker;
  final String action;
  final String hint;
  final VoidCallback onLaunch;

  const _ProductTile({
    required this.p,
    required this.active,
    required this.blocker,
    required this.action,
    required this.hint,
    required this.onLaunch,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${p.emoji} ${p.title}',
                  style: Manga.title(15, color: active ? Manga.ink : Manga.muted),
                ),
                Text(p.description, style: const TextStyle(fontSize: 12)),
                Text(
                  p.effect,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Manga.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (active)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Tag('РАБОТАЕТ'),
            )
          else
            Tooltip(
              message: blocker ?? hint,
              child: TextButton(
                onPressed: blocker == null ? onLaunch : null,
                child: Text(action),
              ),
            ),
        ],
      ),
    );
  }
}
