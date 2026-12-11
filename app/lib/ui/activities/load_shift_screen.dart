import 'package:material_ui/material_ui.dart';

import '../../core/activities/load_shift.dart';
import '../../core/l10n.dart';
import '../../core/sim/load_shift.dart';
import '../../main.dart';
import '../../services/game_audio.dart';
import '../manga.dart';

Future<void> openLoadShift(BuildContext context) async {
  final game = GameScope.read(context);
  final restore = game.audio.useTheme(MusicTheme.planning);
  game.openActivity();
  try {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const LoadShiftScreen()));
  } finally {
    game.leaveActivity();
    restore();
  }
}

class LoadShiftScreen extends StatefulWidget {
  const LoadShiftScreen({super.key});

  @override
  State<LoadShiftScreen> createState() => _LoadShiftScreenState();
}

class _LoadShiftScreenState extends State<LoadShiftScreen> {
  var _turn = -1;
  late LoadShiftOrder _draft;
  bool _busy = false;
  String? _error;

  void _revise({int? depot, int? link, int? training, bool? pauseExport}) {
    setState(() {
      _draft = LoadShiftOrder(
        depot: depot ?? _draft.depot,
        link: link ?? _draft.link,
        training: training ?? _draft.training,
        pauseExport: pauseExport ?? _draft.pauseExport,
      );
      _error = null;
    });
  }

