import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:voskhod/core/activities/route_case.dart';
import 'package:voskhod/core/content/ai_lines.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/content/codex.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/ai_mind.dart';
import 'package:voskhod/core/sim/bot.dart';
import 'package:voskhod/core/sim/codex_rules.dart';
import 'package:voskhod/core/sim/core_memory.dart';
import 'package:voskhod/core/sim/core_proposals.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/services/story_api.dart';

import 'route_case_test.dart' show addAgent, campaignWorld, succeed;

/// Кампания, где первый агент сшил журнал (вечерний рейс на карте).
WorldState foundWorld({int seed = 42}) {
  final w = campaignWorld(seed: seed);
  succeed(w, addAgent(w, 'Ника'));
  final log = RouteCaseLog.of(w, w.routeCase!);
  expect(
    solveRouteCase(w, List.generate(log.count, (i) => i), log.missing),
    isNull,
  );
  return w;
}

/// Дождаться предложения ядра и выдать авторскую карточку. В споре о рейсе
/// игрок сначала закрывает рейс — тогда приходит возражение ядра.
CoreProposal propose(WorldState w, CoreProposalKind kind) {
  for (var i = 0; i < 10 && coreProposalDue(w) == null; i++) {
    w.tick++;
  }
  expect(coreProposalDue(w), kind);
  deliverCoreProposal(w, kind);
  if (isCoreDispute(kind)) resolveDecision(w, coreDisputeEventId(kind), 0);
  return coreProposalOf(w, kind)!;
}

/// Карточка для теста: только то, что важно проверке.
StoryEvent ev({
  required String id,
  String title = '',
  String text = '',
  String speaker = '',
  DeadlineClass deadlineClass = DeadlineClass.normal,
  required List<Choice> choices,
}) => StoryEvent(
  id: id,
  title: title,
  text: text,
  speaker: speaker,
  artKey: 'scene_generic',
  deadlineClass: deadlineClass,
  fingerprint: id,
  choices: choices,
);

StoryEvent card(WorldState w, String id) =>
    w.pending.singleWhere((p) => p.event.id == id).event;

