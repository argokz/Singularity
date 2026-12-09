import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../core/difficulty.dart';
import '../../core/models.dart';
import '../../core/sim/contracts.dart';
import '../../core/sim/megaprojects.dart';
import '../../core/sim/news_forecasts.dart';
import '../../main.dart';
import '../manga.dart';
import '../screens/cutscene_screen.dart';
import 'megaprojects_panel.dart';

class FeedTab extends StatelessWidget {
  final ValueChanged<String> onOpenDecision;

  const FeedTab({super.key, required this.onOpenDecision});

  static const _icons = {
    LogKind.info: '•',
    LogKind.good: '✅',
    LogKind.bad: '⚠',
    LogKind.decision: '🗳',
    LogKind.news: '📰',
    LogKind.rival: '👾',
    LogKind.echo: '🔁',
  };

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world!;
    // только вышедшие в этой партии новости, свежие сверху
    final news = w.newsFeed.reversed.toList();
    final log = w.log.reversed.take(150).toList();
    final queue = [...w.pending]
      ..sort((a, b) => a.minutesLeft.compareTo(b.minutesLeft));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (queue.isNotEmpty) ...[
          Text(tr('РЕШЕНИЯ', 'DECISIONS'), style: Manga.label),
          const SizedBox(height: 6),
          for (final decision in queue)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(decision.event.title, style: Manga.title(16)),
              subtitle: Text(
                switch (w) {
                  final w when w.mode == GameMode.session && w.difficulty != Difficulty.singularity =>
                    tr('Время стоит, пока вы не решите', 'Time stands still until you decide'),
                  final w when w.mode == GameMode.session =>
                    tr('Осталось ${(game.minutesLeft(decision) / w.params.tickMinutes).ceil()} дн.', '${(game.minutesLeft(decision) / w.params.tickMinutes).ceil()} d left'),
                  _ => tr('Осталось ${game.minutesLeft(decision).ceil()} активных мин.', '${game.minutesLeft(decision).ceil()} active min left'),
                },
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => onOpenDecision(decision.event.id),
            ),
          const Divider(height: 24),
        ],
        // в «Сингулярности» контрактов нет — только мировые проекты
        // (контракт, принятый в прошлой эпохе, доживает свой срок)
        if (projectsOpen(w)) ...[
          if (w.contract != null) ...[
            _ContractPanel(w),
            const SizedBox(height: 16),
          ],
          MegaprojectsPanel(w: w),
        ] else
          _ContractPanel(w),
        const SizedBox(height: 16),
        Text(tr('МИРОВАЯ ЛЕНТА', 'WORLD FEED'), style: Manga.label),
        const SizedBox(height: 8),
        if (w.forecasts.isNotEmpty) _ForecastPanel(w),
        if (news.isEmpty)
          Text(
            w.newsQueue.isNotEmpty
                ? tr('Первая новость выйдет через ${(w.nextNewsTick - w.tick).clamp(1, 99)} дн.', 'The first news arrives in ${(w.nextNewsTick - w.tick).clamp(1, 99)} d.')
                : tr('Реальные новости появятся, когда игра подключится к серверу рассказчика.', 'Real news will appear once the game connects to the narrator server.'),
            style: const TextStyle(color: Manga.muted, fontSize: 13),
          ),
        if (news.isNotEmpty && w.newsQueue.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              tr('В очереди ещё ${w.newsQueue.length} · следующая через ${(w.nextNewsTick - w.tick).clamp(1, 99)} дн.', '${w.newsQueue.length} more queued · next in ${(w.nextNewsTick - w.tick).clamp(1, 99)} d.'),
              style: const TextStyle(color: Manga.muted, fontSize: 12),
            ),
          ),
        for (final n in news.take(10))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: MangaPanel(
              shadow: Manga.acid,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(n.headline, style: Manga.title(16)),
                  const SizedBox(height: 4),
                  Text(
                    tr('Основано на реальной новости от ${n.date}', 'Based on real news from ${n.date}'),
                    style: const TextStyle(fontSize: 12, color: Manga.muted),
                  ),
                  if (n.effects.isNotEmpty)
                    Text(
                      describeEffects(n.effects),
                      style: const TextStyle(fontSize: 13),
                    ),
                  if (w.newsNotes[n.id] != null) ...[
                    const SizedBox(height: 4),
                    Text(w.newsNotes[n.id]!,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  ],
                  if (forecastResolvedBy(w, n.id) case final f?) ...[
                    const SizedBox(height: 4),
                    Text(forecastVerdict(f),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  ],
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
        Text(tr('ЖУРНАЛ', 'LOG'), style: Manga.label),
        const SizedBox(height: 8),
        for (final l in log)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 40,
                  child: Text(
                    '${l.tick}',
                    style: const TextStyle(color: Manga.muted, fontSize: 12),
                  ),
                ),
                Text(_icons[l.kind]!, style: const TextStyle(fontSize: 14)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l.text,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: l.kind == LogKind.info
                          ? FontWeight.w400
                          : FontWeight.w700,
                      color: l.kind == LogKind.bad ? Manga.danger : Manga.ink,
                    ),
                  ),
                ),
                if (l.replay case final replay?)
                  CutsceneLink.replay(
                    replay,
                    title: l.text,
                    onPaper: true,
                    iconOnly: true,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ContractPanel extends StatelessWidget {
  final WorldState world;

  const _ContractPanel(this.world);

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final active = world.contract;
    final contract = active ?? contractOffer(world);
    final slot = contractSlot(world);
    return MangaPanel(
      shadow: Manga.pulse,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            active == null ? tr('КОНТРАКТЫ', 'CONTRACTS') : tr('АКТИВНЫЙ КОНТРАКТ', 'ACTIVE CONTRACT'),
            style: Manga.label,
          ),
          const SizedBox(height: 8),
          if (contract == null)
            Text(
              tr('Новое предложение появится после обновления контрактов.', 'A new offer appears after contracts refresh.'),
            )
          else ...[
            Text(contractSponsor(contract.kind), style: Manga.title(18)),
            const SizedBox(height: 6),
            Text(contractGoal(world, contract)),
            const SizedBox(height: 6),
            Text(
              tr('Награда: 💰 ${contract.reward.round()}. Не успеете — 👁 след в регионе +${contractPenalty(world).round()}%.', 'Reward: 💰 ${contract.reward.round()}. Miss it — 👁 trace in the region +${contractPenalty(world).round()}%.'),
            ),
            const SizedBox(height: 8),
            if (active == null) ...[
              Text(
                tr('Срок после принятия: ${contract.deadline - world.tick} дн.', 'Deadline after accepting: ${contract.deadline - world.tick} d.'),
              ),
              const SizedBox(height: 10),
              MangaButton(
                tr('ПРИНЯТЬ', 'ACCEPT'),
                onPressed: () async {
                  final result = await controller.takeContract(slot, contract);
                  if (!result.ok && context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(result.message)));
                  }
                },
              ),
            ] else ...[
              InkBar(contractProgress(world, contract) / contract.target),
              const SizedBox(height: 6),
              Text(
                tr('Прогресс ${contractProgress(world, contract).round()}/${contract.target.round()} · осталось ${contract.deadline - world.tick} дн.', 'Progress ${contractProgress(world, contract).round()}/${contract.target.round()} · ${contract.deadline - world.tick} d left'),
              ),
            ],
          ],
        ],
      ),
    );
  }
}


