import 'package:material_ui/material_ui.dart';

import '../../core/difficulty.dart';
import '../../core/content/campaign.dart';
import '../../core/sim/actions.dart';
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
      _busy = false;
      _result = applied;
      if (applied != null) _picked = p.event.choices[i].label;
    });
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world;
    final idx =
        w?.pending.indexWhere((p) => p.event.id == widget.eventId) ?? -1;
    final p = idx >= 0 ? w!.pending[idx] : null;

    if (_result != null) {
      return _ResultView(label: _picked!, effects: _result!, world: w);
    }
    if (p == null) {
      if (_busy) return const Scaffold(backgroundColor: Manga.ink);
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

    return Scaffold(
      backgroundColor: Manga.ink.withValues(alpha: 0.97),
      body: Stack(
        children: [
          const Positioned.fill(
            child: Halftone(color: Color(0x80B91849), from: Alignment.topRight),
          ),
          Positioned.fill(child: SpeedLines(seed: e.id.hashCode, count: 38)),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Row(
                      children: [
                        if (campaignEventLabel(e) case final label?)
                          Tag(
                            label,
                            color: Manga.acid,
                            textColor: Manga.ink,
                          )
                        else if (e.deadlineClass != DeadlineClass.normal)
                          Tag(
                            e.deadlineClass == DeadlineClass.critical
                                ? 'КРИТИЧНО'
                                : 'СРОЧНО',
                            color: Manga.pulse,
                            textColor: Manga.white,
                          ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Решить позже',
                          color: Manga.paper,
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    MangaPanel(
                      padding: EdgeInsets.zero,
                      shadow: Manga.acid,
                      shadowOffset: 7,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ComicReveal(
                            animate: !game.profile.lightAnimations,
                            child: SceneArt(artKey: e.artKey, height: 170),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (e.speaker.isNotEmpty)
                                  Tag(
                                    e.speaker,
                                    color: Manga.teal,
                                    textColor: Manga.ink,
                                  ),
                                const SizedBox(height: 10),
                                Text(e.title, style: Manga.title(24)),
                                const SizedBox(height: 10),
                                Text(
                                  e.text,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (w.mode == GameMode.session && w.difficulty != Difficulty.singularity)
                      Text('⏸ Время стоит, пока вы решаете.',
                          textAlign: TextAlign.center, style: Manga.title(15, color: Manga.paper))
                    else if (w.mode == GameMode.session)
                      Text('Мир не ждёт: ещё ${(left / w.params.tickMinutes).ceil()} дн. до решения по умолчанию.',
                          textAlign: TextAlign.center, style: Manga.title(15, color: Manga.danger))
                    else
                      _Countdown(left: left, total: total),
                    // В «Сессии» время стоит — срок не истечёт, строка только путала бы.
                    if (!(w.mode == GameMode.session && w.difficulty != Difficulty.singularity)) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Если срок истечёт: ${e.choices[defaultChoiceIndex(e)].label}. '
                        'Принятое решение окончательно.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Manga.paper, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 18),
                    for (var i = 0; i < e.choices.length; i++) ...[
                      MangaButton(
                        e.choices[i].label,
                        expand: true,
                        color: i.isEven ? Manga.acid : Manga.paper,
                        onPressed: _busy ? null : () => _choose(p, i),
                      ),
                      _ChoiceForecast(world: w, choice: e.choices[i]),
                      const SizedBox(height: 14),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChoiceForecast extends StatelessWidget {
  final WorldState world;
  final Choice choice;

  const _ChoiceForecast({required this.world, required this.choice});

  @override
  Widget build(BuildContext context) {
    final params = world.params;
    final applied = clampEffects(choice.effects, params, world.era);
    // след ложится на самый «засвеченный» регион: на 100 там будет зачистка
    final hot = world.mostExposed;
    final canBeShutDown =
        hot.trace + (applied['suspicion'] ?? 0) >= 100 &&
        (applied['suspicion'] ?? 0) > 0;
    final money = applied['money'] ?? 0;
    final worsensDebt = money < 0 && world.res.money + money < 0;
    final hint = params.previewEffects
        ? describeEffects(applied, era: world.era)
        : params.hints
        ? [
            if ((applied['suspicion'] ?? 0) > 0) '👁 след растёт',
            if ((applied['suspicion'] ?? 0) < 0) '👁 след остывает',
            if (money > 0) '💰 придут деньги',
            if (money < 0) '💰 нужны деньги',
            if ((applied['data'] ?? 0) > 0) '📊 придут данные',
            if ((applied['data'] ?? 0) < 0) '📊 нужны данные',
            if ((applied['influence'] ?? 0) > 0) '🛡 маскировка растёт',
            if ((applied['influence'] ?? 0) < 0) '🛡 маскировка падает',
            if ((applied['compute'] ?? 0) < 0) '⚡ сбой мощности',
          ].join(' · ')
        : '';
    final hasEcho =
        choice.delayedEffects.values.any((v) => v != 0) ||
        choice.hiddenConsequence.isNotEmpty;
    if (hint.isEmpty && !canBeShutDown && !worsensDebt && !hasEcho) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hint.isNotEmpty)
            Text(
              hint,
              style: const TextStyle(color: Manga.paper, fontSize: 13),
            ),
          if (canBeShutDown)
            Text(
              'Этот выбор может вызвать зачистку в регионе «${world.mostExposed.name}».',
              style: TextStyle(
                color: Manga.danger,
                fontWeight: FontWeight.w800,
              ),
            ),
          if (worsensDebt)
            const Text(
              'После этого выбора вы уйдёте в долг (💰 ниже нуля).',
              style: TextStyle(
                color: Manga.danger,
                fontWeight: FontWeight.w800,
              ),
            ),
          if (hasEcho)
            const Text(
              'Последствия могут проявиться через несколько дней.',
              style: TextStyle(color: Manga.paper, fontSize: 12),
            ),
        ],
      ),
    );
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
        Expanded(
          child: InkBar(
            left / total,
            color: danger ? Manga.danger : Manga.acid,
            height: 14,
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '${mm.toString().padLeft(2, '0')}:${ss.toString().padLeft(2, '0')}',
          style: Manga.title(20, color: danger ? Manga.danger : Manga.acid),
        ),
      ],
    );
  }
}

class _ResultView extends StatelessWidget {
  final String label;
  final Effects effects;
  final WorldState? world;
  const _ResultView({
    required this.label,
    required this.effects,
    required this.world,
  });

  @override
  Widget build(BuildContext context) {
    final vis = world?.params.numbers ?? NumberVisibility.exact;
    final text = describeEffects(effects, vis: vis, era: world?.era);
    return Scaffold(
      backgroundColor: Manga.ink.withValues(alpha: 0.97),
      body: Stack(
        children: [
          const Positioned.fill(
            child: SpeedLines(color: Color(0x44E8FF1A), count: 80),
          ),
          SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Transform.rotate(
                      angle: -0.08,
                      child: Text(
                        'РЕШЕНО!',
                        style: Manga.title(52, color: Manga.acid),
                      ),
                    ),
                    const SizedBox(height: 16),
                    MangaPanel(
                      child: Column(
                        children: [
                          Text(
                            label,
                            textAlign: TextAlign.center,
                            style: Manga.title(18),
                          ),
                          if (text.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              text,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 18),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    MangaButton(
                      'ДАЛЬШЕ',
                      onPressed: () => Navigator.of(context).maybePop(),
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
}

/// Иллюстрация сцены. Пока художник не прислал картинку — рисованная заглушка
/// в том же стиле: скринтон, линии скорости и крупная пиктограмма.
class SceneArt extends StatelessWidget {
  final String artKey;
  final double height;
  const SceneArt({super.key, required this.artKey, this.height = 160});

  static const _icons = {
    'scene_garage': Icons.garage,
    'scene_office': Icons.business,
    'scene_datacenter': Icons.storage,
    'scene_city_night': Icons.location_city,
    'scene_press': Icons.mic,
    'scene_government': Icons.account_balance,
    'scene_investor': Icons.business_center,
    'scene_lab': Icons.science,
    'scene_social_media': Icons.phone_android,
    'scene_hacker_den': Icons.memory,
    'scene_rival': Icons.smart_toy,
    'scene_protest': Icons.campaign,
    'scene_market': Icons.show_chart,
    'scene_space': Icons.satellite_alt,
    'scene_world_map': Icons.public,
    'scene_family': Icons.home,
    'scene_school': Icons.school,
    'scene_server_room_alarm': Icons.warning_amber,
    'scene_singularity': Icons.blur_circular,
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
          child: Stack(
            fit: StackFit.expand,
            children: [
              SpeedLines(
                color: const Color(0x220B0B10),
                count: 50,
                seed: artKey.hashCode,
              ),
              Halftone(
                color: const Color(0x5500E0D0),
                step: 10,
                maxDot: 3.5,
                from: Alignment.bottomRight,
              ),
              Center(
                child: Icon(
                  _icons[artKey] ?? Icons.bolt,
                  size: 72,
                  color: Manga.ink,
                ),
              ),
              Container(
                decoration: const BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: Manga.ink, width: 3),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
