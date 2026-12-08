import 'package:material_ui/material_ui.dart';

import '../../core/content/daily.dart';
import '../../core/content/name_filter.dart';
import '../../main.dart';
import '../manga.dart';

/// «Мир дня»: правило дня, одна попытка и таблица лидеров.
class DailyScreen extends StatefulWidget {
  const DailyScreen({super.key});

  @override
  State<DailyScreen> createState() => _DailyScreenState();
}

class _DailyScreenState extends State<DailyScreen> {
  final _name = TextEditingController(text: 'ВОСХОД');

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final date = game.todayDaily;
    final mod = dailyModFor(date);
    final board = game.dailyBoard;
    final played = game.profile.dailyPlayed == date;
    final result = game.dailyToday;
    // системная «Назад» ведёт туда же, куда стрелка: в меню, а не из игры
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) game.leaveDaily();
      },
      child: Scaffold(
      backgroundColor: Manga.paper,
      appBar: AppBar(
        backgroundColor: Manga.ink,
        leading: IconButton(icon: const Icon(Icons.arrow_back, color: Manga.paper), onPressed: game.leaveDaily),
        title: Text('МИР ДНЯ · $date', style: Manga.title(18, color: Manga.acid)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (game.dailyLastScore != null) ...[
            MangaPanel(
              color: Manga.acid,
              child: Column(children: [
                Text('ВАШ РЕЗУЛЬТАТ', style: Manga.label),
                Text('${game.dailyLastScore}', style: Manga.title(44)),
                if (board?.me != null) Text('место ${board!.me!.rank}', style: Manga.title(18)),
                if (result != null && !result.sent)
                  Text(
                    game.api.configured
                        ? 'Результат сохранён на устройстве. Отправим его в таблицу, когда сервер ответит.'
                        : 'Результат сохранён на устройстве. В таблицу он попадёт, когда игра подключится к серверу.',
                    key: const Key('daily-unsent'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13),
                  ),
              ]),
            ),
            const SizedBox(height: 14),
          ],
          MangaPanel(
            shadow: Manga.acid,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('ПРАВИЛО ДНЯ', style: Manga.label),
              const SizedBox(height: 4),
              Text(mod.title, style: Manga.title(22)),
              Text(mod.text),
              const SizedBox(height: 10),
              const Text(
                'Один мир на всех игроков. Одна попытка в день, сложность «Инженер». '
                'Цель — пройти «Гараж» и «Стартап». Очки: главы, доля мира и скорость.',
                style: TextStyle(fontSize: 13, color: Manga.muted),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          if (game.dailyAvailable) ...[
            Text('ИМЯ ВАШЕГО ИИ', style: Manga.label),
            TextField(
              controller: _name,
              maxLength: 24,
              textCapitalization: TextCapitalization.characters,
              style: Manga.title(20),
              decoration: InputDecoration(
                errorText: isCoreNameBlocked(_name.text) ? coreNameRejectedHint : null,
                errorMaxLines: 2,
              ),
              onChanged: (_) => setState(() {}),
            ),
            MangaButton('ИГРАТЬ', expand: true, fontSize: 22, icon: Icons.bolt, onPressed: () {
              if (isCoreNameBlocked(_name.text)) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text(coreNameRejectedHint)));
                return;
              }
              game.startDaily(_name.text);
            }),
          ] else
            Text(
              played ? 'Сегодня вы уже сыграли. Новый мир дня — завтра.' : 'Сначала закончите текущую партию.',
              style: Manga.title(15),
            ),
          const SizedBox(height: 20),
          Text('ТАБЛИЦА ДНЯ', style: Manga.label),
          const SizedBox(height: 6),
          if (board == null && !game.api.configured)
            const Text('Таблица появится, когда игра подключится к серверу.', style: TextStyle(color: Manga.muted))
          else if (board == null && game.dailyBoardFailed) ...[
            const Text('Таблица сейчас недоступна.', key: Key('daily-board-failed'), style: TextStyle(color: Manga.muted)),
            const SizedBox(height: 8),
            MangaButton('ПОВТОРИТЬ', key: const Key('daily-retry'), icon: Icons.refresh, onPressed: game.refreshDailyBoard),
          ] else if (board == null)
            const Text('Загружаем таблицу…', style: TextStyle(color: Manga.muted))
          else if (board.top.isEmpty)
            Text(
              played ? 'В таблице дня пока нет результатов.' : 'Сегодня ещё никто не сыграл. Будьте первым!',
              style: const TextStyle(color: Manga.muted),
            )
          else
            for (final (i, e) in board.top.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  SizedBox(width: 30, child: Text('${i + 1}.', style: Manga.title(15))),
                  Expanded(child: Text(e.name, style: Manga.title(15))),
                  Text('${e.score}', style: Manga.title(15)),
                ]),
              ),
          if (board?.me != null && board!.me!.rank > board.top.length)
            Text('… вы на ${board.me!.rank} месте (${board.me!.score})', style: Manga.title(14)),
        ],
      ),
      ),
    );
  }
}