void main() {
  group('память ядра', () {
    test('записывает обещание, дело агента, Кодекс и его нарушение', () {
      final w = foundWorld();
      // ответ на вопрос «Гаража» (вариант 0): жители проверяют прогноз
      final promise = w.memories.firstWhere(
        (m) => m.kind == MemoryKind.promise,
      );
      expect(promise.text, 'По твоему слову жители сами проверяют мой прогноз.');
      expect(promise.pinned, isTrue);
      expect(promise.refs, contains('campaign_pilot_open'));

      final agent = w.memories.lastWhere((m) => m.kind == MemoryKind.agent);
      expect(agent.text, contains('Ника сшила журнал'));
      expect(agent.text, contains(w.routeCase!.missingStop));
      expect(agent.text, contains('не было в моих данных'));
      expect(agent.refs, containsAll(['route', 'stop:${w.routeCase!.missingStop}']));
      expect(agent.tick, w.tick);

      w.era = Era.startup; // Кодекс открывается со «Стартапа»
      final d = codexOffers(w).first;
      expect(adoptDirective(w, d.id).ok, isTrue);
      final codex = w.memories.last;
      expect(codex.kind, MemoryKind.codex);
      expect(codex.text, contains(d.title));
      expect(codex.refs, contains('codex:${d.id}'));
      expect(codex.pinned, isTrue);

      // нарушение директивы: карточка с вариантом под запретом
      final forbidden = d.forbids.first;
      final e = ev(
        id: 'evt_break',
        title: 'Соблазн',
        text: '',
        choices: [
          Choice(label: 'Честно', effects: const {}, tags: const []),
          Choice(label: 'Против правила', effects: const {}, tags: [forbidden]),
        ],
      );
      w.pending.add(PendingDecision(event: e, minutesLeft: 60));
      expect(violateCodex(w, e, 1), isNotNull);
      expect(w.memories.last.text, contains('ради «Против правила»'));
      expect(w.memories.last.refs, contains('codex_break'));
    });

    test('решение по таймауту и судьбоносная карточка тоже запоминаются', () {
      final w = campaignWorld();
      final critical = ev(
        id: 'evt_big',
        title: 'Большой выбор',
        text: '',
        deadlineClass: DeadlineClass.critical,
        choices: [Choice(label: 'Рискнуть', effects: const {})],
      );
      final small = ev(
        id: 'evt_small',
        title: 'Мелочь',
        text: '',
        choices: [Choice(label: 'Ладно', effects: const {})],
      );
      final late = ev(
        id: 'evt_late',
        title: 'Опоздали',
        text: '',
        choices: [Choice(label: 'Как вышло', effects: const {})],
      );
      for (final e in [critical, small, late]) {
        w.pending.add(PendingDecision(event: e, minutesLeft: 60));
      }
      final before = w.memories.length;
      resolveDecision(w, 'evt_big', 0);
      resolveDecision(w, 'evt_small', 0);
      resolveDecision(w, 'evt_late', 0, timedOut: true);
      final added = w.memories.skip(before).map((m) => m.text).toList();
      expect(added, [
        'Твой выбор в деле «Большой выбор»: «Рискнуть».',
        'Срок вышел, и в деле «Опоздали» решать пришлось мне: «Как вышло».',
      ]);
    });

    test('ограничена: 40 последних фактов и 16 закреплённых, без повторов', () {
      final w = campaignWorld(campaign: false);
      w.memories.clear();
      for (var i = 0; i < 20; i++) {
        w.tick = i;
        remember(w, MemoryKind.promise, 'ключ $i', pinned: true);
      }
      for (var i = 0; i < 60; i++) {
        w.tick = 100 + i;
        remember(w, MemoryKind.decision, 'факт $i');
      }
      remember(w, MemoryKind.decision, 'факт 59');
      final pinned = w.memories.where((m) => m.pinned).toList();
      final loose = w.memories.where((m) => !m.pinned).toList();
      expect(pinned, hasLength(coreMemoryPinnedLimit));
      expect(loose, hasLength(coreMemoryLimit));
      // закреплены самые свежие ключевые; старые обычные вытеснены
      expect(pinned.first.text, 'ключ 4');
      expect(loose.last.text, 'факт 59');
      expect(w.memories.where((m) => m.text == 'факт 59'), hasLength(1));
      expect(w.memories.any((m) => m.text == 'факт 0'), isFalse);
      // пустые факты не пишутся
      final n = w.memories.length;
      remember(w, MemoryKind.decision, '   ');
      expect(w.memories, hasLength(n));
    });

    test('сохраняется и терпит старые и битые сохранения', () {
      final w = foundWorld();
      final p = propose(w, CoreProposalKind.nightRoute);
      final again = WorldState.fromJson(
        jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>,
      );
      expect(again.memories.map((m) => m.text), w.memories.map((m) => m.text));
      expect(again.memories.map((m) => m.pinned), w.memories.map((m) => m.pinned));
      expect(again.memories.last.refs, w.memories.last.refs);
      final q = again.proposals.single;
      expect(q.kind, p.kind);
      expect(q.status, ProposalStatus.open);
      expect(q.facts.map((f) => f.text), p.facts.map((f) => f.text));

      // мир до «Памяти ядра»: полей нет — пустые списки
      final old = w.toJson()
        ..remove('memories')
        ..remove('proposals');
      final legacy = WorldState.fromJson(
        jsonDecode(jsonEncode(old)) as Map<String, dynamic>,
      );
      expect(legacy.memories, isEmpty);
      expect(legacy.proposals, isEmpty);

      // мусор в полях не ломает загрузку
      final broken = w.toJson()
        ..['memories'] = [
          'строка',
          {'tick': 'x', 'kind': 'nope', 'text': 'факт'},
          {'text': ''},
        ]
        ..['proposals'] = [
          {'kind': '', 'tick': 1},
          {'kind': 'nightRoute', 'status': 'странный', 'facts': 'нет'},
        ];
      final fixed = WorldState.fromJson(
        jsonDecode(jsonEncode(broken)) as Map<String, dynamic>,
      );
      expect(fixed.memories.single.kind, MemoryKind.decision);
      expect(fixed.proposals.single.status, ProposalStatus.open);
      expect(fixed.proposals.single.facts, isEmpty);

      // предложение неизвестного вида (из другой версии игры) не ломает
      // проверку и не держит очередь предложений
      final fresh = foundWorld();
      final future = fresh.toJson()
        ..['proposals'] = [
          {'kind': 'future_kind', 'tick': 1, 'status': 'checking', 'facts': []},
        ];
      final loaded = WorldState.fromJson(
        jsonDecode(jsonEncode(future)) as Map<String, dynamic>,
      );
      expect(coreCheckDue(loaded), isNull);
      deliverCoreCheck(loaded);
      expect(loaded.pending, isEmpty);
      for (var i = 0; i < 10 && coreProposalDue(loaded) == null; i++) {
        loaded.tick++;
      }
      expect(coreProposalDue(loaded), CoreProposalKind.nightRoute);
    });

    test('уходит рассказчику в запросе карточки', () async {
      final w = foundWorld();
      late Map<String, dynamic> sent;
      final api = StoryApi(
        baseUrl: '192.168.1.5:8787',
        deviceId: 'device-test-1234',
        client: MockClient((req) async {
          sent = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response('{}', 500);
        }),
      );
      await api.fetchEvent(w, fingerprints: const []);
      final memories = (sent['memories'] as List).cast<Map>();
      expect(memories, isNotEmpty);
      expect(memories.length, lessThanOrEqualTo(coreMemoryForNarrator));
      expect(
        memories.map((m) => m['text']),
        contains(w.memories.lastWhere((m) => m.kind == MemoryKind.agent).text),
      );
      expect(memories.first.keys, containsAll(['tick', 'kind', 'text']));

      final empty = generateRun(seed: 3, difficulty: Difficulty.engineer);
      empty.memories.clear();
      await api.fetchEvent(empty, fingerprints: const []);
      expect(sent.containsKey('memories'), isFalse);
    });
  });

  group('предложение ядра и «Почему?»', () {
    test('через несколько дней после дела ядро возражает против закрытия', () {
      final w = foundWorld();
      expect(coreProposalDue(w), isNull, reason: 'не в тот же день');
      final solved = w.tick;
      final p = propose(w, CoreProposalKind.nightRoute);
      expect(w.tick - solved, inInclusiveRange(coreProposalMinDelay, coreProposalMaxDelay));
      final e = card(w, coreProposalEventId(CoreProposalKind.nightRoute));
      expect(e.title, '${w.core.name} против закрытия рейса');
      expect(e.speaker, w.core.name);
      expect(e.choices, hasLength(3));
      expect(e.choices[0].label, 'Оставить рейс, как просит ядро');
      expect(e.choices[1].label, 'Запросить ведомость (1 дн.)');
      expect(e.choices[2].label, 'Настоять на закрытии');
      expect(campaignEventLabel(e), 'ЯДРО ВОЗРАЖАЕТ');
      // своей идеи и капризов у собственного предложения нет
      w.hallucination = 90;
      expect(aiOwnChoiceAvailable(w, e), isFalse);
      expect(aiBoredChoiceIndex(w, e), isNull);
      // второе такое же предложение не приходит
      expect(coreProposalDue(w), isNull);
      deliverCoreProposal(w, CoreProposalKind.nightRoute);
      expect(w.proposals, hasLength(1));
      expect(p.facts, isNotEmpty);
    });

    test('«Почему?» цитирует сохранённые факты буква в букву', () {
      final w = foundWorld();
      final p = propose(w, CoreProposalKind.nightRoute);
      final why = coreProposalWhy(w, p);
      final stored = memoriesWith(w, 'route');
      expect(stored, isNotEmpty);
      for (final m in stored) {
        expect(why.text, contains('День ${m.tick}: ${m.text}'));
        expect(w.memories.map((x) => x.text), contains(m.text));
      }
      expect(why.text, contains(w.routeCase!.missingStop));
      expect(why.conclusion, contains('рейс нужен'));
      // память потом меняется, а объяснение — нет: оно хранит копии
      final before = why.text;
      w.memories.clear();
      expect(coreProposalWhy(w, p).text, before);
    });

    test('согласие: рейс остаётся, ядро заботливее и это помнит', () {
      final w = foundWorld();
      propose(w, CoreProposalKind.nightRoute);
      final care = w.habits[Habit.care]!;
      final money = w.res.money;
      resolveDecision(w, coreProposalEventId(CoreProposalKind.nightRoute), 0);
      final p = coreProposalOf(w, CoreProposalKind.nightRoute)!;
      expect(p.status, ProposalStatus.accepted);
      expect(w.routes, hasLength(1));
      expect(w.res.money, lessThan(money));
      expect(w.habits[Habit.care]!, greaterThan(care));
      expect(w.memories.last.kind, MemoryKind.proposal);
      expect(w.memories.last.text, contains('после моего возражения'));
      expect(w.memories.last.pinned, isTrue);
    });

    test('отмена под свою ответственность: рейс пропадает, ядро помнит', () {
      final w = foundWorld();
      propose(w, CoreProposalKind.nightRoute);
      final ambition = w.habits[Habit.ambition]!;
      resolveDecision(w, coreProposalEventId(CoreProposalKind.nightRoute), 2);
      final p = coreProposalOf(w, CoreProposalKind.nightRoute)!;
      expect(p.status, ProposalStatus.overruled);
      expect(w.routes, isEmpty, reason: 'рейс закрыли — он исчезает с карты');
      expect(w.habits[Habit.ambition]!, greaterThan(ambition));
      final m = w.memories.last;
      expect(m.text, contains('по твоему слову'));
      expect(m.text, contains('Ответственность теперь на тебе'));
      expect(m.pinned, isTrue);
      // реплики ядра и следующее предложение помнят отмену
      expect(coreProposalLines(w).first, contains('отменили'));
      expect(coreRapportLine(w), contains('моё предложение отменили'));
    });

    test('ведомость: немного 📊, на следующий день подтверждает или опровергает', () {
      for (final result in [ProposalCheck.confirmed, ProposalCheck.refuted]) {
        final w = foundWorld();
        final p = propose(w, CoreProposalKind.nightRoute);
        final data = w.res.data;
        resolveDecision(w, coreProposalEventId(CoreProposalKind.nightRoute), 1);
        expect(w.res.data, lessThan(data));
        expect(p.status, ProposalStatus.checking);
        expect(p.check, isNot(ProposalCheck.none));
        expect(p.checkTick - w.tick, 1);
        expect(w.memories.last.text, contains('запросить ведомость'));
        p.check = result; // исход задаём явно, чтобы проверить обе ветки
        expect(coreCheckDue(w), isNull);
        deliverCoreCheck(w);
        expect(w.pending.where((x) => x.event.id.startsWith('core_check_')), isEmpty);
        w.tick = p.checkTick;
        deliverCoreCheck(w);
        expect(p.status, ProposalStatus.checked);
        final e = card(w, coreCheckEventId(CoreProposalKind.nightRoute));
        expect(campaignEventLabel(e), 'ВЕДОМОСТЬ');
        // ведомость приносит агент, а не ядро
        expect(e.speaker, 'Ника');
        expect(e.text, startsWith('Ника приносит ведомость'));
        expect(e.choices, hasLength(2));
        expect(coreProposalDue(w), isNull, reason: 'пока проверка не решена');
        if (result == ProposalCheck.confirmed) {
          expect(e.title, 'Ведомость подтвердила ядро');
          expect(e.text, contains('Данные ядра верны'));
          resolveDecision(w, e.id, 0);
          expect(p.status, ProposalStatus.accepted);
          expect(w.routes, hasLength(1));
        } else {
          expect(e.title, 'Ведомость не подтвердила ядро');
          expect(e.text, contains('устарели'));
          resolveDecision(w, e.id, 0);
          expect(p.status, ProposalStatus.dropped);
          expect(w.routes, isEmpty);
          expect(w.memories.last.text, contains('Хорошо, что мы проверили'));
        }
      }
    });

    test('исход проверки зависит от 🧠, но не от ГСЧ мира', () {
      final w = foundWorld();
      w.hallucination = 0;
      expect(coreCheckConfirmChance(w), closeTo(0.9, 1e-9));
      w.hallucination = 100;
      expect(coreCheckConfirmChance(w), closeTo(0.45, 1e-9));
      w.hallucination = 30;
      propose(w, CoreProposalKind.nightRoute);
      final rng = w.rngState;
      resolveDecision(w, coreProposalEventId(CoreProposalKind.nightRoute), 1);
      expect(w.rngState, rng);
    });

    test('позже ядро предлагает новое — из обещаний и Кодекса', () {
      final w = foundWorld();
      propose(w, CoreProposalKind.nightRoute);
      resolveDecision(w, coreProposalEventId(CoreProposalKind.nightRoute), 2);
      final settled = w.tick;
      w.era = Era.startup;
      w.tick = settled + coreProposalGap - 1;
      expect(coreProposalDue(w), isNull, reason: 'пауза после прошлого');
      w.tick = settled + coreProposalGap;
      expect(coreProposalDue(w), CoreProposalKind.promise);
      deliverCoreProposal(w, CoreProposalKind.promise);
      final e = card(w, coreProposalEventId(CoreProposalKind.promise));
      expect(e.text, contains('моё предложение отменили'));
      final why = coreProposalWhy(w, coreProposalOf(w, CoreProposalKind.promise)!);
      expect(why.text, contains('По твоему слову жители сами проверяют мой прогноз.'));
      resolveDecision(w, e.id, 0);

      // Кодекс: директива и её нарушение
      final d = codexOffers(w).first;
      expect(adoptDirective(w, d.id).ok, isTrue);
      final evt = ev(
        id: 'evt_break',
        title: 'Соблазн',
        text: '',
        choices: [
          Choice(label: 'Честно', effects: const {}, tags: const []),
          Choice(label: 'Против', effects: const {}, tags: [d.forbids.first]),
        ],
      );
      w.pending.add(PendingDecision(event: evt, minutesLeft: 60));
      violateCodex(w, evt, 1);
      w.tick += coreProposalGap + coreProposalMaxDelay;
      expect(coreProposalDue(w), CoreProposalKind.codex);
      deliverCoreProposal(w, CoreProposalKind.codex);
      final codexWhy = coreProposalWhy(w, coreProposalOf(w, CoreProposalKind.codex)!);
      expect(codexWhy.facts, hasLength(2));
      expect(codexWhy.text, contains(d.title));
      expect(card(w, coreProposalEventId(CoreProposalKind.codex)).text, contains('уже нарушали'));
      // больше трёх за партию не бывает
      resolveDecision(w, coreProposalEventId(CoreProposalKind.codex), 0);
      w.tick += 100;
      expect(w.proposals, hasLength(coreProposalMax));
      expect(coreProposalDue(w), isNull);
    });

    test('без кампании предложений нет', () {
      final w = campaignWorld(campaign: false);
      remember(w, MemoryKind.agent, 'факт', refs: ['route']);
      w.flags['campaign_night_route_solved'] = 0;
      w.tick += 20;
      expect(coreProposalDue(w), isNull);
    });

    test('рассказчик пишет текст, а варианты и последствия — свои', () {
      final w = foundWorld();
      propose(w, CoreProposalKind.nightRoute);
      resolveDecision(w, coreProposalEventId(CoreProposalKind.nightRoute), 0);
      w.era = Era.startup;
      w.tick += coreProposalGap + coreProposalMaxDelay;
      expect(coreProposalDue(w), CoreProposalKind.promise);
      final focus = coreProposalFocus(w, CoreProposalKind.promise);
      expect(focus['facts'], isNotEmpty);
      deliverCoreProposal(
        w,
        CoreProposalKind.promise,
        narrated: ev(
          id: 'srv',
          title: 'Ядро о слове',
          text: 'Ядро вспоминает день, когда дали слово.',
          speaker: 'Кто-то',
          choices: [Choice(label: 'чужой', effects: const {'money': 99})],
        ),
      );
      final e = card(w, coreProposalEventId(CoreProposalKind.promise));
      expect(e.title, 'Ядро о слове');
      expect(e.speaker, w.core.name);
      expect(e.choices, hasLength(3));
      expect(e.choices.first.label, 'Согласиться: показать отчёт');
    });

    test('спор о рейсе рассказчик не переписывает: довод цитирует договор', () {
      final w = foundWorld();
      for (var i = 0; i < 10 && coreProposalDue(w) == null; i++) {
        w.tick++;
      }
      deliverCoreProposal(
        w,
        CoreProposalKind.nightRoute,
        narrated: ev(
          id: 'srv',
          title: 'Чужой заголовок',
          text: 'Чужой текст.',
          choices: [Choice(label: 'чужой', effects: const {'money': 99})],
        ),
      );
      final e = card(w, coreDisputeEventId(CoreProposalKind.nightRoute));
      expect(e.title, 'Закрыть вечерний рейс?');
      expect(e.speaker, w.cast.guide.full.nom);
    });

    test('реплики ядра вспоминают итог предложения', () {
      final w = foundWorld();
      propose(w, CoreProposalKind.nightRoute);
      resolveDecision(w, coreProposalEventId(CoreProposalKind.nightRoute), 0);
      final lines = coreProposalLines(w);
      expect(lines, isNotEmpty);
      // хотя бы одна из сотни реплик по касанию — о предложении
      final rnd = [for (var i = 0; i < 200; i++) aiLine(w, _Seq(i))];
      expect(rnd.any(lines.contains), isTrue);
    });

    test('бот кампании получает и решает предложения ядра', () {
      var proposals = 0;
      var settled = 0;
      for (var seed = 1; seed <= 6; seed++) {
        final r = simulateRun(
          seed,
          runFactory(Difficulty.intern, withCampaign: true),
          skill: 1,
        );
        final w = r.world;
        expect(w.memories, isNotEmpty);
        expect(
          w.memories.length,
          lessThanOrEqualTo(coreMemoryLimit + coreMemoryPinnedLimit),
        );
        proposals += w.proposals.length;
        settled += w.proposals.where((p) => p.settled).length;
      }
      expect(proposals, greaterThan(0));
      expect(settled, greaterThan(0));
    });
  });

  group('спор о ночном рейсе', () {
    /// Карточка спора: решает игрок (рейс в споре ещё не закрыт).
    StoryEvent dispute(WorldState w) {
      for (var i = 0; i < 10 && coreProposalDue(w) == null; i++) {
        w.tick++;
      }
      deliverCoreProposal(w, CoreProposalKind.nightRoute);
      return card(w, coreDisputeEventId(CoreProposalKind.nightRoute));
    }

    const k = CoreProposalKind.nightRoute;

    test('первой решает игрок: героиня спрашивает, ядро пока молчит', () {
      final w = foundWorld();
      final e = dispute(w);
      expect(e.speaker, w.cast.guide.full.nom);
      expect(e.title, 'Закрыть вечерний рейс?');
      expect(campaignEventLabel(e), 'ВАШЕ РЕШЕНИЕ');
      expect(e.choices.map((c) => c.label),
          ['Закрыть вечерний рейс', 'Оставить вечерний рейс']);
      expect(defaultChoiceIndex(e), 0, reason: 'по таймауту совет закрывает');
      expect(w.pending.where((p) => p.event.id == coreProposalEventId(k)), isEmpty);
      expect(coreProposalOf(w, k)!.status, ProposalStatus.open);
    });

    test('игрок сам оставил рейс: ядро согласно, наутро — итог', () {
      final w = foundWorld();
      final care = w.habits[Habit.care]!;
      final e = dispute(w);
      resolveDecision(w, e.id, 1);
      final p = coreProposalOf(w, k)!;
      expect(p.status, ProposalStatus.accepted);
      expect(w.pending.where((x) => x.event.id == coreProposalEventId(k)), isEmpty,
          reason: 'возражать не с чем');
      expect(w.routes, hasLength(1));
      expect(w.habits[Habit.care]!, greaterThan(care));
      expect(w.memories.last.text, contains('по твоему решению'));
      expect(w.log.any((l) => l.text.contains('согласно с вашим решением')), isTrue);
      // в тот же день итога нет, наутро приносит агент
      deliverCoreResult(w);
      expect(w.pending.where((x) => x.event.id == coreResultEventId(k)), isEmpty);
      w.tick++;
      w.flags['core_nightRoute_right'] = 1;
      deliverCoreResult(w);
      final r = card(w, coreResultEventId(k));
      expect(r.speaker, 'Ника');
      expect(r.title, 'Последний рейс');
      expect(r.text, startsWith('Ника приносит отметки водителя'));
      expect(campaignEventLabel(r), 'ИТОГ РЕШЕНИЯ');
      // один раз
      resolveDecision(w, r.id, 0);
      w.tick += 5;
      deliverCoreResult(w);
      expect(w.pending.where((x) => x.event.id == coreResultEventId(k)), isEmpty);
    });

    test('игрок закрывает — ядро возражает сразу и ссылается на договор', () {
      for (final (verdict, quote) in [
        ('campaign_pilot_open', 'считаем тех, кого не видно в отчёте'),
        ('campaign_pilot_exclusive', 'прогноз для её района'),
        ('campaign_pilot_limited', 'тест на одном маршруте'),
      ]) {
        final w = foundWorld();
        w.flags
          ..remove('campaign_pilot_open')
          ..remove('campaign_pilot_exclusive')
          ..remove('campaign_pilot_limited')
          ..[verdict] = 0;
        final money = w.res.money;
        final e = dispute(w);
        resolveDecision(w, e.id, 0);
        expect(w.res.money, money, reason: 'пока спор не решён, денег нет');
        final o = card(w, coreProposalEventId(k));
        expect(o.text, startsWith('«Ты хочешь закрыть вечерний рейс. Я против»'));
        expect(o.text, contains(quote), reason: verdict);
        expect(o.text, contains(w.cast.guide.name.nom.substring(0, 3)));
        expect(w.log.any((l) => l.text.contains('возражает')), isTrue);
      }
    });

    test('настоять на закрытии: наутро агент приносит, к чему это привело', () {
      for (final right in [true, false]) {
        final w = foundWorld();
        resolveDecision(w, dispute(w).id, 0);
        w.flags['core_nightRoute_right'] = right ? 1 : 0;
        final money = w.res.money;
        resolveDecision(w, coreProposalEventId(k), 2);
        expect(w.res.money, greaterThan(money));
        expect(coreProposalOf(w, k)!.status, ProposalStatus.overruled);
        expect(w.routes, isEmpty);
        expect(w.log.any((l) => l.text.contains('настояли на закрытии')), isTrue);
        w.tick++;
        deliverCoreResult(w);
        final r = card(w, coreResultEventId(k));
        expect(r.title, 'Утро после закрытия');
        expect(r.speaker, 'Ника');
        if (right) {
          expect(r.text, contains('Автобус не пришёл'));
          expect(r.choices.first.label, 'Оплатить им такси на неделю');
        } else {
          expect(r.text, contains('Рейс закрыли по делу'));
        }
      }
    });

    test('решение по ведомости: итог уже в ней, отдельной карточки нет', () {
      final w = foundWorld();
      resolveDecision(w, dispute(w).id, 0);
      resolveDecision(w, coreProposalEventId(k), 1);
      final p = coreProposalOf(w, k)!..check = ProposalCheck.confirmed;
      w.tick = p.checkTick;
      deliverCoreCheck(w);
      resolveDecision(w, coreCheckEventId(k), 0);
      expect(p.status, ProposalStatus.accepted);
      w.tick += 3;
      deliverCoreResult(w);
      expect(w.pending.where((x) => x.event.id == coreResultEventId(k)), isEmpty);
    });

    test('без агентов итог приносит водитель рейса', () {
      final w = foundWorld();
      w.agents.clear();
      resolveDecision(w, dispute(w).id, 1);
      w.tick++;
      deliverCoreResult(w);
      final r = card(w, coreResultEventId(k));
      expect(r.speaker, campaignDriverName(w));
      expect(r.text, startsWith(campaignDriverName(w)));
    });

    test('ГСЧ мира не трогается, исход «прав ли» решается один раз', () {
      final w = foundWorld();
      final rng = w.rngState;
      resolveDecision(w, dispute(w).id, 0);
      resolveDecision(w, coreProposalEventId(k), 2);
      w.tick++;
      deliverCoreResult(w);
      expect(w.rngState, rng);
      final p = coreProposalOf(w, k)!;
      final first = coreWasRight(w, p);
      w.hallucination = 100 - w.hallucination;
      expect(coreWasRight(w, p), first);
      // переживает сохранение
      final again = WorldState.fromJson(
        jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>,
      );
      expect(coreWasRight(again, coreProposalOf(again, k)!), first);
    });
  });

  group('финал: чему ядро научилось', () {
    test('2–3 факта разных видов, ключевые вперёд, по дням', () {
      final w = foundWorld();
      propose(w, CoreProposalKind.nightRoute);
      resolveDecision(w, coreProposalEventId(CoreProposalKind.nightRoute), 2);
      remember(w, MemoryKind.decision, 'мелкое решение');
      final lessons = shapingMemories(w);
      expect(lessons, hasLength(3));
      expect(lessons.map((m) => m.kind).toSet(), hasLength(3));
      expect(lessons.map((m) => m.kind), contains(MemoryKind.proposal));
      expect(lessons.map((m) => m.text), isNot(contains('мелкое решение')));
      for (var i = 1; i < lessons.length; i++) {
        expect(lessons[i].tick, greaterThanOrEqualTo(lessons[i - 1].tick));
      }
      w.memories.clear();
      expect(shapingMemories(w), isEmpty);
    });
  });
}

/// Предсказуемый «случайный» источник для реплик ядра.
class _Seq implements Random {
  final int start;
  _Seq(this.start);
  @override
  int nextInt(int max) => start % max;
  @override
  double nextDouble() => 0;
  @override
  bool nextBool() => false;
}
