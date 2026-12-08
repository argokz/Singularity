import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/route_case.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/core_memory.dart';
import 'package:voskhod/core/sim/core_proposals.dart';
import 'package:voskhod/core/sim/deadline_cards.dart' show resumeLine;
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/game/map_changes.dart';

/// Эпизод ночного рейса целиком, через контроллер игры (как играет
/// человек): первая карточка → «Ответить …» → обещание → агент нанят и
/// отправлен → вернулся с делом → «Сшивка журнала» → вечерний рейс на
/// карте → предложение ядра с «Почему?» по сохранённым фактам → итог.
/// Части эпизода проверены отдельно (виджетами) в campaign_answer_test,
/// route_case_ui_test, core_memory_ui_test и map_tab_ui_test.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final country in ['kz', 'ng', 'jp']) {
    test('$country: эпизод ночного рейса от первой карточки до итога', () async {
      final start = generateRun(
        seed: 11,
        difficulty: Difficulty.intern,
        withCampaign: true,
        country: country,
      );
      SharedPreferences.setMockInitialValues({
        'voskhod_run_v1': jsonEncode(start.toJson()),
      });
      final game = await GameController.create(enableAudio: false);
      addTearDown(game.dispose);
      final w = game.world!;
      final guide = w.cast.guide;

      // 1. Первая карточка: вопрос героини страны, ответ — одной кнопкой.
      final question = w.pending.single.event;
      expect(question.title, 'Договор на салфетке');
      expect(castMemberBySpeaker(w.cast, question.speaker), same(guide));
      expect(campaignAnswerLabel(w, question), 'Ответить ${guide.name.dat}');
      for (var i = 0; i < question.choices.length; i++) {
        final price = choicePrice(w, question, i);
        expect(price.gives, isNotEmpty);
        expect(price.gets, isNotEmpty);
        expect(price.promise, isNotEmpty);
      }

      // 2. Ответ: обещание сохранено и видно одной фразой.
      expect(await game.decide(question.id, 0), isNotNull);
      final promise = w.promises[question.id]!;
      expect(promise, startsWith('Вы пообещали ${guide.name.dat}'));
      expect(
        w.memories.where((m) => m.kind == MemoryKind.promise),
        hasLength(1),
      );

      // 3. Первый агент нанят и отправлен на задание в родной регион.
      w.hallucination = 0; // без «сбоя модели»: исход зависит от шанса
      final hired = await game.hire(AgentClass.marketer, '');
      expect(hired.ok, isTrue, reason: hired.message);
      final agent = w.agent(hired.message)!;
      expect(w.agents.first.id, agent.id);
      final home = w.regions.first;

      // 4. Агент возвращается с первой удачей — и с делом о ведомостях.
      for (var tries = 0; w.routeCase == null && tries < 6; tries++) {
        if (agent.isIdle) {
          final sent = await game.mission(
            agent.id,
            MissionType.campaign,
            home.id,
          );
          expect(sent.ok, isTrue, reason: sent.message);
          expect(travellingAgents(w), contains(agent));
          expect(agentMapPosition(w, agent), isNotNull);
        }
        for (var d = 0; d < 12 && !agent.isIdle && w.isAlive; d++) {
          runTicks(w, 1);
          await _answerOthers(game);
        }
        expect(w.isAlive, isTrue);
      }
      final c = w.routeCase;
      expect(c, isNotNull, reason: 'первая удача первого агента');
      expect(c!.agentId, agent.id);
      expect(c.agentName, agent.name);
      final card = w.pending
          .singleWhere((p) => p.event.id == routeCaseEventId)
          .event;
      expect(card.speaker, agent.name);
      expect(card.text, contains(agent.name));
      expect(homeMapState(w), isNull, reason: 'дело ещё не решено');

      // 5. «Сшивка журнала»: сначала ошибка, потом верная остановка.
      final log = RouteCaseLog.of(w, c);
      final order = List.generate(log.count, (i) => i);
      final wrong = log.missing == 0 ? 1 : 0;
      expect((await game.submitRouteCase(order, wrong)).ok, isFalse);
      expect((await game.submitRouteCase(order, log.missing)).ok, isTrue);
      expect(c.status, RouteCaseStatus.found);

      // 6. Карта: вечерний рейс и освещённая остановка с объяснением.
      expect(w.routes.single.regionId, home.id);
      expect(homeMapState(w), HomeMapState.litStop);
      expect(homeMapCaption(w, HomeMapState.litStop), contains(c.missingStop));
      final reasons = homeMapReasons(w);
      expect(reasons.join(' '), contains(agent.name));
      expect(reasons.join(' '), contains(c.missingStop));
      final saved = game.saves.loadRun()!;
      expect(saved.routes.single.regionId, home.id);
      expect(homeMapState(saved), HomeMapState.litStop);

      // 7. Через несколько дней совет кооператива хочет закрыть рейс:
      // решает игрок. Игрок закрывает — ядро сразу возражает.
      String? disputeId;
      for (var d = 0; d < 14 && disputeId == null && w.isAlive; d++) {
        runTicks(w, 1);
        await game.sync(refreshStory: false);
        disputeId = w.pending
            .map((p) => p.event.id)
            .where((id) => id == coreDisputeEventId(CoreProposalKind.nightRoute))
            .firstOrNull;
        if (disputeId == null) await _answerOthers(game);
      }
      expect(disputeId, isNotNull, reason: 'спор о рейсе начался');
      final ask = w.pending.singleWhere((x) => x.event.id == disputeId).event;
      expect(ask.speaker, w.cast.guide.full.nom);
      expect(await game.decide(disputeId!, 0), isNotNull);
      final proposalId = coreProposalEventId(CoreProposalKind.nightRoute);
      final p = coreProposalOf(w, CoreProposalKind.nightRoute)!;
      final pitch = w.pending
          .singleWhere((x) => x.event.id == proposalId)
          .event;
      expect(pitch.speaker, w.core.name);
      expect(pitch.choices, hasLength(3));
      // довод — договор «Гаража», который заключил сам игрок
      expect(pitch.text, contains('Мы договорились'));

      // 8. «Почему?»: ядро цитирует сохранённые факты буква в букву.
      final why = coreProposalWhy(w, p);
      expect(why.facts, isNotEmpty);
      for (final f in why.facts) {
        expect(
          w.memories.any((m) => m.tick == f.tick && m.text == f.text),
          isTrue,
          reason: 'факт есть в памяти ядра: ${f.text}',
        );
        expect(why.text, contains(f.text));
      }
      expect(
        why.facts.any((f) => f.text.contains(c.missingStop)),
        isTrue,
        reason: 'факт дела агента: потерянная остановка',
      );

      // 9. Уступить ядру: рейс остаётся, итог виден в журнале, памяти
      // ядра и на финале.
      expect(await game.decide(proposalId, 0), isNotNull);
      expect(p.status, ProposalStatus.accepted);
      expect(w.routes.single.regionId, home.id);
      expect(homeMapState(w), HomeMapState.litStop);
      expect(
        w.log.any((l) => l.text.contains('вы уступили')),
        isTrue,
      );
      // наутро агент приносит итог именно этого решения
      runTicks(w, 1);
      await game.sync(refreshStory: false);
      final result = w.pending
          .singleWhere(
            (x) => x.event.id == coreResultEventId(CoreProposalKind.nightRoute),
          )
          .event;
      expect(result.speaker, agent.name);
      expect(result.title, 'Последний рейс');
      expect(await game.decide(result.id, 0), isNotNull);
      final lessons = shapingMemories(w);
      expect(lessons.length, inInclusiveRange(2, 3));
      expect(lessons.any((m) => m.kind == MemoryKind.promise), isTrue);
      expect(lessons.any((m) => m.kind == MemoryKind.proposal), isTrue);

      // 10. Возвращение после перерыва: строка помнит обещание или срок.
      final back = resumeLine(w);
      expect(back, isNotNull);
      expect(back, isNotEmpty);

      // всё пережило сохранение
      final again = game.saves.loadRun()!;
      expect(again.promises[question.id], promise);
      expect(
        coreProposalOf(again, CoreProposalKind.nightRoute)!.status,
        ProposalStatus.accepted,
      );
      expect(again.memories.map((m) => m.text), containsAll(why.facts.map((f) => f.text)));
    });
  }
}

/// Остальные карточки игрок решает вариантом по умолчанию (как по таймауту).
Future<void> _answerOthers(GameController game) async {
  final w = game.world!;
  for (final p in [...w.pending]) {
    final id = p.event.id;
    if (id == routeCaseEventId || isCoreProposalCard(id)) continue;
    await game.decide(id, defaultChoiceIndex(p.event));
  }
}
