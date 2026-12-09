import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../core/content/rival_diplomacy.dart';
import '../core/models.dart';
import '../core/sim/rival_deals.dart';
import '../game/world_map.dart';
import '../main.dart';
import 'manga.dart';

/// Список соперников на вкладке «Карта»: нажатие открывает переговоры.
class RivalsPanel extends StatelessWidget {
  final WorldState world;
  const RivalsPanel(this.world, {super.key});

  @override
  Widget build(BuildContext context) {
    final early = world.era.index < rivalDealsEra.index;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('СОПЕРНИКИ', 'RIVALS'), style: Manga.title(18)),
        if (early)
          Padding(
            padding: EdgeInsets.only(top: 2),
            child: Text(
              tr('Сделки и поглощения откроются в эпоху «Корпорация».', 'Deals and takeovers open in the Corporation era.'),
              style: TextStyle(fontSize: 12, color: Manga.muted),
            ),
          ),
        const SizedBox(height: 8),
        for (final rival in world.rivals)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: Manga.white,
              child: ListTile(
                key: ValueKey('rival-${rival.id}'),
                shape: Border(
                  left: BorderSide(color: mapRivalColor(world, rival.id), width: 3),
                  bottom: const BorderSide(color: Manga.ink, width: 1),
                ),
                dense: true,
                title: Text(rival.name, style: Manga.title(16)),
                subtitle: Text(rivalStatus(world, rival), style: const TextStyle(fontSize: 12)),
                trailing: Icon(
                  rival.absorbed ? Icons.check_circle : Icons.handshake,
                  color: early ? Manga.muted : Manga.ink,
                ),
                onTap: () => showRivalSheet(context, rival.id),
              ),
            ),
          ),
      ],
    );
  }
}

/// Короткий статус соперника для списка и шторки.
String rivalStatus(WorldState w, Rival r) {
  if (r.absorbed) {
    final perk = rivalPerks[r.personality]!;
    return tr('Поглощён · перк «${perk.title}»: ${perk.description}', 'Absorbed · perk "${perk.title}": ${perk.description}');
  }
  if (r.defeated) return tr('Повержен', 'Defeated');
  final base = tr('${rivalPersonalityTitles[r.personality]} · сила ${r.power.round()} · мир ${w.rivalWorldControl(r.id).toStringAsFixed(1)}%', '${rivalPersonalityTitles[r.personality]} · power ${r.power.round()} · world ${w.rivalWorldControl(r.id).toStringAsFixed(1)}%');
  if (w.tick < r.activeFrom) return tr('$base · пока дремлет', '$base · still dormant');
  if (inCartel(w, r)) return tr('$base · картель ещё ${r.cartelUntil - w.tick} дн.', '$base · cartel for ${r.cartelUntil - w.tick} more d');
  return base;
}

Future<void> showRivalSheet(BuildContext context, String rivalId) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      // лист не заезжает под строку состояния: светлые значки системы
      // остаются на тёмном фоне, а не тонут в кремовой бумаге
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Manga.paper,
      builder: (_) => _RivalSheet(rivalId),
    );

class _RivalSheet extends StatelessWidget {
  final String rivalId;
  const _RivalSheet(this.rivalId);

