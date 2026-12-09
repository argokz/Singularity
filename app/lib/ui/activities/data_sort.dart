import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/activities/activities.dart';
import '../../core/l10n.dart';
import '../../core/models.dart';
import '../../core/rng.dart';
import '../../main.dart';
import '../../services/game_audio.dart';
import '../manga.dart';
import 'activity_result.dart';
import 'activity_pause.dart';

/// «Сортировка данных»: смахни карточку вправо — в обучение, влево — в корзину.
class DataSortScreen extends StatefulWidget {
  const DataSortScreen({super.key});

  @override
  State<DataSortScreen> createState() => _DataSortScreenState();
}

class _DataSortScreenState extends State<DataSortScreen> with PauseInBackground<DataSortScreen> {
  static const _seconds = 25;
  late final bool _tricky = (GameScope.read(context).world?.era.index ?? 0) >= trickySortEra.index;
  late final List<DataCard> _deck =
      dealDataCards(Rng(DateTime.now().microsecondsSinceEpoch & 0x7fffffff), 24, tricky: _tricky);

  /// Первая ошибка раунда — коротко разобрать её в итоге.
  DataCard? _firstMistake;
  int _index = 0;
  int _correct = 0;
  int _wrong = 0;
  double _drag = 0;
  int _left = _seconds * 10;
  Timer? _timer;
  Effects? _result;
  String? _flash;

  bool _started = false;
  VoidCallback? _restoreTheme;

  @override
  void initState() {
    super.initState();
    watchLifecycle();
  }

  /// Таймер идёт только после «Старт»: правила можно спокойно прочитать.
  bool _starting = false;

  /// «Старт» списывает попытку; таймер идёт только после него.
  Future<void> _start() async {
    if (_started || _finishing || _starting) return;
    _starting = true;
    final game = GameScope.read(context);
    final ok = await game.startActivity(Activity.dataSort);
    _starting = false;
    if (!mounted) return;
    if (!ok) {
      Navigator.of(context).pop();
      return;
    }
    _restoreTheme = game.audio.useTheme(MusicTheme.action);
    setState(() => _started = true);
    _runTimer();
  }

