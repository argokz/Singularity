import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../main.dart';
import '../../services/game_audio.dart';
import '../manga.dart';

/// Мини-игра «Нейро-ритм»: тапай вспыхивающие нейроны.
/// Возвращает качество тренировки 0..1.2 через Navigator.pop.
class NeuroRhythmScreen extends StatefulWidget {
  final String statTitle;
  final int seconds;
  const NeuroRhythmScreen({super.key, required this.statTitle, this.seconds = 8});

  @override
  State<NeuroRhythmScreen> createState() => _NeuroRhythmScreenState();
}

class _NeuroRhythmScreenState extends State<NeuroRhythmScreen> {
  static const _cells = 9;
  final _rnd = Random();
  final _lit = <int, DateTime>{};
  Timer? _spawn;
  Timer? _clock;
  int _hits = 0;
  int _misses = 0;
  int _spawned = 0;
  late int _left = widget.seconds * 10;
  bool _started = false;
  bool _done = false;
  VoidCallback? _restoreTheme;

  double get quality {
    if (_spawned == 0) return 0;
    return ((_hits / _spawned) * 1.2 - _misses * 0.06).clamp(0.0, 1.2);
  }

  void _start() {
    if (_started) return;
    _restoreTheme = GameScope.read(context).audio.useTheme(MusicTheme.action);
    setState(() => _started = true);
    _spawn = Timer.periodic(const Duration(milliseconds: 520), (_) {
      final now = DateTime.now();
      _lit.removeWhere((_, t) => now.difference(t).inMilliseconds > 900);
      final free = [for (var i = 0; i < _cells; i++) if (!_lit.containsKey(i)) i];
      if (free.isEmpty) return;
      setState(() {
        _lit[free[_rnd.nextInt(free.length)]] = now;
        _spawned++;
      });
    });
    _clock = Timer.periodic(const Duration(milliseconds: 100), (_) {
      setState(() => _left--);
      if (_left <= 0) _finish();
    });
  }

  void _finish() {
    _spawn?.cancel();
    _clock?.cancel();
    _restoreTheme?.call();
    setState(() {
      _lit.clear();
      _done = true;
    });
  }

  void _tap(int i) {
    if (!_started || _done) return;
    final t = _lit.remove(i);
    final hit = t != null && DateTime.now().difference(t).inMilliseconds <= 900;
    GameScope.read(context).audio.play(hit ? GameCue.hit : GameCue.miss);
    setState(() {
      if (hit) {
        _hits++;
      } else {
        _misses++;
      }
    });
  }

  @override
  void dispose() {
    _spawn?.cancel();
    _clock?.cancel();
    _restoreTheme?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Manga.ink,
      appBar: AppBar(
        backgroundColor: Manga.ink,
        foregroundColor: Manga.paper,
        title: Text('НЕЙРО-РИТМ · ${widget.statTitle.toUpperCase()}',
            style: Manga.title(18, color: Manga.acid)),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Row(children: [
                Text('✔ $_hits', style: Manga.title(20, color: Manga.teal)),
                const SizedBox(width: 16),
                Text('✘ $_misses', style: Manga.title(20, color: Manga.danger)),
                const Spacer(),
                Text('${(_left / 10).toStringAsFixed(1)} с', style: Manga.title(20, color: Manga.paper)),
              ]),
              const SizedBox(height: 16),
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: GridView.count(
                      crossAxisCount: 3,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      children: [
                        for (var i = 0; i < _cells; i++)
                          GestureDetector(
                            onTapDown: (_) => _tap(i),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 90),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _lit.containsKey(i) ? Manga.acid : const Color(0xFF1C1C24),
                                border: Border.all(
                                    color: _lit.containsKey(i) ? Manga.paper : Manga.teal, width: 3),
                                boxShadow: _lit.containsKey(i)
                                    ? const [BoxShadow(color: Manga.teal, blurRadius: 18)]
                                    : null,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (!_started)
                MangaButton('СТАРТ', expand: true, fontSize: 22, onPressed: _start)
              else if (_done) ...[
                Text('Качество обучения: ${(quality * 100 / 1.2).round()}%',
                    style: Manga.title(20, color: Manga.acid)),
                const SizedBox(height: 12),
                MangaButton('ЗАБРАТЬ РЕЗУЛЬТАТ',
                    expand: true, onPressed: () => Navigator.of(context).pop(quality)),
              ] else
                const Text('Нажимайте на светящиеся нейроны. Промахи снижают качество.',
                    style: TextStyle(color: Manga.paper)),
            ],
          ),
        ),
      ),
    );
  }
}
