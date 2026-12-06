import 'package:material_ui/material_ui.dart';

import '../../core/activities/city_pilots.dart';
import '../../core/activities/route_audit.dart';
import '../../main.dart';
import '../../services/game_audio.dart';
import '../manga.dart';

class RouteAuditScreen extends StatefulWidget {
  const RouteAuditScreen({super.key});

  @override
  State<RouteAuditScreen> createState() => _RouteAuditScreenState();
}

class _RouteAuditScreenState extends State<RouteAuditScreen> {
  final _opened = <String>{};
  AuditTheory? _theory;
  String? _error;
  bool _busy = false;

  void _inspect(String title) {
    if (!_opened.contains(title)) setState(() => _opened.add(title));
  }

  void _check(AuditTheory theory) {
    GameScope.read(context).audio
        .play(theory.error == null ? GameCue.hit : GameCue.miss);
    setState(() {
      _theory = theory;
      _error = theory.error;
    });
  }

  Future<void> _confirm(AuditLead lead) async {
    final theory = _theory;
    if (_busy || theory == null || theory.error != null) return;

    setState(() => _busy = true);
    final result = await GameScope.read(context).submitRouteAudit(theory, lead);
    if (!mounted) return;
    if (result.ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _error = result.message;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final flags = GameScope.of(context).world?.flags;
    final witness = switch (flags == null
        ? null
        : PilotPackage.fromFlags(flags)) {
      PilotPackage.municipal => 'Пассажир из Озёрска',
      PilotPackage.logistics => 'Работница порта в Маячном',
      null => 'Пассажир ночного рейса',
    };
    final theory = _theory;
    final matched = theory != null && theory.error == null;
    return Scaffold(
      backgroundColor: Manga.ink,
      appBar: AppBar(
        title: Text(
          'РАЗБОР НОЧНОГО РЕЙСА',
          style: Manga.title(19, color: Manga.acid),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 20, 22),
              children: [
                if (matched) ...[
                  MangaPanel(
                    child: Text(
                      'Ночные поездки исключили из расчёта. После повторного прогона рейс вернулся.',
                      style: Manga.title(17),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'С чего начнём публичный разбор?',
                    style: Manga.title(18, color: Manga.paper),
                  ),
                  const SizedBox(height: 8),
                  for (final lead in AuditLead.values) ...[
                    MangaButton(
                      lead.label,
                      expand: true,
                      color: lead == AuditLead.rider ? Manga.acid : Manga.teal,
                      onPressed: _busy ? null : () => _confirm(lead),
                    ),
                    const SizedBox(height: 8),
                  ],
                ] else ...[
                  const Text(
                    'Сверьте хотя бы два материала и выясните, почему рейс исчез из прогноза.',
                    style: TextStyle(color: Manga.paper, fontSize: 15),
                  ),
                  const SizedBox(height: 10),
                  _Evidence(
                    icon: Icons.record_voice_over_outlined,
                    title: witness,
                    detail: '«Вчера в 22:10 нас было восемь. Сегодня автобус пропал из приложения».',
                    onOpen: _inspect,
                  ),
                  _Evidence(
                    icon: Icons.directions_bus_outlined,
                    title: 'Два рейса на карте',
                    detail: 'Улица открыта. Дневной рейс по ней остался в прогнозе, ночной исключили из-за нулевого спроса.',
                    onOpen: _inspect,
                  ),
                  _Evidence(
                    icon: Icons.receipt_long_outlined,
                    title: 'Журнал пересчёта',
                    detail: 'При пересчёте учитывались поездки до 20:00. С полной выборкой прогноз вернул рейс на 22:10.',
                    onOpen: _inspect,
                  ),
                  const SizedBox(height: 10),
                  for (final option in AuditTheory.values) ...[
                    MangaButton(
                      option.label,
                      expand: true,
                      color: Manga.paper,
                      onPressed: _opened.length < 2
                          ? null
                          : () => _check(option),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: _error == null
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 20, 12),
                child: MangaPanel(
                  color: Manga.paper,
                  shadow: Manga.pulse,
                  child: Semantics(liveRegion: true, child: Text(_error!)),
                ),
              ),
            ),
    );
  }
}

class _Evidence extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;
  final ValueChanged<String> onOpen;

  const _Evidence({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Material(
      color: Manga.paper,
      child: ExpansionTile(
        onExpansionChanged: (expanded) {
          if (expanded) onOpen(title);
        },
        leading: Icon(icon, color: Manga.ink),
        title: Text(title, style: Manga.title(15)),
        textColor: Manga.ink,
        collapsedTextColor: Manga.ink,
        iconColor: Manga.ink,
        collapsedIconColor: Manga.ink,
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [
          Text(detail, style: const TextStyle(color: Manga.ink, fontSize: 14)),
        ],
      ),
    ),
  );
}
