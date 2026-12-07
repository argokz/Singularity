import 'package:material_ui/material_ui.dart';

import '../../core/activities/route_case.dart';
import '../../core/activities/training_puzzles.dart';
import '../../core/models.dart';
import '../../main.dart';
import '../../services/game_audio.dart';
import '../manga.dart';

/// «Сшивка журнала» в «Деле агента»: сначала разложить полоски журнала
/// по времени, потом найти остановку, которой нет в отчёте диспетчера.
class RouteCaseScreen extends StatefulWidget {
  const RouteCaseScreen({super.key});

  @override
  State<RouteCaseScreen> createState() => _RouteCaseScreenState();
}

enum _Step { sort, find, done }

class _RouteCaseScreenState extends State<RouteCaseScreen> {
  late final RouteCaseLog _log;
  late final StripPuzzle _puzzle;
  late final String _agent;
  late final Gender _gender;
  late final String _route;
  _Step _step = _Step.sort;
  String? _feedback;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final game = GameScope.read(context);
    final w = game.world!;
    final c = w.routeCase!;
    // проверка ведомостей: мотив подхватывают пульсирующие струнные
    game.audio.play(motifCue(MotifMoment.caseCheck));
    _log = RouteCaseLog.of(w, c);
    _puzzle = routeCasePuzzle(w, c);
    _agent = c.agentName;
    _gender = c.agentGender;
    _route = eveningRouteTitle(w);
  }

  int get _inPlace => [
    for (var i = 0; i < _puzzle.count; i++)
      if (_puzzle.inPlace(i)) i,
  ].length;

  void _tap(int position) {
    if (_busy) return;
    switch (_step) {
      case _Step.sort:
        setState(() {
          _puzzle.tap(position);
          _feedback = null;
          if (_puzzle.solved) {
            _step = _Step.find;
            GameScope.read(context).audio.play(GameCue.hit);
          }
        });
      case _Step.find:
        _pick(position);
      case _Step.done:
        break;
    }
  }

  void _hint() {
    if (_step != _Step.sort || _busy) return;
    setState(() {
      _puzzle.hint();
      if (_puzzle.solved) {
        _step = _Step.find;
        GameScope.read(context).audio.play(GameCue.hit);
      }
    });
  }

  Future<void> _pick(int position) async {
    final game = GameScope.read(context);
    final stop = _log.stops[_puzzle.order[position]];
    if (_puzzle.order[position] != _log.missing) {
      game.audio.play(GameCue.miss);
      setState(
        () => _feedback =
            '«$stop» в отчёте есть. Найдите остановку, которой там нет.',
      );
      return;
    }
    setState(() => _busy = true);
    final result = await game.submitRouteCase(
      List.of(_puzzle.order),
      position,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result.ok) {
        _step = _Step.done;
        _feedback = null;
      } else {
        _feedback = result.message;
      }
    });
  }

  String get _intro => switch (_step) {
    _Step.sort =>
      'Журнал вечернего рейса порвался на полоски. Коснитесь двух полосок — '
          'они поменяются местами. Разложите их по времени: сверху самое раннее.',
    _Step.find =>
      'Журнал сшит! Сравните его с отчётом диспетчера. Какой остановки '
          'там нет? Коснитесь её в журнале.',
    _Step.done => '',
  };

  Widget _sheet() => MangaPanel(
    color: Manga.graphite,
    shadow: Manga.pulse,
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('ОТЧЁТ ДИСПЕТЧЕРА', style: Manga.title(15, color: Manga.acid)),
        const SizedBox(height: 4),
        Text(
          _log.report.join(' → '),
          style: const TextStyle(color: Manga.paper, fontSize: 15),
        ),
        const SizedBox(height: 6),
        Text(
          'В ведомости водителя остановок: ${_log.count}. В отчёте: ${_log.count - 1}.',
          style: const TextStyle(color: Manga.paper, fontSize: 13),
        ),
      ],
    ),
  );

  Widget _strip(int position) {
    final id = _puzzle.order[position];
    final chosen = _puzzle.selected == position;
    final sorted = _step != _Step.sort;
    final found = _step == _Step.done && id == _log.missing;
    final color = found
        ? Manga.acid
        : chosen
        ? Manga.acid
        : sorted
        ? Manga.teal
        : Manga.paper;
    return Padding(
      key: ValueKey('case-strip-$position'),
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        button: true,
        label:
            'Полоска ${position + 1}: ${_log.time(id)}, ${_log.stops[id]}'
            '${chosen ? ', выбрана' : ''}',
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          transform: Matrix4.translationValues(chosen ? 10 : 0, 0, 0),
          child: Material(
            color: color,
            child: InkWell(
              onTap: _busy || _step == _Step.done ? null : () => _tap(position),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(
                      found ? Icons.location_on : Icons.schedule,
                      color: Manga.ink,
                    ),
                    const SizedBox(width: 10),
                    Text(_log.time(id), style: Manga.title(18)),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        _log.stops[id],
                        style: Manga.title(17),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _result() => MangaPanel(
    shadow: Manga.acid,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('ЕСТЬ!', style: Manga.title(30)),
        const SizedBox(height: 6),
        Text(
          'Пропущенная остановка: «${_log.missingStop}».',
          style: Manga.title(16),
        ),
        const SizedBox(height: 4),
        Text('На карте появился маршрут: $_route.'),
        Text(
          '🛡 +${routeCaseMask.round()} · доверие города растёт.',
        ),
        const SizedBox(height: 6),
        Text(
          '«Так и ${g(_gender, 'думал', 'думала')}: остановку просто забыли '
          'вписать», — говорит $_agent.',
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Manga.ink,
    appBar: AppBar(
      title: Text('СШИВКА ЖУРНАЛА', style: Manga.title(20, color: Manga.acid)),
    ),
    body: SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_step == _Step.done) ...[
                _result(),
                const SizedBox(height: 14),
              ] else ...[
                Text(
                  _intro,
                  style: const TextStyle(color: Manga.paper, fontSize: 15),
                ),
                const SizedBox(height: 12),
              ],
              _sheet(),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _step == _Step.sort
                          ? 'На месте: $_inPlace/${_puzzle.count}'
                          : 'ЖУРНАЛ РЕЙСА',
                      style: Manga.title(16, color: Manga.teal),
                    ),
                  ),
                  if (_step == _Step.sort)
                    TextButton.icon(
                      key: const Key('case-hint'),
                      onPressed: _busy ? null : _hint,
                      icon: const Icon(
                        Icons.lightbulb_outline,
                        color: Manga.acid,
                      ),
                      label: const Text(
                        'Подсказка',
                        style: TextStyle(color: Manga.paper),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              for (var i = 0; i < _puzzle.count; i++) _strip(i),
            ],
          ),
        ),
      ),
    ),
    bottomNavigationBar: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 6, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_feedback != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _feedback!,
                    style: const TextStyle(color: Manga.paper),
                  ),
                ),
              ),
            if (_step == _Step.done)
              MangaButton(
                'ГОТОВО',
                expand: true,
                onPressed: () => Navigator.of(context).pop(true),
              ),
          ],
        ),
      ),
    ),
  );
}
