import 'package:material_ui/material_ui.dart';

import '../../core/activities/night_route.dart';
import '../../core/l10n.dart';
import '../../main.dart';
import '../../services/game_audio.dart';
import '../manga.dart';

class NightRouteScreen extends StatefulWidget {
  const NightRouteScreen({super.key});

  @override
  State<NightRouteScreen> createState() => _NightRouteScreenState();
}

class _NightRouteScreenState extends State<NightRouteScreen> {
  late final _route = NightRoute.forSeed(GameScope.read(context).world!.seed);
  int? _first;
  int? _second;
  String? _feedback;
  bool _busy = false;

  static String _time(int minute) => '22:${minute.toString().padLeft(2, '0')}';

  void _select(int index, {required bool first}) {
    if (_busy) return;
    setState(() {
      if (first) {
        _first = index;
      } else {
        _second = index;
      }
      _feedback = null;
    });
  }

  Future<void> _check() async {
    final first = _first;
    final second = _second;
    if (first == null || second == null || _busy) return;
    final game = GameScope.read(context);
    final a = _route.first[first];
    final b = _route.second[second];
    final hint = switch (_route.check(first, second)) {
      RouteCheck.differentStops =>
        tr('Первый автобус прибывает на «${a.hub}», второй уходит с остановки «${b.hub}».', 'The first bus arrives at "${a.hub}", the second leaves from "${b.hub}".'),
      RouteCheck.missedTransfer =>
        tr('На пересадку остаётся ${b.departure - a.arrival} мин. Нужно минимум 2 минуты.', 'Only ${b.departure - a.arrival} min left to transfer. You need at least 2 minutes.'),
      RouteCheck.tooLate =>
        tr('Вы приедете в ${_time(b.arrival)}. Депо закроется в 22:25.', 'You would arrive at ${_time(b.arrival)}. The depot closes at 22:25.'),
      RouteCheck.success => null,
    };
    if (hint != null) {
      game.audio.play(GameCue.miss);
      setState(() => _feedback = hint);
      return;
    }

    setState(() => _busy = true);
    final result = await game.submitNightRoute(first, second);
    if (!mounted) return;
    if (result.ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _busy = false;
        _feedback = result.message;
      });
    }
  }

  Widget _leg(BusLeg leg, int index, {required bool first}) {
    final selected = (first ? _first : _second) == index;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: selected ? Manga.acid : Manga.paper,
        child: ListTile(
          selected: selected,
          selectedColor: Manga.ink,
          leading: Icon(
            selected ? Icons.check_circle : Icons.directions_bus_outlined,
          ),
          title: Text(
            first ? tr('Район → ${leg.hub}', 'District → ${leg.hub}') : tr('${leg.hub} → Депо', '${leg.hub} → Depot'),
            style: Manga.title(15),
          ),
          trailing: Text('${_time(leg.departure)}–${_time(leg.arrival)}'),
          onTap: _busy ? null : () => _select(index, first: first),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Manga.ink,
    appBar: AppBar(
      title: Text(tr('НОЧНОЙ МАРШРУТ', 'NIGHT ROUTE'), style: Manga.title(20, color: Manga.acid)),
    ),
    body: SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            tr('Подберите два автобуса. Пересадка на одной остановке занимает минимум 2 минуты. Приезжайте к 22:25.', 'Pick two buses. A transfer at one stop takes at least 2 minutes. Arrive by 22:25.'),
            style: TextStyle(color: Manga.paper, fontSize: 15),
          ),
          const SizedBox(height: 14),
          Text(tr('ИЗ РАЙОНА', 'FROM THE DISTRICT'), style: Manga.title(17, color: Manga.teal)),
          const SizedBox(height: 6),
          for (var i = 0; i < _route.first.length; i++)
            _leg(_route.first[i], i, first: true),
          const SizedBox(height: 10),
          Text(tr('ДО ДЕПО', 'TO THE DEPOT'), style: Manga.title(17, color: Manga.teal)),
          const SizedBox(height: 6),
          for (var i = 0; i < _route.second.length; i++)
            _leg(_route.second[i], i, first: false),
        ],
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
            MangaButton(
              tr('ПРОВЕРИТЬ МАРШРУТ', 'CHECK ROUTE'),
              expand: true,
              onPressed: _first == null || _second == null || _busy
                  ? null
                  : _check,
            ),
          ],
        ),
      ),
    ),
  );
}
