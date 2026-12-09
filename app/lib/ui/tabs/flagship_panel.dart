import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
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
          tr('ФЛАГМАНСКИЙ ПРОДУКТ · витрина приложений откроется в эпоху «${eraTitles[productEra]}».', 'FLAGSHIP PRODUCT · the app store opens in the ${eraTitles[productEra]} era.'),
          style: Manga.label,
        ),
      );
    }
    final game = GameScope.of(context);
    final active = activeProduct(w);
    final numbers = w.params.numbers != NumberVisibility.hidden;
    final wait = productCooldownLeft(w);
    final cost = productSwitchCost(w);
    final waitLine = wait > 0 ? tr('Сменить продукт можно через $wait дн.', 'You can switch products in $wait d.') : tr('Можно сменить за 💰${cost.round()}.', 'Switch for 💰${cost.round()}.');
    // причина запрета видна без подсказки: общая для всех — одной строкой,
    // своя у продукта — под ним
    final blockers = {
      for (final p in products)
        if (active?.id != p.id) p.id: productBlocker(w, p.id),
    };
    final common = blockers.values.toSet().length == 1 ? blockers.values.first : null;
    return MangaPanel(
      shadow: Manga.teal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('ФЛАГМАНСКИЙ ПРОДУКТ', 'FLAGSHIP PRODUCT'), style: Manga.label),
          const SizedBox(height: 6),
          if (active == null)
            Text(
              tr('Витрина приложений открыта. Выберите одно приложение для людей: оно меняет доход и то, о чём чаще рассказывают события.', 'The app store is open. Choose one app for people: it changes your income and what events talk about more often.'),
              style: TextStyle(fontSize: 13),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: Text('${active.emoji} ${active.title}', style: Manga.title(19)),
                ),
                Semantics(
                  label: tr('Рейтинг ${w.productRating.toStringAsFixed(1)} из 5', 'Rating ${w.productRating.toStringAsFixed(1)} of 5'),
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
              tr('В день: ${productEffectNow(w, numbers: numbers)}', 'Per day: ${productEffectNow(w, numbers: numbers)}'),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            Text(
              waitLine,
              style: const TextStyle(fontSize: 12, color: Manga.muted),
            ),
          ],
          if (common != null && (active == null || common != waitLine))
            Text(
              common,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Manga.danger),
            ),
          const SizedBox(height: 8),
          for (final p in products)
            _ProductTile(
              p: p,
              active: active?.id == p.id,
              blocker: blockers[p.id],
              showReason: blockers[p.id] != common,
              action: active == null ? tr('Запустить', 'Launch') : tr('Сменить', 'Switch'),
              hint: active == null ? tr('Запустить «${p.title}»', 'Launch "${p.title}"') : tr('Сменить на «${p.title}» за 💰${cost.round()}', 'Switch to "${p.title}" for 💰${cost.round()}'),
              onLaunch: () => game.launch(p.id),
            ),
          Text(
            tr('Рейтинг 1–5★ меняется каждый день: его поднимают свободная ⚡, точность (мало 🧠) и подходящие продукту характеристики ядра. Чем выше рейтинг, тем больше доход.', 'Rating 1–5★ changes daily: free ⚡, accuracy (low 🧠) and core traits that suit the product raise it. The higher the rating, the more income.'),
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

  /// Своя причина запрета под продуктом (общая уже написана над списком).
  final bool showReason;
  final String action;
  final String hint;
  final VoidCallback onLaunch;

  const _ProductTile({
    required this.p,
    required this.active,
    required this.blocker,
    this.showReason = true,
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
                // причина запрета видна сразу: на телефоне подсказку серой
                // кнопки никто не найдёт
                if (!active && showReason && blocker != null)
                  Text(
                    blocker!,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Manga.danger),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (active)
            Padding(
              padding: EdgeInsets.only(top: 4),
              child: Tag(tr('РАБОТАЕТ', 'RUNNING')),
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
