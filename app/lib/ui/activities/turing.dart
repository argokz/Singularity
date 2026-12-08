import 'package:material_ui/material_ui.dart';

import '../../core/activities/activities.dart';
import '../../core/models.dart';
import '../../core/rng.dart';
import '../../main.dart';
import '../../services/game_audio.dart';
import '../../services/story_api.dart';
import '../manga.dart';
import 'activity_result.dart';

/// Пары кавычек, которыми реплику иногда оборачивают целиком.
const _quotePairs = [('«', '»'), ('„', '“'), ('“', '”'), ('"', '"')];

/// Снимает внешние кавычки, если они оборачивают всю фразу,
/// а не две цитаты подряд («да» и «нет»).
String _unwrapQuotes(String s) {
  var t = s;
  while (true) {
    final pair = _quotePairs.where((p) => t.length >= 2 && t.startsWith(p.$1) && t.endsWith(p.$2)).firstOrNull;
    if (pair == null) return t;
    final inner = t.substring(1, t.length - 1).trim();
    if (pair.$1 != pair.$2) {
      var depth = 0;
      for (final ch in inner.split('')) {
        if (ch == pair.$1) depth++;
        if (ch == pair.$2 && --depth < 0) return t;
      }
    } else if (inner.contains(pair.$1)) {
      return t;
    }
    t = inner;
  }
}

final _letter = RegExp(r'\p{L}', unicode: true);

/// Реакция судьи под ответом: «Зинаида Петровна: «Верю!»».
/// Если реакция уже начинается с имени судьи («Зинаида смеётся: «Вот!»»),
/// она показывается как есть — без второго имени и двойных кавычек;
/// цитаты внутри реплики становятся „лапками“. Пустая реакция — пустая
/// строка (экран её не показывает), а не «Имя: «»».
String turingReactionLine(String judgeName, String reaction) {
  final raw = reaction.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (raw.isEmpty) return '';
  final names = judgeName
      .split(RegExp(r'[^\p{L}-]+', unicode: true))
      .where((w) => w.length >= 2 && w[0] != w[0].toLowerCase());
  for (final n in names) {
    if (raw.startsWith(n) && (raw.length == n.length || !_letter.hasMatch(raw[n.length]))) return raw;
  }
  final speech = _unwrapQuotes(raw).replaceAll('«', '„').replaceAll('»', '“');
  return '$judgeName: «${speech.isEmpty ? raw : speech}»';
}

/// «Тест Тьюринга»: три раунда. Судью и вопросы пишет Claude,
/// без сервера — запасные вопросы.
class TuringScreen extends StatefulWidget {
  const TuringScreen({super.key});

  @override
  State<TuringScreen> createState() => _TuringScreenState();
}

/// Вопрос раунда, который пишет рассказчик: итог и черновик по мере письма.
class _RoundFetch {
  late final Future<TuringRound?> result;
  TuringPreview? draft;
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
  bool _finishing = false;
  bool _aborted = false;
  double _average = 0;
  late final VoidCallback _restoreTheme;

  /// Раунд, которого игрок сейчас ждёт (его черновик виден на экране).
  _RoundFetch? _shown;

  /// Следующий вопрос: рассказчик пишет его, пока игрок отвечает на текущий.
  _RoundFetch? _upcoming;

  @override
  void initState() {
    super.initState();
    _restoreTheme = GameScope.read(context).audio.useTheme(MusicTheme.planning);
    _load();
  }

  @override
  void dispose() {
    _restoreTheme();
    super.dispose();
  }

  _RoundFetch _fetch(int round) {
    final game = GameScope.read(context);
    final f = _RoundFetch();
    f.result = game.api.turing(game.world!, round, List.of(_asked), onPreview: (d) {
      f.draft = d;
      if (mounted && _loading && identical(f, _shown)) setState(() {});
    });
    return f;
  }

  Future<void> _load() async {
    final f = _upcoming ?? _fetch(_round + 1);
    _upcoming = null;
    setState(() {
      _loading = true;
      _picked = null;
      _shown = f;
    });
    var r = await f.result;
    if (!mounted) return;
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
    if (!mounted || _finishing || _aborted) return;
    setState(() {
      _current = r;
      _asked.add(r!.question);
      _loading = false;
      _shown = null;
    });
    if (_round + 1 < _rounds) _upcoming = _fetch(_round + 2);
  }

  (String, String)? _judge;

  static const _judges = [
    ('Зинаида Петровна', 'Бывшая учительница, видит враньё насквозь'),
    ('Капитан Гриша', 'Ходил в море 30 лет, не верит ни одному роботу'),
    ('Лиза, 12 лет', 'Чемпионка школы по загадкам и подвохам'),
    ('Доцент Кнопкин', 'Изучает чат-ботов и ловит их на мелочах'),
  ];

  static String _reaction(int h) => h >= 70
      ? 'Ох, как знакомо! Ты мне нравишься.'
      : h >= 40
          ? 'Хм. Ну допустим.'
          : 'Так-так… Слишком гладко для человека.';

