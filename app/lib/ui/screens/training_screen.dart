import 'package:material_ui/material_ui.dart';

import '../../core/activities/activities.dart';
import '../../core/l10n.dart';
import '../../main.dart';
import '../activities/arcade_games.dart';
import '../activities/data_sort.dart';
import '../activities/hack.dart';
import '../activities/turing.dart';
import '../manga.dart';

class TrainingScreen extends StatefulWidget {
  const TrainingScreen({super.key});

  @override
  State<TrainingScreen> createState() => _TrainingScreenState();
}

class _TrainingScreenState extends State<TrainingScreen> {
  static Map<String, List<Activity>> get _sections => {
    tr('Головоломки', 'Puzzles'): [
      Activity.queueBalance,
      Activity.logOrder,
      Activity.lightCircuit,
      Activity.probe,
      Activity.neuroNet,
      Activity.hack,
    ],
    tr('Реакция и память', 'Reflexes and memory'): [
      Activity.dataSort,
      Activity.escape,
      Activity.overheat,
      Activity.override,
    ],
    tr('Диалог', 'Dialogue'): [Activity.turing],
  };

  static const _icons = {
    Activity.dataSort: Icons.swipe,
    Activity.hack: Icons.lan,
    Activity.turing: Icons.record_voice_over,
    Activity.escape: Icons.swap_calls,
    Activity.overheat: Icons.thermostat,
    Activity.neuroNet: Icons.hub,
    Activity.override: Icons.power_settings_new,
    Activity.queueBalance: Icons.balance,
    Activity.logOrder: Icons.receipt_long,
    Activity.lightCircuit: Icons.light_mode,
    Activity.probe: Icons.explore,
  };

  bool _launching = false;

  Future<void> _open(Activity activity) async {
    if (_launching) return;
    setState(() => _launching = true);
    try {
      final game = GameScope.read(context);
      // «Тест Тьюринга» начинается сразу (вопросы пишет рассказчик): попытка
      // списывается при входе. Остальные игры списывают её по «Старту».
      final ready = activity == Activity.turing
          ? await game.beginActivityRun(activity)
          : game.canOpenActivity(activity);
      if (!mounted || !ready) return;
      if (activity != Activity.turing) game.openActivity();
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => switch (activity) {
            Activity.dataSort => const DataSortScreen(),
            Activity.hack => const HackScreen(),
            Activity.turing => const TuringScreen(),
            _ => arcadeScreenFor(activity),
          },
        ),
      );
    } finally {
      if (mounted) setState(() => _launching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world;
    return PopScope(
      canPop: !_launching,
      child: Scaffold(
        backgroundColor: Manga.ink,
        appBar: AppBar(
          title: Text(tr('ТРЕНИРОВКИ', 'TRAINING'), style: Manga.title(20, color: Manga.acid)),
        ),
        body: w == null
            ? const SizedBox.shrink()
            : SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 22, 22),
                      children: [
                        Text(
                          tr('Пока вы выбираете, время стоит. Правила можно читать бесплатно: данные списываются по кнопке «Старт». «Тест Тьюринга» начинается сразу. Прерванная попытка награды не даёт, а перезарядка уже идёт.', 'Time stands still while you choose. Reading the rules is free: data is spent when you press "Start". The Turing Test starts right away. An interrupted attempt gives no reward, and the cooldown is already running.'),
                          style: TextStyle(color: Manga.paper, fontSize: 13),
                        ),
                        for (final section in _sections.entries) ...[
                          const SizedBox(height: 16),
                          Text(
                            section.key,
                            style: Manga.title(19, color: Manga.teal),
                          ),
                          const SizedBox(height: 8),
                          for (final a in section.value)
                            _ActivityTile(
                              info: activityInfos[a]!,
                              icon: _icons[a]!,
                              cost: activityCost(w, a),
                              record: game.profile.bestScores[a.name],
                              blocker: activityBlocker(w, a),
                              startsNow: a == Activity.turing,
                              onOpen: _launching ? null : () => _open(a),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  final ActivityInfo info;
  final IconData icon;
  final double cost;
  final int? record;
  final String? blocker;
  final VoidCallback? onOpen;

  /// Без экрана правил: попытка списывается по нажатию.
  final bool startsNow;

  const _ActivityTile({
    required this.info,
    required this.icon,
    required this.cost,
    required this.record,
    required this.blocker,
    required this.onOpen,
    this.startsNow = false,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: MangaPanel(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 24, color: Manga.ink),
              const SizedBox(width: 8),
              Expanded(child: Text(info.title, style: Manga.title(17))),
            ],
          ),
          const SizedBox(height: 5),
          Text(info.description, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 7),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                blocker ?? tr('📊 ${compact(cost)} · ${info.cooldownTicks} дн.', '📊 ${compact(cost)} · ${info.cooldownTicks} d'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: blocker == null ? Manga.ink : Manga.danger,
                ),
              ),
              if (record case final best?) Text(tr('Рекорд $best', 'Best $best')),
              MangaButton(
                startsNow
                    ? tr('НАЧАТЬ СРАЗУ · 📊\u2060${compact(cost)}', 'START NOW · 📊\u2060${compact(cost)}')
                    : tr('ИГРАТЬ', 'PLAY'),
                fontSize: 13,
                onPressed: blocker == null ? onOpen : null,
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