  Future<void> _commit() async {
    setState(() => _busy = true);
    final result = await GameScope.read(context)
        .commitLoadShiftTurn(_turn, _draft);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = result.ok ? null : result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final world = GameScope.of(context).world;
    final contract = world == null ? null : LoadShiftContract.of(world);
    return Scaffold(
      backgroundColor: Manga.ink,
      appBar: AppBar(
        title: Text(
          loadShiftTitle(),
          style: Manga.title(20, color: Manga.acid),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: world == null || contract == null || !loadShiftOffered(world)
                ? Text(
                    tr('Смена недоступна.', 'The shift is unavailable.'),
                    style: const TextStyle(color: Manga.paper),
                  )
                : _board(
                    contract,
                    contract.puzzle.progress(world.loadShiftOrders),
                    hasExportData: world.res.data >= loadShiftModuleCost,
                  ),
          ),
        ),
      ),
    );
  }

  Widget _board(
    LoadShiftContract contract,
    LoadShiftProgress progress, {
    required bool hasExportData,
  }) {
    if (progress.finished) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          MangaPanel(
            shadow: progress.servicesHeld ? Manga.teal : Manga.pulse,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  progress.servicesHeld
                      ? tr(
                          'Службы выдержали пик',
                          'Services held through the surge',
                        )
                      : tr('Есть перебои', 'There were interruptions'),
                  style: Manga.title(23),
                ),
                for (final line in loadShiftResultLines(contract, progress))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(line),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          MangaButton(
            tr('ГОТОВО', 'DONE'),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      );
    }

    final puzzle = contract.puzzle;
    if (_turn != progress.turn) {
      _turn = progress.turn;
      _draft = puzzle.suggested(progress);
    }
    final needs = puzzle.need(_turn);
    final surge = puzzle.isSurge(_turn);
    final next = puzzle.surge;
    final power = puzzle.capacity(progress, pauseExport: _draft.pauseExport);
    final free = power - _draft.used;
    final training = progress.training + _draft.training;
    final canAdd = !_busy && free > 0;
    final reserve = progress.reserve;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Tag(
                    surge
                        ? tr('ПИК · 3/3', 'SURGE · 3/3')
                        : tr(
                            'ПОДГОТОВКА · ${_turn + 1}/3',
                            'PREPARE · ${_turn + 1}/3',
                          ),
                    color: surge ? Manga.pulse : Manga.acid,
                    textColor: surge ? Manga.white : Manga.ink,
                  ),
                  Text(
                    tr('Резерв $reserve', 'Reserve $reserve'),
                    style: Manga.title(15, color: Manga.teal),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Text(
                contract.brief,
                style: const TextStyle(color: Manga.paper, height: 1.25),
              ),
              if (!surge) ...[
                const SizedBox(height: 8),
                Text(
                  tr(
                    'На пике: депо минимум ${next.depot}, связь минимум ${next.link}. Свободная мощность пополнит резерв до ${LoadShiftPuzzle.reserveLimit}.',
                    'At surge: depot needs ${next.depot}, link needs ${next.link}. Unused power tops up the reserve to ${LoadShiftPuzzle.reserveLimit}.',
                  ),
                  style: const TextStyle(color: Manga.paper, fontSize: 13),
                ),
              ],
              const SizedBox(height: 10),
              if (progress.repairCost > 0)
                Text(
                  tr(
                    'Зафиксированные перебои · ремонт ${progress.repairCost} кр.',
                    'Interruptions so far · ${progress.repairCost} cr. in repairs',
                  ),
                  style: const TextStyle(color: Manga.danger, fontSize: 13),
                ),
              const SizedBox(height: 2),
              _LoadRow(
                id: 'depot',
                title: tr('Депо', 'Depot'),
                current: _draft.depot,
                target: needs.depot,
                decrease: !_busy && _draft.depot > 0
                    ? () => _revise(depot: _draft.depot - 1)
                    : null,
                increase: canAdd
                    ? () => _revise(depot: _draft.depot + 1)
                    : null,
              ),
              _LoadRow(
                id: 'link',
                title: tr('Связь', 'Link'),
                current: _draft.link,
                target: needs.link,
                decrease: !_busy && _draft.link > 0
                    ? () => _revise(link: _draft.link - 1)
                    : null,
                increase: canAdd ? () => _revise(link: _draft.link + 1) : null,
              ),
              _LoadRow(
                id: 'training',
                title: tr('Обучение', 'Training'),
                current: _draft.training,
                detail: tr(
                  'За смену $training/$loadShiftTrainingTarget · награда +$loadShiftTrainingReward данных',
                  'Total $training/$loadShiftTrainingTarget · reward +$loadShiftTrainingReward data',
                ),
                decrease: !_busy && _draft.training > 0
                    ? () => _revise(training: _draft.training - 1)
                    : null,
                increase: canAdd && training < loadShiftTrainingTarget
                    ? () => _revise(training: _draft.training + 1)
                    : null,
              ),
              if (surge)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  key: const ValueKey('load-shift-export'),
                  title: Text(
                    tr('Приостановить экспорт', 'Pause report export'),
                    style: Manga.title(15, color: Manga.paper),
                  ),
                  subtitle: Text(
                    hasExportData
                        ? tr(
                            'Мощность +${LoadShiftPuzzle.exportPower} · данные −$loadShiftModuleCost',
                            'Power +${LoadShiftPuzzle.exportPower} · data −$loadShiftModuleCost',
                          )
                        : tr(
                            'Нужно $loadShiftModuleCost данных',
                            'Requires $loadShiftModuleCost data',
                          ),
                    style: const TextStyle(color: Manga.paper, fontSize: 13),
                  ),
                  value: _draft.pauseExport,
                  // как в настройках: включённая дорожка видна на тёмном фоне
                  activeTrackColor: Manga.teal,
                  onChanged: _busy || !hasExportData
                      ? null
                      : (v) => _revise(pauseExport: v),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error case final error?)
                Text(error, style: const TextStyle(color: Manga.danger)),
              Text(
                free >= 0
                    ? tr(
                        'Свободно $free из $power',
                        'Free power $free of $power',
                      )
                    : tr('Снимите ${-free} мощности', 'Remove ${-free} power'),
                textAlign: TextAlign.center,
                style: Manga.title(
                  15,
                  color: free >= 0 ? Manga.paper : Manga.danger,
                ),
              ),
              const SizedBox(height: 4),
              _PowerMeter(power: power, order: _draft),
              const SizedBox(height: 4),
              if (_draft.depot < needs.depot || _draft.link < needs.link)
                Text(
                  tr(
                    'Службам не хватает мощности',
                    'Services are underpowered',
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Manga.danger),
                ),
              const SizedBox(height: 6),
              MangaButton(
                surge
                    ? tr('ПРОЙТИ ПИК', 'RUN THE SURGE')
                    : tr('СЛЕДУЮЩИЙ ХОД', 'NEXT TURN'),
                key: const ValueKey('load-shift-commit'),
                expand: true,
                onPressed: _busy || free < 0 ? null : _commit,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PowerMeter extends StatelessWidget {
  final int power;
  final LoadShiftOrder order;
  const _PowerMeter({required this.power, required this.order});

  @override
  Widget build(BuildContext context) {
    final depotEnd = order.depot;
    final linkEnd = depotEnd + order.link;
    return ExcludeSemantics(
      child: SizedBox(
        height: 8,
        child: Row(
          children: [
            for (var unit = 0; unit < power; unit++)
              Expanded(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  color: switch (unit) {
                    _ when order.used > power => Manga.danger,
                    _ when unit < depotEnd => Manga.acid,
                    _ when unit < linkEnd => Manga.teal,
                    _ when unit < order.used => Manga.paper,
                    _ => Manga.graphite,
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LoadRow extends StatelessWidget {
  final String id;
  final String title;
  final int current;
  final int? target;
  final String? detail;
  final VoidCallback? decrease;
  final VoidCallback? increase;

  const _LoadRow({
    required this.id,
    required this.title,
    required this.current,
    this.target,
    this.detail,
    this.decrease,
    this.increase,
  });

  @override
  Widget build(BuildContext context) {
    final target = this.target;
    final short = target != null && current < target;
    final description = target == null
        ? detail!
        : tr('Минимум $target', 'Minimum $target');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MangaPanel(
        shadow: short ? Manga.pulse : Manga.teal,
        padding: const EdgeInsets.fromLTRB(10, 3, 6, 3),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Manga.title(16)),
                  Text(description, style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
            IconButton(
              key: ValueKey('load-shift-$id-minus'),
              tooltip: tr('Снять мощность · $title', 'Remove power · $title'),
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: decrease,
            ),
            Text(
              '$current',
              key: ValueKey('load-shift-$id-value'),
              style: Manga.title(16),
            ),
            IconButton(
              key: ValueKey('load-shift-$id-plus'),
              tooltip: tr('Добавить мощность · $title', 'Add power · $title'),
              icon: const Icon(Icons.add_circle_outline),
              onPressed: increase,
            ),
          ],
        ),
      ),
    );
  }
}
