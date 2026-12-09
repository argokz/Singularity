import '../l10n.dart';
import '../rng.dart';

const nightRouteEventId = 'campaign_episode_garage';
const nightRouteSolved = 'campaign_night_route_solved';
const nightRouteData = 8.0;

enum RouteCheck { differentStops, missedTransfer, tooLate, success }

/// Times are minutes after 22:00. The hub is the shared stop between legs.
class BusLeg {
  final String hub;
  final int departure;
  final int arrival;
  const BusLeg(this.hub, this.departure, this.arrival);
}

class NightRoute {
  static const deadline = 25;
  static const transferMinutes = 2;

  final List<BusLeg> first;
  final List<BusLeg> second;

  NightRoute._(this.first, this.second);

  factory NightRoute.forSeed(int seed) {
    final rng = Rng(seed ^ 0x60af8d05);
    final hubs = rng.shuffled([tr('Парк', 'Park'), tr('Рынок', 'Market'), tr('Вокзал', 'Station')]);
    final early = rng.range(10, 13);
    final middle = rng.range(11, 14);
    final late = rng.range(14, 17);
    return NightRoute._(
      rng.shuffled([
        BusLeg(hubs[0], 2, early),
        BusLeg(hubs[1], 4, middle),
        BusLeg(hubs[2], 5, late),
      ]),
      rng.shuffled([
        BusLeg(hubs[0], early + 1, 22),
        BusLeg(hubs[1], middle + 3, 24),
        BusLeg(hubs[2], late + 3, 28),
      ]),
    );
  }

  RouteCheck check(int inbound, int outbound) {
    final a = first[inbound];
    final b = second[outbound];
    if (a.hub != b.hub) return RouteCheck.differentStops;
    if (b.departure - a.arrival < transferMinutes) {
      return RouteCheck.missedTransfer;
    }
    if (b.arrival > deadline) return RouteCheck.tooLate;
    return RouteCheck.success;
  }

  bool accepts(int inbound, int outbound) =>
      inbound >= 0 &&
      inbound < first.length &&
      outbound >= 0 &&
      outbound < second.length &&
      check(inbound, outbound) == RouteCheck.success;
}
