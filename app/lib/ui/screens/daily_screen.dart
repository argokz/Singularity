import 'package:material_ui/material_ui.dart';

import '../../core/content/daily.dart';
import '../../core/content/name_filter.dart';
import '../../core/l10n.dart';
import '../../main.dart';
import '../manga.dart';

/// «Мир дня»: правило дня, одна попытка и таблица лидеров.
class DailyScreen extends StatefulWidget {
  const DailyScreen({super.key});

  @override
  State<DailyScreen> createState() => _DailyScreenState();
}

class _DailyScreenState extends State<DailyScreen> {
  final _name = TextEditingController(text: tr('ВОСХОД', 'VOSKHOD'));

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
        title: Text(tr('МИР ДНЯ · $date', 'WORLD OF THE DAY · $date'), style: Manga.title(18, color: Manga.acid)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (game.dailyLastScore != null) ...[
            MangaPanel(
              color: Manga.acid,
              child: Column(children: [
                Text(tr('ВАШ РЕЗУЛЬТАТ', 'YOUR RESULT'), style: Manga.label),
                Text('${game.dailyLastScore}', style: Manga.title(44)),
                if (board?.me != null) Text(tr('место ${board!.me!.rank}', 'rank ${board.me!.rank}'), style: Manga.title(18)),
                if (result != null && !result.sent)
                  Text(
                    game.api.configured
                        ? tr('Результат сохранён на устройстве. Отправим его в таблицу, когда сервер ответит.', 'Result saved on this device. We\'ll send it to the table when the server responds.')
                        : tr('Результат сохранён на устройстве. В таблицу он попадёт, когда игра подключится к серверу.', 'Result saved on this device. It will reach the table once the game connects to the server.'),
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
              Text(tr('ПРАВИЛО ДНЯ', 'RULE OF THE DAY'), style: Manga.label),
              const SizedBox(height: 4),
              Text(mod.title, style: Manga.title(22)),
              Text(mod.text),
              const SizedBox(height: 10),
              Text(
                tr('Один мир на всех игроков. Одна попытка в день, сложность «Инженер». Цель — пройти «Гараж» и «Стартап». Очки: главы, доля мира и скорость.', 'One world for all players. One attempt per day, "Engineer" difficulty. Goal — clear "Garage" and "Startup". Points: chapters, world share and speed.'),
                style: TextStyle(fontSize: 13, color: Manga.muted),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          if (game.dailyAvailable) ...[
            Text(tr('ИМЯ ВАШЕГО ИИ', 'YOUR AI\'S NAME'), style: Manga.label),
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
            MangaButton(tr('ИГРАТЬ', 'PLAY'), expand: true, fontSize: 22, icon: Icons.bolt, onPressed: () {
              if (isCoreNameBlocked(_name.text)) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(coreNameRejectedHint)));
                return;
              }
              game.startDaily(_name.text);
            }),
          ] else
            Text(
              played ? tr('Сегодня вы уже сыграли. Новый мир дня — завтра.', 'You\'ve already played today. A new world of the day — tomorrow.') : tr('Сначала закончите текущую партию.', 'Finish your current run first.'),
              style: Manga.title(15),
            ),
          const SizedBox(height: 20),
          Text(tr('ТАБЛИЦА ДНЯ', 'DAILY TABLE'), style: Manga.label),
          const SizedBox(height: 6),
          if (board == null && !game.api.configured)
            Text(tr('Таблица появится, когда игра подключится к серверу.', 'The table will appear once the game connects to the server.'), style: TextStyle(color: Manga.muted))
          else if (board == null && game.dailyBoardFailed) ...[
            Text(tr('Таблица сейчас недоступна.', 'The table is unavailable right now.'), key: Key('daily-board-failed'), style: TextStyle(color: Manga.muted)),
            const SizedBox(height: 8),
            MangaButton(tr('ПОВТОРИТЬ', 'RETRY'), key: const Key('daily-retry'), icon: Icons.refresh, onPressed: game.refreshDailyBoard),
          ] else if (board == null)
            Text(tr('Загружаем таблицу…', 'Loading the table…'), style: TextStyle(color: Manga.muted))
          else if (board.top.isEmpty)
            Text(
              played ? tr('В таблице дня пока нет результатов.', 'No results in the daily table yet.') : tr('Сегодня ещё никто не сыграл. Будьте первым!', 'Nobody has played today yet. Be the first!'),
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
            Text(tr('… вы на ${board.me!.rank} месте (${board.me!.score})', '… you are #${board.me!.rank} (${board.me!.score})'), style: Manga.title(14)),
        ],
      ),
      ),
    );
  }
}