  void _runTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_result != null || suspended) return;
      setState(() => _left--);
      if (_left <= 0) _finish();
    });
  }

  @override
  bool get roundRunning => _started && _result == null && !_finishing;

  @override
  void suspendRound() => _timer?.cancel();

  @override
  void resumeRound() {
    if (roundRunning) _runTimer();
  }

  /// «Выйти» до «Старта» — бесплатно; после — итог по сделанному.
  void _exit() {
    if (_result != null || _finishing || _starting) return;
    if (!_started) {
      GameScope.read(context).leaveActivity();
      Navigator.of(context).pop();
      return;
    }
    _finish();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _restoreTheme?.call();
    super.dispose();
  }

  void _answer(bool keep) {
    if (_result != null || _finishing || suspended || _index >= _deck.length) return;
    final card = _deck[_index];
    final right = card.useful == keep;
    GameScope.read(context).audio.play(right ? GameCue.hit : GameCue.miss);
    if (!right) _firstMistake ??= card;
    setState(() {
      right ? _correct++ : _wrong++;
      _flash = right ? '✔' : '✘';
      _index++;
      _drag = 0;
    });
    if (_index >= _deck.length) _finish();
  }

  /// Итог засчитывается ровно один раз (таймер, последний ход и «назад»
  /// могут сработать одновременно).
  bool _finishing = false;

  Future<void> _finish() async {
    if (_result != null || _finishing) return;
    _finishing = true;
    _timer?.cancel();
    _restoreTheme?.call();
    final e = await GameScope.read(context)
        .finishActivity((w) => finishDataSort(w, correct: _correct, wrong: _wrong));
    if (mounted) setState(() => _result = e);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _result != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _exit();
      },
      child: Scaffold(
        backgroundColor: Manga.ink,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: Manga.ink,
          actions: [
            if (_result == null)
              TextButton(
                onPressed: _finishing ? null : _exit,
                child: Text(tr('Выйти', 'Exit'), style: TextStyle(color: Manga.paper)),
              ),
          ],
          title: Text(tr('СОРТИРОВКА ДАННЫХ', 'DATA SORTING'), style: Manga.title(18, color: Manga.acid)),
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: _result != null
                ? Center(
                    child: ActivityResult(
                      headline: _correct + _wrong < 6
                          ? tr('МАЛОВАТО…', 'TOO FEW…')
                          : _wrong <= 2
                              ? tr('ЧИСТО!', 'CLEAN!')
                              : tr('ГРЯЗНО…', 'DIRTY…'),
                      subtitle: tr('Верно: $_correct · ошибок: $_wrong', 'Correct: $_correct · mistakes: $_wrong') +
                          switch (_firstMistake) {
                            final c? => tr('\n\nПервая ошибка: «${c.text}» — ${c.mistake}.',
                                '\n\nFirst mistake: "${c.text}": ${c.mistake}.'),
                            null => '',
                          },
                      effects: _result!,
                      good: _wrong <= 2 && _correct + _wrong >= 6,
                    ),
                  )
                : !_started
                    ? _Rules(onStart: _start, tricky: _tricky)
                    : withPauseOverlay(Column(children: [
                    HitMissBar(hits: _correct, misses: _wrong, secondsLeft: _left / 10),
                    const SizedBox(height: 8),
                    InkBar(_left / (_seconds * 10), color: Manga.acid),
                    Expanded(
                      child: Center(
                        child: _index < _deck.length
                            ? GestureDetector(
                                onHorizontalDragUpdate: (d) => setState(() => _drag += d.delta.dx),
                                onHorizontalDragEnd: (_) {
                                  if (_drag.abs() > 80) {
                                    _answer(_drag > 0);
                                  } else {
                                    setState(() => _drag = 0);
                                  }
                                },
                                child: Transform.translate(
                                  offset: Offset(_drag, 0),
                                  child: Transform.rotate(
                                    angle: _drag / 900,
                                    child: SizedBox(
                                      width: 280,
                                      height: 200,
                                      child: MangaPanel(
                                        shadow: _drag > 30
                                            ? Manga.teal
                                            : _drag < -30
                                                ? Manga.danger
                                                : Manga.acid,
                                        // крупный шрифт: текст карточки прокручивается внутри неё
                                        child: FillScroll(
                                          children: [
                                            const Spacer(),
                                            // куда летит карточка — словами, не только цветом тени
                                            if (_drag.abs() > 30)
                                              Text(_drag > 0 ? tr('ОБУЧИТЬ →', 'TRAIN →') : tr('← КОРЗИНА', '← TRASH'),
                                                  style: Manga.title(16,
                                                      color: _drag > 0 ? Manga.teal : Manga.danger)),
                                            Text(_deck[_index].text,
                                                textAlign: TextAlign.center, style: Manga.title(22)),
                                            const Spacer(),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                    if (_flash != null)
                      Text(_flash!,
                          style: Manga.title(28, color: _flash == '✔' ? Manga.teal : Manga.danger)),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                        child: MangaButton(tr('🗑 КОРЗИНА', '🗑 TRASH'),
                            color: Manga.danger, onPressed: () => _answer(false)),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: MangaButton(tr('ОБУЧИТЬ 🧠', 'TRAIN 🧠'),
                            color: Manga.teal, onPressed: () => _answer(true)),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Text(tr('Смахивайте или жмите кнопки. Фейки в обучении портят данные.', 'Swipe or tap the buttons. Fakes in training spoil the data.'),
                        textAlign: TextAlign.center, style: TextStyle(color: Manga.muted, fontSize: 13)),
                  ])),
          ),
        ),
      ),
    );
  }
}

class _Rules extends StatelessWidget {
  final VoidCallback onStart;
  final bool tricky;
  const _Rules({required this.onStart, this.tricky = false});

  @override
  Widget build(BuildContext context) => FillScroll(children: [
        const Spacer(),
        Text(tr('Как играть', 'How to play'), style: Manga.title(24, color: Manga.acid)),
        const SizedBox(height: 14),
        Text(
          tr('На карточках — куски данных из интернета.\nПолезное отправляйте в обучение (вправо), мусор и фейки — в корзину (влево).\nУ вас 25 секунд. Ошибки портят данные.', 'The cards hold scraps of data from the internet.\nSend useful ones to training (right), junk and fakes to the trash (left).\nYou have 25 seconds. Mistakes spoil the data.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: Manga.paper, fontSize: 16, height: 1.4),
        ),
        if (tricky) ...[
          const SizedBox(height: 14),
          Text(
            tr('Теперь в колоде есть похожие карточки. Смотрите на источник, дату и метод.',
                'Now the deck has look-alike cards. Check the source, the date and the method.'),
            key: const Key('sort-tricky-hint'),
            textAlign: TextAlign.center,
            style: TextStyle(color: Manga.acid, fontSize: 15, height: 1.4),
          ),
        ],
        const Spacer(),
        MangaButton(tr('СТАРТ', 'START'), expand: true, fontSize: 22, onPressed: onStart),
      ]);
}

