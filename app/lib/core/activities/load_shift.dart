import 'dart:math' as math;

const loadShiftTurns = 3;
const loadShiftTrainingTarget = 3;
const loadShiftTrainingReward = 8;
const loadShiftModuleCost = 4;

/// Раскладка одного хода. Ходы сохраняются в порядке отправки.
class LoadShiftOrder {
  final int depot;
  final int link;
  final int training;
  final bool pauseExport;

  const LoadShiftOrder({
    required this.depot,
    required this.link,
    this.training = 0,
    this.pauseExport = false,
  });

  int get used => depot + link + training;

  Map<String, dynamic> toJson() => {
    'depot': depot,
    'link': link,
    'training': training,
    if (pauseExport) 'pauseExport': true,
  };

  factory LoadShiftOrder.fromJson(Map<String, dynamic> json) => LoadShiftOrder(
    depot: _load(json['depot']),
    link: _load(json['link']),
    training: _load(json['training']),
    pauseExport: json['pauseExport'] == true,
  );

  static int _load(Object? raw) => raw is int
      ? raw.clamp(
          0,
          LoadShiftPuzzle.basePower +
              LoadShiftPuzzle.reserveLimit +
              LoadShiftPuzzle.exportPower,
        )
      : 0;
}

typedef LoadShiftNeed = ({int depot, int link});

class LoadShiftPuzzle {
  static const basePower = 8;
  static const reserveLimit = 2;
  static const exportPower = 3;

  final LoadShiftNeed regular;
  final LoadShiftNeed surge;
  final int cityReserve;

  const LoadShiftPuzzle({
    required this.regular,
    required this.surge,
    this.cityReserve = 0,
  });

  bool isSurge(int turn) => turn == loadShiftTurns - 1;

  LoadShiftNeed need(int turn) => isSurge(turn) ? surge : regular;

  /// Резерв снимается с хранения только на пике. Пауза экспорта тоже
  /// доступна на пике и добавляет мощность только на один ход.
  int capacity(LoadShiftProgress progress, {required bool pauseExport}) =>
      basePower +
      (isSurge(progress.turn)
          ? progress.reserve + (pauseExport ? exportPower : 0)
          : 0);

  bool accepts(LoadShiftProgress progress, LoadShiftOrder order) =>
      progress.turn < loadShiftTurns &&
      (!order.pauseExport || isSurge(progress.turn)) &&
      order.depot >= 0 &&
      order.link >= 0 &&
      order.training >= 0 &&
      order.used <= capacity(progress, pauseExport: order.pauseExport);

  /// Начальная раскладка бережёт службы. Оставшуюся мощность игрок может
  /// направить на обучение или придержать для пика.
  LoadShiftOrder suggested(LoadShiftProgress progress) {
    final target = need(progress.turn);
    final power = capacity(progress, pauseExport: false);
    final depot = math.min(target.depot, power);
    return LoadShiftOrder(
      depot: depot,
      link: math.min(target.link, power - depot),
    );
  }

  LoadShiftProgress progress(List<LoadShiftOrder> orders) {
    var reserve = cityReserve;
    var depotMisses = 0;
    var linkMisses = 0;
    var training = 0;
    var turn = 0;
    var exportPaused = false;
    for (final order in orders.take(loadShiftTurns)) {
      final target = need(turn);
      if (order.depot < target.depot) depotMisses++;
      if (order.link < target.link) linkMisses++;
      training += order.training;
      if (!isSurge(turn)) {
        reserve = math.min(
          reserveLimit,
          reserve + math.max(0, basePower - order.used),
        );
      }
      exportPaused |= order.pauseExport;
      turn++;
    }
    return LoadShiftProgress(
      turn: turn,
      reserve: reserve,
      depotMisses: depotMisses,
      linkMisses: linkMisses,
      training: training,
      exportPaused: exportPaused,
    );
  }
}

class LoadShiftProgress {
  final int turn;
  final int reserve;
  final int depotMisses;
  final int linkMisses;
  final int training;
  final bool exportPaused;

  const LoadShiftProgress({
    required this.turn,
    required this.reserve,
    required this.depotMisses,
    required this.linkMisses,
    required this.training,
    required this.exportPaused,
  });

  bool get finished => turn == loadShiftTurns;
  bool get trainingDone => training >= loadShiftTrainingTarget;
  bool get servicesHeld => depotMisses == 0 && linkMisses == 0;
  int get repairDays => math.max(depotMisses, linkMisses);
  int get repairCost => 8 * depotMisses + 6 * linkMisses;
  int get dataDelta =>
      (trainingDone ? loadShiftTrainingReward : 0) -
      (exportPaused ? loadShiftModuleCost : 0);
}
