import 'package:material_ui/material_ui.dart';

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
      'Бросить попытку?',
      'Попытка «Мира дня» закончится прямо сейчас. Очки за то, что уже сделано, '
          'попадут в таблицу дня. Второй попытки сегодня не будет.',
      'Бросить попытку',
    ),
    (false, AbandonFor.newWorld) => (
      'Начать новый мир?',
      'Сейчас у вас есть незаконченный забег. Если начать новый мир, этот забег '
          'закончится и останется в летописи проигрышем: «Забег брошен». '
          'Вернуться в него будет нельзя.',
      'Бросить и начать',
    ),
    (false, AbandonFor.quit) => (
      'Бросить забег?',
      'Этот мир закончится прямо сейчас. В летописи он останется проигрышем: '
          '«Забег брошен». Вернуться в него будет нельзя.\n\n'
          'Хотите просто отдохнуть? Нажмите «В главное меню» — забег сохранится.',
      'Бросить забег',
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
          child: Text(reason == AbandonFor.newWorld && !daily ? 'Отмена' : 'Играть дальше'),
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
