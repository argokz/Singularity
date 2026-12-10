import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../core/models.dart';
import '../../core/sim/council.dart';
import '../../main.dart';
import '../manga.dart';

/// Заседание совета региона: девять мест, карты и голосование.
class CouncilScreen extends StatefulWidget {
  const CouncilScreen({super.key});

  @override
  State<CouncilScreen> createState() => _CouncilScreenState();
}

class _CouncilScreenState extends State<CouncilScreen> {
  final _cards = <CouncilCard>{};
  String? _result;
  bool? _won;
  String? _error;
  bool _busy = false;

  Future<void> _vote() async {
    if (_busy) return;
    setState(() => _busy = true);
    final r = await GameScope.read(context).castCouncilVote({..._cards});
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r.ok) {
        _result = r.message;
        _won = r.won;
      } else {
        _error = r.message;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world;
    final result = _result;
    if (result != null) return _ResultView(text: result, won: _won ?? false);
    final s = w?.council;
    final r = w == null ? null : councilRegion(w);
    if (w == null || s == null || r == null) {
      return Scaffold(
        backgroundColor: Manga.ink,
        appBar: AppBar(title: Text(tr('СОВЕТ РЕГИОНА', 'REGIONAL COUNCIL'), style: Manga.title(19, color: Manga.acid))),
        body: Center(child: Text(tr('Заседание уже прошло.', 'The session is already over.'), style: TextStyle(color: Manga.paper))),
      );
    }
    final bill = councilBillOf(s);
    final votes = councilVotes(w, r, _cards);
    final win = votes >= councilMajority;
    return Scaffold(
      backgroundColor: Manga.ink,
      appBar: AppBar(title: Text(tr('СОВЕТ РЕГИОНА', 'REGIONAL COUNCIL'), style: Manga.title(19, color: Manga.acid))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 20, 22),
              children: [
                MangaPanel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('«${r.name}» · ${bill.title}', style: Manga.title(18)),
                    const SizedBox(height: 4),
                    Text(bill.text),
                    const SizedBox(height: 6),
                    Text(tr('Вам нужно, чтобы ${bill.goal}.', 'Your goal: ${bill.goal}.'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  ]),
                ),
                const SizedBox(height: 14),
                _Seats(votes: votes),
                const SizedBox(height: 6),
                Text(
                  tr('За вашу позицию $votes из $councilSeats · нужно $councilMajority', 'For your position: $votes of $councilSeats · need $councilMajority'),
                  key: const Key('council-tally'),
                  style: Manga.title(16, color: win ? Manga.acid : Manga.pulse),
                ),
                const SizedBox(height: 14),
                Text(tr('КАРТЫ · не больше $councilMaxCards', 'CARDS · at most $councilMaxCards'), style: Manga.label.copyWith(color: Manga.paper)),
                const SizedBox(height: 6),
                for (final c in CouncilCard.values)
                  _CardTile(
                    card: c,
                    world: w,
                    region: r,
                    chosen: _cards.contains(c),
                    chosenSet: _cards,
                    full: _cards.length >= councilMaxCards,
                    onToggle: _busy
                        ? null
                        : () => setState(() {
                              _error = null;
                              if (!_cards.remove(c)) _cards.add(c);
                            }),
                  ),
                const SizedBox(height: 10),
                // итог до голосования: что спишется и что останется
                if (_cards.isNotEmpty) ...[
                  Text(
                    _totalLine(w, councilCost(w, _cards)),
                    key: const Key('council-total'),
                    style: Manga.title(15, color: Manga.paper),
                  ),
                  const SizedBox(height: 8),
                ],
                MangaButton(
                  tr('ГОЛОСОВАНИЕ', 'VOTE'),
                  key: const Key('council-vote'),
                  icon: Icons.how_to_vote,
                  expand: true,
                  onPressed: _busy ? null : _vote,
                ),
                if (_error case final e?) ...[
                  const SizedBox(height: 8),
                  Text(e, style: const TextStyle(color: Manga.danger, fontWeight: FontWeight.w800)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Seats extends StatelessWidget {
  final int votes;
  const _Seats({required this.votes});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < councilSeats; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Icon(
                Icons.event_seat,
                size: 30,
                color: i < votes ? Manga.acid : Manga.muted,
              ),
            ),
        ],
      );
}

/// «Итого: 💰 −140 (останется 65)».
String _totalLine(WorldState w, ({double money, double data}) cost) {
  final parts = [
    if (cost.money > 0) tr('💰 −${cost.money.round()} (останется ${(w.res.money - cost.money).round()})', '💰 −${cost.money.round()} (${(w.res.money - cost.money).round()} left)'),
    if (cost.data > 0) tr('📊 −${cost.data.round()} (останется ${(w.res.data - cost.data).round()})', '📊 −${cost.data.round()} (${(w.res.data - cost.data).round()} left)'),
  ];
  return parts.isEmpty ? tr('Итого: карты бесплатны', 'Total: the cards are free') : tr('Итого: ${parts.join(' · ')}', 'Total: ${parts.join(' · ')}');
}

class _CardTile extends StatelessWidget {
  final CouncilCard card;
  final WorldState world;
  final Region region;
  final bool chosen;
  final Set<CouncilCard> chosenSet;
  final bool full;
  final VoidCallback? onToggle;

  const _CardTile({
    required this.card,
    required this.world,
    required this.region,
    required this.chosen,
    required this.chosenSet,
    required this.full,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final blocker = councilCardBlocker(world, region, card, chosen: chosenSet);
    final enabled = onToggle != null && (chosen || (blocker == null && !full));
    final votes = councilCardVotes(world, card);
    final cost = [
      if (card.moneyCost(world) > 0) '💰 −${card.moneyCost(world).round()}',
      if (card.dataCost(world) > 0) '📊 −${card.dataCost(world).round()}',
    ].join('  ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MangaPanel(
        key: Key('council-card-${card.name}'),
        color: chosen ? Manga.acid : (enabled ? Manga.paper : Manga.muted),
        onTap: enabled ? onToggle : null,
        child: Row(
          children: [
            Icon(chosen ? Icons.check_box : Icons.check_box_outline_blank, color: Manga.ink),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${card.title} · +$votes ${votes == 1 ? tr('голос', 'vote') : tr('голоса', 'votes')}', style: Manga.title(15)),
                Text(card.text, style: const TextStyle(fontSize: 13)),
                Text(
                  [if (cost.isNotEmpty) cost, card.sideNote].join(' · '),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                if (blocker != null && !chosen)
                  Text(blocker, style: const TextStyle(fontSize: 13, color: Manga.danger)),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultView extends StatelessWidget {
  final String text;
  final bool won;
  const _ResultView({required this.text, required this.won});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Manga.ink,
        appBar: AppBar(title: Text(tr('СОВЕТ РЕГИОНА', 'REGIONAL COUNCIL'), style: Manga.title(19, color: Manga.acid))),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(won ? tr('СОВЕТ ЗА ВАС', 'THE COUNCIL BACKS YOU') : tr('СОВЕТ ПРОТИВ', 'THE COUNCIL IS AGAINST YOU'), style: Manga.title(30, color: won ? Manga.acid : Manga.pulse)),
              const SizedBox(height: 10),
              MangaPanel(child: Text(text, key: const Key('council-result'), style: Manga.title(16))),
              const SizedBox(height: 16),
              MangaButton(tr('ГОТОВО', 'DONE'), expand: true, onPressed: () => Navigator.of(context).pop(true)),
            ],
          ),
        ),
      );
}
