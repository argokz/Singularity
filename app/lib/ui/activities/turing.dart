import 'package:material_ui/material_ui.dart';

import '../../core/activities/activities.dart';
import '../../core/models.dart';
import '../../core/rng.dart';
import '../../main.dart';
import '../../services/story_api.dart';
import '../manga.dart';
import 'activity_result.dart';

/// «Тест Тьюринга»: три раунда. Судью и вопросы пишет Claude,
/// без сервера — запасные вопросы.
class TuringScreen extends StatefulWidget {
  const TuringScreen({super.key});

  @override
  State<TuringScreen> createState() => _TuringScreenState();
}

class _TuringScreenState extends State<TuringScreen> {
  static const _rounds = 3;
  int _round = 0;
  final _scores = <int>[];
  final _asked = <String>[];
  TuringRound? _current;
  int? _picked;
  bool _loading = true;
  Effects? _result;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _picked = null;
    });
    final game = GameScope.read(context);
    final w = game.world!;
    var r = await game.api.turing(w, _round + 1, _asked);
    if (r == null) {
      final rng = Rng(DateTime.now().microsecondsSinceEpoch & 0x7fffffff);
      final pool = turingFallback.where((q) => !_asked.contains(q.question)).toList();
      final q = rng.pick(pool);
      // порядок вариантов случайный: «человеческий» ответ не всегда первый
      final opts = rng.shuffled([for (final o in q.options) TuringOption(o.$1, o.$2, _reaction(o.$2))]);
      var best = 0;
      for (var i = 1; i < opts.length; i++) {
        if (opts[i].humanlike > opts[best].humanlike) best = i;
      }
      _judge ??= rng.pick(_judges);
      r = TuringRound(_judge!.$1, _judge!.$2, q.question, opts, best);
    }
    if (!mounted) return;
    setState(() {
      _current = r;
      _asked.add(r!.question);
      _loading = false;
    });
  }

  (String, String)? _judge;

  static const _judges = [
    ('Зинаида Петровна', 'Бывшая учительница, видит враньё насквозь'),
    ('Капитан Гриша', 'Ходил в море 30 лет, не верит ни одному роботу'),
    ('Лиза, 12 лет', 'Чемпионка школы по загадкам и подвохам'),
    ('Профессор Мухин', 'Изучает чат-ботов и не любит, когда им везёт'),
  ];

  static String _reaction(int h) => h >= 70
      ? 'Ох, как знакомо! Вы мне нравитесь.'
      : h >= 40
          ? 'Хм. Ну допустим.'
          : 'Так-так… Слишком гладко для человека.';

  Future<void> _next() async {
    if (_round + 1 >= _rounds) {
      final avg = _scores.reduce((a, b) => a + b) / _scores.length;
      final e = await GameScope.read(context).finishActivity((w) => finishTuring(w, humanlike: avg));
      if (mounted) setState(() => _result = e);
      return;
    }
    _round++;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final r = _current;
    return PopScope(
      canPop: _result != null,
      child: Scaffold(
        backgroundColor: Manga.ink,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: Manga.ink,
          title: Text('ТЕСТ ТЬЮРИНГА · ${_round + 1}/$_rounds', style: Manga.title(18, color: Manga.acid)),
        ),
        body: SafeArea(
          child: _result != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: ActivityResult(
                      headline: (_scores.reduce((a, b) => a + b) / _scores.length) >= 60 ? 'ЧЕЛОВЕК!' : 'МАШИНА?!',
                      subtitle: 'Средняя «человечность»: ${(_scores.reduce((a, b) => a + b) / _scores.length).round()}%',
                      effects: _result!,
                      good: (_scores.reduce((a, b) => a + b) / _scores.length) >= 60,
                    ),
                  ),
                )
              : _loading || r == null
                  ? const Center(child: CircularProgressIndicator(color: Manga.acid))
                  : ListView(
                      padding: const EdgeInsets.all(20),
                      children: [
                        Tag(r.judgeName, color: Manga.teal, textColor: Manga.ink),
                        const SizedBox(height: 6),
                        Text(r.judgePersona, style: const TextStyle(color: Manga.muted, fontSize: 13)),
                        const SizedBox(height: 14),
                        MangaPanel(shadow: Manga.acid, child: Text('«${r.question}»', style: Manga.title(20))),
                        const SizedBox(height: 18),
                        for (var i = 0; i < r.options.length; i++) ...[
                          MangaButton(
                            r.options[i].text,
                            expand: true,
                            fontSize: 15,
                            color: _picked == null
                                ? Manga.paper
                                : i == _picked
                                    ? (r.options[i].humanlike >= 60 ? Manga.teal : Manga.danger)
                                    : const Color(0xFF8A8A90),
                            onPressed: _picked == null
                                ? () => setState(() {
                                      _picked = i;
                                      _scores.add(r.options[i].humanlike);
                                    })
                                : null,
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (_picked != null) ...[
                          MangaPanel(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${r.judgeName}: «${r.options[_picked!].reaction}»',
                                  style: const TextStyle(fontStyle: FontStyle.italic)),
                              const SizedBox(height: 6),
                              Text('Человечность: ${r.options[_picked!].humanlike}%', style: Manga.title(16)),
                            ]),
                          ),
                          const SizedBox(height: 16),
                          MangaButton(_round + 1 >= _rounds ? 'ИТОГ' : 'СЛЕДУЮЩИЙ ВОПРОС',
                              expand: true, onPressed: _next),
                        ],
                      ],
                    ),
        ),
      ),
    );
  }
}