/// Прогнозы ядра: открытый прогноз и счёт.
class _ForecastPanel extends StatelessWidget {
  final WorldState w;
  const _ForecastPanel(this.w);

  @override
  Widget build(BuildContext context) {
    final open = openForecast(w);
    final topic = open == null ? null : forecastTopic(open.topic);
    final s = forecastScore(w);
    return Padding(
      key: const Key('forecast-panel'),
      padding: const EdgeInsets.only(bottom: 12),
      child: MangaPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('🔮 ПРОГНОЗЫ ЯДРА', '🔮 CORE FORECASTS'), style: Manga.label),
            if (topic != null) ...[
              const SizedBox(height: 4),
              Text(tr('Сейчас: ${topic.short}.', 'Now: ${topic.short}.'), style: Manga.title(15)),
              Text(
                switch (open!.stance) {
                  ForecastStance.agree => tr('Вы согласились. Проверим по следующей новости.', 'You agreed. We will check with the next news.'),
                  ForecastStance.dispute => tr('Вы спорите. Проверим по следующей новости.', 'You disagree. We will check with the next news.'),
                  ForecastStance.none => tr('Вы ещё не ответили. Проверим по следующей новости.', 'You have not answered yet. We will check with the next news.'),
                },
                style: const TextStyle(fontSize: 13),
              ),
            ],
            if (s.checked > 0) ...[
              const SizedBox(height: 4),
              Text(
                tr('Сбылись ${s.coreRight} из ${s.checked}', '${s.coreRight} of ${s.checked} came true') +
                    (s.answered == 0
                        ? ''
                        : tr(' · вы были правы в ${s.playerRight} из ${s.answered}',
                            ' · you were right in ${s.playerRight} of ${s.answered}')),
                style: const TextStyle(fontSize: 13, color: Manga.muted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
