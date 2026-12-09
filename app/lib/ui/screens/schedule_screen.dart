import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../core/sim/schedule.dart';
import '../../main.dart';
import '../manga.dart';

List<String> get _dayNames => [tr('Пн', 'Mon'), tr('Вт', 'Tue'), tr('Ср', 'Wed'), tr('Чт', 'Thu'), tr('Пт', 'Fri'), tr('Сб', 'Sat'), tr('Вс', 'Sun')];

String hhmm(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

/// Расписание: когда мир живёт. Вне окон мир заморожен и уведомлений нет.
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  late List<PlayWindow> _windows;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _windows = [...GameScope.read(context).profile.schedule.windows];
  }

  Future<int?> _pickTime(int minute) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    return t == null ? null : t.hour * 60 + t.minute;
  }

  void _update(int i, PlayWindow w) => setState(() => _windows[i] = w);

  @override
  Widget build(BuildContext context) {
    final game = GameScope.read(context);
    final valid = _windows.where((w) => w.isValid).isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Manga.ink,
        foregroundColor: Manga.paper,
        title: Text(tr('КОГДА ЖИВЁТ МИР', 'WHEN THE WORLD LIVES'), style: Manga.title(20, color: Manga.acid)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            tr('Внутри этих окон мир идёт в реальном времени: события приходят уведомлениями, дедлайны тикают. Вне окон мир замирает — можно спокойно спать, учиться и жить.', 'Inside these windows the world runs in real time: events arrive as notifications, deadlines tick. Outside them the world freezes — you can sleep, study and live in peace.'),
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < _windows.length; i++) ...[
            MangaPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var d = 1; d <= 7; d++)
                        FilterChip(
                          label: Text(_dayNames[d - 1]),
                          selected: _windows[i].weekdays.contains(d),
                          selectedColor: Manga.acid,
                          side: const BorderSide(color: Manga.ink, width: 2),
                          shape: const RoundedRectangleBorder(),
                          onSelected: (on) {
                            final days = {..._windows[i].weekdays};
                            on ? days.add(d) : days.remove(d);
                            _update(
                                i,
                                PlayWindow(
                                    weekdays: days,
                                    startMinute: _windows[i].startMinute,
                                    endMinute: _windows[i].endMinute));
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: MangaButton(tr('с ${hhmm(_windows[i].startMinute)}', 'from ${hhmm(_windows[i].startMinute)}'),
                            color: Manga.paper, fontSize: 16, onPressed: () async {
                          final m = await _pickTime(_windows[i].startMinute);
                          if (m != null) {
                            _update(
                                i,
                                PlayWindow(
                                    weekdays: _windows[i].weekdays,
                                    startMinute: m,
                                    endMinute: _windows[i].endMinute));
                          }
                        }),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: MangaButton(tr('до ${hhmm(_windows[i].endMinute)}', 'until ${hhmm(_windows[i].endMinute)}'),
                            color: Manga.paper, fontSize: 16, onPressed: () async {
                          final m = await _pickTime(_windows[i].endMinute);
                          if (m != null) {
                            _update(
                                i,
                                PlayWindow(
                                    weekdays: _windows[i].weekdays,
                                    startMinute: _windows[i].startMinute,
                                    endMinute: m == 0 ? 24 * 60 : m));
                          }
                        }),
                      ),
                      IconButton(
                        tooltip: tr('Удалить окно', 'Delete window'),
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => setState(() => _windows.removeAt(i)),
                      ),
                    ],
                  ),
                  if (!_windows[i].isValid)
                    Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(tr('Выберите дни, а конец должен быть позже начала.', 'Pick the days, and the end must be later than the start.'),
                          style: TextStyle(color: Manga.danger, fontWeight: FontWeight.w700)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          MangaButton(tr('+ ДОБАВИТЬ ОКНО', '+ ADD WINDOW'),
              color: Manga.teal,
              expand: true,
              onPressed: () => setState(() => _windows.add(const PlayWindow(
                  weekdays: {6, 7}, startMinute: 11 * 60, endMinute: 13 * 60)))),
          const SizedBox(height: 24),
          MangaButton(
            tr('СОХРАНИТЬ', 'SAVE'),
            expand: true,
            fontSize: 20,
            onPressed: valid
                ? () async {
                    await game.setSchedule(PlaySchedule(_windows.where((w) => w.isValid).toList()));
                    await game.notifications.requestPermission();
                    if (context.mounted) Navigator.of(context).pop();
                  }
                : null,
          ),
        ],
      ),
    );
  }
}
