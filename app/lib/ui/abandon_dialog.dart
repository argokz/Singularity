import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import 'manga.dart';

/// Зачем игрок бросает забег: просто бросить или ради нового мира.
enum AbandonFor { quit, newWorld }

/// Простыми словами: что будет, если бросить забег (смерть навсегда —
/// вернуть его нельзя, а в летописи останется проигрыш «Забег брошен»).
Future<bool> confirmAbandon(
  BuildContext context, {
  bool daily = false,
  AbandonFor reason = AbandonFor.quit,
}) async {
  final (title, body, yes) = switch ((daily, reason)) {
    (true, _) => (
      tr('Бросить попытку?', 'Abandon attempt?'),
      tr('Попытка «Мира дня» закончится прямо сейчас. Очки за то, что уже сделано, попадут в таблицу дня. Второй попытки сегодня не будет.', 'The World of the Day attempt ends right now. Points for what you have done go to the daily table. There is no second attempt today.'),
      tr('Бросить попытку', 'Abandon attempt'),
    ),
    (false, AbandonFor.newWorld) => (
      tr('Начать новый мир?', 'Start a new world?'),
      tr('Сейчас у вас есть незаконченный забег. Если начать новый мир, этот забег закончится и останется в летописи проигрышем: «Забег брошен». Вернуться в него будет нельзя.', 'You have an unfinished run. If you start a new world, that run ends and stays in the chronicle as a loss: "Run abandoned". You cannot go back to it.'),
      tr('Бросить и начать', 'Abandon and start'),
    ),
    (false, AbandonFor.quit) => (
      tr('Бросить забег?', 'Abandon run?'),
      tr('Этот мир закончится прямо сейчас. В летописи он останется проигрышем: «Забег брошен». Вернуться в него будет нельзя.\n\nХотите просто отдохнуть? Нажмите «В главное меню» — забег сохранится.', 'This world ends right now. It stays in the chronicle as a loss: "Run abandoned". You cannot go back to it.\n\nJust want a break? Tap "Main menu" — the run will be saved.'),
      tr('Бросить забег', 'Abandon run'),
    ),
  };
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Manga.paper,
      scrollable: true,
      shape: const RoundedRectangleBorder(
        side: BorderSide(color: Manga.ink, width: 3),
      ),
      title: Text(title, style: Manga.title(22)),
      content: Text(body, style: const TextStyle(fontSize: 15, height: 1.3)),
      actions: [
        TextButton(
          key: const Key('abandon-cancel'),
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(reason == AbandonFor.newWorld && !daily ? tr('Отмена', 'Cancel') : tr('Играть дальше', 'Keep playing')),
        ),
        TextButton(
          key: const Key('abandon-confirm'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(yes, style: const TextStyle(color: Manga.danger, fontWeight: FontWeight.w800)),
        ),
      ],
    ),
  );
  return ok == true;
}