  Future<void> _next() async {
    if (_finishing || _loading) return;
    if (_round + 1 >= _rounds) {
      await _finish(aborted: false);
      return;
    }
    _round++;
    await _load();
  }

  Future<void> _finish({required bool aborted}) async {
    if (_finishing || _result != null) return;
    setState(() {
      _finishing = true;
      _aborted = aborted;
      _average = aborted ? 0 : _scores.reduce((a, b) => a + b) / _scores.length;
    });
    final effects = await GameScope.read(context)
        .finishActivity((w) => finishTuring(w, humanlike: _average));
    if (mounted) setState(() => _result = effects);
  }

  @override
  Widget build(BuildContext context) {
    final r = _current;
    return PopScope(
      canPop: _result != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish(aborted: true);
      },
      child: Scaffold(
        backgroundColor: Manga.ink,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: Manga.ink,
          actions: [
            if (_result == null)
              TextButton(
                onPressed: _finishing ? null : () => _finish(aborted: true),
                child: const Text('Прервать', style: TextStyle(color: Manga.paper)),
              ),
          ],
          title: Text('ТЕСТ ТЬЮРИНГА · ${_round + 1}/$_rounds', style: Manga.title(18, color: Manga.acid)),
        ),
        body: SafeArea(
          child: _result != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: ActivityResult(
                      headline: _aborted ? 'ПРЕРВАНО' : (_average >= 60 ? 'ЧЕЛОВЕК!' : 'МАШИНА?!'),
                      subtitle: _aborted ? 'Попытка засчитана как провал.' : 'Средняя «человечность»: ${_average.round()}% (нужно 60%)',
                      effects: _result!,
                      good: _average >= 60,
                    ),
                  ),
                )
              : _loading || r == null
                  ? (_shown?.draft == null
                      ? const Center(child: CircularProgressIndicator(color: Manga.acid))
                      : _TuringDraft(draft: _shown!.draft!))
                  : ListView(
                      padding: const EdgeInsets.all(20),
                      children: [
                        // плашка по ширине имени: растянутая на весь экран,
                        // она при повороте наезжала на строку описания
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Tag(r.judgeName, color: Manga.teal, textColor: Manga.ink),
                        ),
                        const SizedBox(height: 12),
                        Text(r.judgePersona, style: const TextStyle(color: Manga.paper, fontSize: 13, fontStyle: FontStyle.italic)),
                        const SizedBox(height: 14),
                        MangaPanel(shadow: Manga.acid, child: Text('«${r.question}»', style: Manga.title(20))),
                        const SizedBox(height: 18),
                        for (var i = 0; i < r.options.length; i++) ...[
                          // после ответа все кнопки неактивны: выбранная горит
                          // цветом оценки и с галочкой, остальные приглушены,
                          // но читаются (общий стиль неактивной MangaButton)
                          MangaButton(
                            r.options[i].text,
                            expand: true,
                            fontSize: 15,
                            color: Manga.paper,
                            icon: i == _picked ? Icons.check : null,
                            disabledColor: i == _picked
                                ? (r.options[i].humanlike >= 60 ? Manga.teal : Manga.danger)
                                : null,
                            onPressed: !_finishing && _picked == null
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
                              if (turingReactionLine(r.judgeName, r.options[_picked!].reaction)
                                  case final line when line.isNotEmpty) ...[
                                Text(line, style: const TextStyle(fontStyle: FontStyle.italic)),
                                const SizedBox(height: 6),
                              ],
                              Text('Человечность: ${r.options[_picked!].humanlike}%', style: Manga.title(16)),
                            ]),
                          ),
                          const SizedBox(height: 16),
                          MangaButton(_round + 1 >= _rounds ? 'ИТОГ' : 'СЛЕДУЮЩИЙ ВОПРОС',
                              expand: true, onPressed: _finishing ? null : _next),
                        ],
                      ],
                    ),
        ),
      ),
    );
  }
}

/// Вопрос, который рассказчик ещё дописывает: судья, вопрос с курсором и уже
/// готовые варианты. Отвечать пока нельзя — оценки придут с итогом.
class _TuringDraft extends StatelessWidget {
  final TuringPreview draft;
  const _TuringDraft({required this.draft});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (draft.judgeName.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: Tag(draft.judgeName, color: Manga.teal, textColor: Manga.ink),
          ),
        const SizedBox(height: 12),
        Text(draft.judgePersona, style: const TextStyle(color: Manga.paper, fontSize: 13, fontStyle: FontStyle.italic)),
        const SizedBox(height: 14),
        // курсор — пока пишется вопрос; появились варианты — вопрос дописан
        MangaPanel(
            shadow: Manga.acid,
            child: Text(draft.options.isEmpty ? '«${draft.question} ▍' : '«${draft.question}»',
                style: Manga.title(20))),
        const SizedBox(height: 18),
        for (final o in draft.options) ...[
          MangaButton(o, expand: true, fontSize: 15, color: Manga.paper, onPressed: null),
          const SizedBox(height: 12),
        ],
        const Center(
          child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3, color: Manga.acid)),
        ),
      ],
    );
  }
}