  @override
  Widget build(BuildContext context) {
    // подписка на контроллер: цены, запреты и реплика обновляются на лету
    final game = GameScope.of(context);
    final w = game.world;
    final r = w?.rival(rivalId);
    if (w == null || r == null) return const SizedBox.shrink();
    final perk = rivalPerks[r.personality]!;
    final general = dealsBlocker(w, r);
    Future<void> deal(RivalDeal d, {String? regionId}) =>
        GameScope.read(context).rivalDeal(r.id, d, regionId: regionId);

    final absorb = absorbCost(w);
    final absorbNo = absorbBlocker(w, r);
    final cartelOn = inCartel(w, r);
    final cartelNo = cartelBlocker(w, r);
    final regions = buyoutRegions(w, r);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(r.name, style: Manga.title(25)),
            const SizedBox(height: 4),
            Text(rivalStatus(w, r)),
            if (r.line.isNotEmpty) ...[
              const SizedBox(height: 10),
              MangaPanel(
                color: Manga.white,
                padding: const EdgeInsets.all(12),
                child: Text('«${r.line}»', style: const TextStyle(fontStyle: FontStyle.italic)),
              ),
            ],
            if (general != null && !r.absorbed) ...[
              const SizedBox(height: 12),
              _Blocker(general),
            ],
            if (!r.defeated) ...[
              const SizedBox(height: 16),
              _Section(
                title: RivalDeal.buyout.title.toUpperCase(),
                text: tr('Забрать до ${buyoutChunk.round()}% его доли в регионе: ваш контроль растёт, соперник слабеет, след в регионе +${buyoutTrace.round()}.', 'Take up to ${buyoutChunk.round()}% of its share in a region: your control grows, the rival weakens, trace in the region +${buyoutTrace.round()}.'),
                children: [
                  if (regions.isEmpty)
                    _Blocker(tr('У соперника нет долей, которые можно выкупить', 'The rival has no shares you can buy out'))
                  else ...[
                    // запрет картеля общий для всех регионов — одна строка, а не под каждым
                    if (cartelOn && general == null)
                      _Blocker(tr('Пока действует картель, доли не продаются', 'No share sales while the cartel is active')),
                    for (final region in regions)
                      _BuyoutRow(
                        world: w,
                        rival: r,
                        region: region,
                        onBuy: () => deal(RivalDeal.buyout, regionId: region.id),
                      ),
                  ],
                ],
              ),
              _Section(
                title: RivalDeal.cartel.title.toUpperCase(),
                text: tr('На $cartelDays дн.: след растёт на ${((1 - cartelTraceMult) * 100).round()}% медленнее, законы смягчаются, соперник не трогает ваши доли и агентов. Но он крепнет. Досрочный разрыв: 🛡 −${cartelBreakMask.round()}. После картеля новый — не раньше чем через $cartelCooldownDays дн.', 'For $cartelDays d: trace grows ${((1 - cartelTraceMult) * 100).round()}% slower, laws soften, the rival leaves your shares and agents alone. But it grows stronger. Early break: 🛡 −${cartelBreakMask.round()}. After a cartel, a new one only after $cartelCooldownDays d.'),
                children: [
                  if (cartelOn) ...[
                    Text(tr('Действует ещё ${r.cartelUntil - w.tick} дн.', 'Active for ${r.cartelUntil - w.tick} more d.'),
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    MangaButton(
                      tr('РАЗОРВАТЬ · 🛡 −${cartelBreakMask.round()}', 'BREAK · 🛡 −${cartelBreakMask.round()}'),
                      expand: true,
                      color: Manga.danger,
                      onPressed: () => deal(RivalDeal.cartelBreak),
                    ),
                  ] else ...[
                    if (cartelNo != null && general == null) _Blocker(cartelNo),
                    MangaButton(
                      tr('ЗАКЛЮЧИТЬ · 💰 ${compact(cartelCost(w))}', 'SIGN · 💰 ${compact(cartelCost(w))}'),
                      expand: true,
                      onPressed: cartelNo == null ? () => deal(RivalDeal.cartel) : null,
                    ),
                  ],
                ],
              ),
              _Section(
                title: RivalDeal.absorb.title.toUpperCase(),
                text: tr('Только ослабленного (сила ≤ ${absorbPowerLimit.round()}). Соперник выбывает, половина его долей переходит к вам. Перк навсегда: «${perk.title}» — ${perk.description}.', 'Only a weakened one (power ≤ ${absorbPowerLimit.round()}). The rival drops out, half its shares pass to you. Permanent perk: "${perk.title}" — ${perk.description}.'),
                children: [
                  if (absorbNo != null && general == null) _Blocker(absorbNo),
                  if (absorbNo == null && cartelOn)
                    _Blocker(tr('Он ваш партнёр по картелю: поглощение разорвёт картель, 🛡 −${cartelBreakMask.round()}.', 'It is your cartel partner: absorbing breaks the cartel, 🛡 −${cartelBreakMask.round()}.')),
                  MangaButton(
                    cartelOn
                        ? tr('ПОГЛОТИТЬ · 💰 ${compact(absorb.money)} · 📊 ${compact(absorb.data)} · 🛡 −${cartelBreakMask.round()}', 'ABSORB · 💰 ${compact(absorb.money)} · 📊 ${compact(absorb.data)} · 🛡 −${cartelBreakMask.round()}')
                        : tr('ПОГЛОТИТЬ · 💰 ${compact(absorb.money)} · 📊 ${compact(absorb.data)}', 'ABSORB · 💰 ${compact(absorb.money)} · 📊 ${compact(absorb.data)}'),
                    expand: true,
                    onPressed: absorbNo == null ? () => deal(RivalDeal.absorb) : null,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final String text;
  final List<Widget> children;
  const _Section({required this.title, required this.text, required this.children});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Manga.title(16)),
            const SizedBox(height: 2),
            Text(text, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      );
}

class _BuyoutRow extends StatelessWidget {
  final WorldState world;
  final Rival rival;
  final Region region;
  final VoidCallback onBuy;
  const _BuyoutRow({required this.world, required this.rival, required this.region, required this.onBuy});

  @override
  Widget build(BuildContext context) {
    final blocker = buyoutBlocker(world, rival, region);
    final share = buyoutShare(rival, region);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(region.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(
                  tr('Его доля ${(region.rivalControl[rival.id] ?? 0).round()}% · ваша ${region.control.round()}%', 'Rival\'s share ${(region.rivalControl[rival.id] ?? 0).round()}% · yours ${region.control.round()}%'),
                  style: const TextStyle(fontSize: 12),
                ),
                if (blocker != null && dealsBlocker(world, rival) == null && !inCartel(world, rival))
                  Text(blocker,
                      style: const TextStyle(fontSize: 12, color: Manga.danger, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          MangaButton(
            '${share.round()}% · 💰 ${compact(buyoutCost(world, rival, region))}',
            fontSize: 14,
            onPressed: blocker == null ? onBuy : null,
          ),
        ],
      ),
    );
  }
}

class _Blocker extends StatelessWidget {
  final String text;
  const _Blocker(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          text,
          style: const TextStyle(fontSize: 13, color: Manga.danger, fontWeight: FontWeight.w800),
        ),
      );
}
