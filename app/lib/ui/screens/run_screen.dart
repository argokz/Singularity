import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../core/sim/run_generator.dart';
import '../../main.dart';
import '../manga.dart';
import '../tabs/agents_tab.dart';
import '../tabs/core_tab.dart';
import '../tabs/feed_tab.dart';
import '../tabs/map_tab.dart';
import 'event_card.dart';
import 'schedule_screen.dart';
import 'settings_screen.dart';

class RunScreen extends StatefulWidget {
  const RunScreen({super.key});

  @override
  State<RunScreen> createState() => _RunScreenState();
}

class _RunScreenState extends State<RunScreen> {
  int _tab = 0;
  final _shown = <String>{};
  bool _cardOpen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final w = GameScope.of(context).world;
    if (w == null || _cardOpen) return;
    final fresh = w.pending.where((p) => !_shown.contains(p.event.id)).toList();
    if (fresh.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(fresh.first.event.id));
    }
  }

  Future<void> _open(String eventId) async {
    if (_cardOpen || !mounted) return;
    _shown.add(eventId);
    _cardOpen = true;
    await Navigator.of(context).push(PageRouteBuilder(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => EventCardScreen(eventId: eventId),
      transitionsBuilder: (_, a, _, child) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(a), child: child),
      ),
    ));
    _cardOpen = false;
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world!;
    final light = game.profile.lightAnimations;
    final tabs = [
      CoreTab(light: light),
      const AgentsTab(),
      const MapTab(),
      const FeedTab(),
    ];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            ResourceStrip(w),
            _Header(w: w),
            if (w.pending.isNotEmpty) _PendingBanner(onOpen: _open),
            Expanded(child: tabs[_tab]),
          ],
        ),
      ),
      bottomNavigationBar: _BottomBar(
        index: _tab,
        badge: w.pending.length,
        onTap: (i) => setState(() => _tab = i),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final WorldState w;
  const _Header({required this.w});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final active = game.worldActiveNow;
    final next = game.nextWindow;
    final left = w.goal.deadlineTick - w.tick;
    final progress = goalProgress(w);
    return Container(
      decoration: const BoxDecoration(
        color: Manga.paper,
        border: Border(bottom: BorderSide(color: Manga.ink, width: 3)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Tag('ЭПОХА: ${eraTitles[w.era]!.toUpperCase()}'),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      active
                          ? 'мир живёт'
                          : 'мир спит${next != null ? ' до ${hhmm(next.hour * 60 + next.minute)}' : ''}',
                      overflow: TextOverflow.ellipsis,
                      style: Manga.title(13, color: active ? Manga.ink : Manga.muted),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  const Icon(Icons.flag, size: 18),
                  const SizedBox(width: 4),
                  Expanded(
                      child: Text(describeGoal(w),
                          style: const TextStyle(fontWeight: FontWeight.w800))),
                ]),
                const SizedBox(height: 5),
                Row(children: [
                  Expanded(child: InkBar(progress, color: Manga.teal)),
                  const SizedBox(width: 8),
                  Text('${(progress * 100).round()}% · $left тик.',
                      style: Manga.title(13, color: left < 5 ? Manga.danger : Manga.ink)),
                ]),
              ],
            ),
          ),
          PopupMenuButton<int>(
            icon: const Icon(Icons.more_vert),
            onSelected: (v) => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => v == 0 ? const ScheduleScreen() : const SettingsScreen())),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 0, child: Text('Расписание')),
              PopupMenuItem(value: 1, child: Text('Настройки')),
            ],
          ),
        ],
      ),
    );
  }
}

class _PendingBanner extends StatelessWidget {
  final void Function(String id) onOpen;
  const _PendingBanner({required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final p = game.world!.pending.first;
    final m = game.minutesLeft(p);
    final mm = m.floor();
    final ss = ((m - mm) * 60).floor();
    return GestureDetector(
      onTap: () => onOpen(p.event.id),
      child: Container(
        color: Manga.acid,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.mark_email_unread, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(p.event.title,
                  overflow: TextOverflow.ellipsis, style: Manga.title(16)),
            ),
            Text('${mm.toString().padLeft(2, '0')}:${ss.toString().padLeft(2, '0')}',
                style: Manga.title(18, color: m < 3 ? Manga.danger : Manga.ink)),
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final int index;
  final int badge;
  final ValueChanged<int> onTap;
  const _BottomBar({required this.index, required this.badge, required this.onTap});

  static const _items = [
    (Icons.psychology, 'Ядро'),
    (Icons.smart_toy, 'Агенты'),
    (Icons.map, 'Карта'),
    (Icons.newspaper, 'Лента'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Manga.ink,
        border: Border(top: BorderSide(color: Manga.teal, width: 3)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            for (var i = 0; i < _items.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: index == i,
                  label: _items[i].$2,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTap(i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      color: index == i ? Manga.acid : Colors.transparent,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_items[i].$1,
                              size: 24, color: index == i ? Manga.ink : Manga.paper),
                          Text(_items[i].$2,
                              style: Manga.title(12,
                                  color: index == i ? Manga.ink : Manga.paper)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
