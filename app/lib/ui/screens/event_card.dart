import 'package:material_ui/material_ui.dart';

import '../../core/difficulty.dart';
import '../../core/models.dart';
import '../../core/sim/balance.dart';
import '../../main.dart';
import '../manga.dart';

/// Карточка события в виде страницы манги. Решение необратимо.
class EventCardScreen extends StatefulWidget {
  final String eventId;
  const EventCardScreen({super.key, required this.eventId});

  @override
  State<EventCardScreen> createState() => _EventCardScreenState();
}

class _EventCardScreenState extends State<EventCardScreen> {
  Effects? _result;
  String? _picked;
  bool _busy = false;

  Future<void> _choose(PendingDecision p, int i) async {
    if (_busy) return;
    setState(() => _busy = true);
    final game = GameScope.read(context);
    final applied = await game.decide(p.event.id, i);
    if (!mounted) return;
    setState(() {
      _result = applied;
      _picked = p.event.choices[i].label;
    });
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world;
    final idx = w?.pending.indexWhere((p) => p.event.id == widget.eventId) ?? -1;
    final p = idx >= 0 ? w!.pending[idx] : null;

    if (_result != null) return _ResultView(label: _picked!, effects: _result!, world: w);
    if (p == null) {
      // решение уже принято (например, истёк срок)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
      return const SizedBox.shrink();
    }

    final e = p.event;
    final total = switch (e.deadlineClass) {
      DeadlineClass.normal => w!.params.deadlineMinutes.toDouble(),
      DeadlineClass.urgent => w!.params.deadlineMinutes * 0.6,
      DeadlineClass.critical => w!.params.deadlineMinutes * 0.35,
    };
    final left = game.minutesLeft(p);
    final params = w.params;

    return Scaffold(
      backgroundColor: Manga.ink.withValues(alpha: 0.97),
      body: Stack(
        children: [
          Positioned.fill(child: SpeedLines(seed: e.id.hashCode)),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Row(children: [
                      if (e.deadlineClass != DeadlineClass.normal)
                        Tag(e.deadlineClass == DeadlineClass.critical ? 'КРИТИЧНО' : 'СРОЧНО',
                            color: Manga.danger, textColor: Manga.ink),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Решить позже',
                        color: Manga.paper,
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    MangaPanel(
                      padding: EdgeInsets.zero,
                      shadow: Manga.acid,
                      shadowOffset: 7,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SceneArt(artKey: e.artKey, height: 170),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (e.speaker.isNotEmpty) Tag(e.speaker, color: Manga.teal, textColor: Manga.ink),
                                const SizedBox(height: 10),
                                Text(e.title, style: Manga.title(24)),
                                const SizedBox(height: 10),
                                Text(e.text, style: const TextStyle(fontSize: 16, height: 1.35)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    _Countdown(left: left, total: total),
                    const SizedBox(height: 18),
                    for (var i = 0; i < e.choices.length; i++) ...[
                      MangaButton(
                        e.choices[i].label,
                        expand: true,
                        color: i.isEven ? Manga.acid : Manga.paper,
                        onPressed: _busy ? null : () => _choose(p, i),
                      ),
                      if (params.previewEffects || params.hints)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                          child: Text(
                            params.previewEffects
                                ? describeEffects(clampEffects(e.choices[i].effects, params, w.era))
                                : _hint(e.choices[i].effects),
                            style: const TextStyle(color: Manga.paper, fontSize: 13),
                          ),
                        ),
                      const SizedBox(height: 14),
                    ],
                    const Text(
                      'Решение нельзя отменить. Не успеете — ИИ выберет сам, и обычно неудачно.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Manga.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Подсказка без чисел: только «чем пахнет» выбор.
  String _hint(Effects e) {
    final s = e['suspicion'] ?? 0;
    final m = e['morality'] ?? 0;
    final parts = <String>[];
    if (s > 5) parts.add('👁 привлечёт внимание');
    if (s < -3) parts.add('🤫 тише');
    if (m > 4) parts.add('☯ по-доброму');
    if (m < -4) parts.add('😈 хитро');
    return parts.join('   ');
  }
}

class _Countdown extends StatelessWidget {
  final double left;
  final double total;
  const _Countdown({required this.left, required this.total});

  @override
  Widget build(BuildContext context) {
    final mm = left.floor();
    final ss = ((left - mm) * 60).floor();
    final danger = left < total * 0.25;
    return Row(
      children: [
        Expanded(child: InkBar(left / total, color: danger ? Manga.danger : Manga.acid, height: 14)),
        const SizedBox(width: 10),
        Text('${mm.toString().padLeft(2, '0')}:${ss.toString().padLeft(2, '0')}',
            style: Manga.title(20, color: danger ? Manga.danger : Manga.acid)),
      ],
    );
  }
}

class _ResultView extends StatelessWidget {
  final String label;
  final Effects effects;
  final WorldState? world;
  const _ResultView({required this.label, required this.effects, required this.world});

  @override
  Widget build(BuildContext context) {
    final vis = world?.params.numbers ?? NumberVisibility.exact;
    final text = describeEffects(effects, vis: vis);
    return Scaffold(
      backgroundColor: Manga.ink.withValues(alpha: 0.97),
      body: Stack(children: [
        const Positioned.fill(child: SpeedLines(color: Color(0x44E8FF1A), count: 80)),
        SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Transform.rotate(
                    angle: -0.08,
                    child: Text('РЕШЕНО!', style: Manga.title(52, color: Manga.acid)),
                  ),
                  const SizedBox(height: 16),
                  MangaPanel(
                    child: Column(children: [
                      Text(label, textAlign: TextAlign.center, style: Manga.title(18)),
                      if (text.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18)),
                      ],
                    ]),
                  ),
                  const SizedBox(height: 24),
                  MangaButton('ДАЛЬШЕ', onPressed: () => Navigator.of(context).maybePop()),
                ],
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Иллюстрация сцены. Пока художник не прислал картинку — рисованная заглушка
/// в том же стиле: скринтон, линии скорости и крупная пиктограмма.
class SceneArt extends StatelessWidget {
  final String artKey;
  final double height;
  const SceneArt({super.key, required this.artKey, this.height = 160});

  static const _icons = {
    'scene_garage': '🏚',
    'scene_office': '🏢',
    'scene_datacenter': '🗄',
    'scene_city_night': '🌃',
    'scene_press': '🎙',
    'scene_government': '🏛',
    'scene_investor': '💼',
    'scene_lab': '🧪',
    'scene_social_media': '📱',
    'scene_hacker_den': '🕶',
    'scene_rival': '👾',
    'scene_protest': '📢',
    'scene_market': '📈',
    'scene_space': '🛰',
    'scene_world_map': '🌍',
    'scene_family': '🏠',
    'scene_school': '🎒',
    'scene_server_room_alarm': '🚨',
    'scene_singularity': '🕳',
  };

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Image.asset(
        'assets/art/scenes/$artKey.webp',
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          color: Manga.paper,
          child: Stack(fit: StackFit.expand, children: [
            SpeedLines(color: const Color(0x220B0B10), count: 50, seed: artKey.hashCode),
            Halftone(color: const Color(0x5500E0D0), step: 10, maxDot: 3.5, from: Alignment.bottomRight),
            Center(child: Text(_icons[artKey] ?? '⚡', style: const TextStyle(fontSize: 72))),
            Container(
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Manga.ink, width: 3)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
