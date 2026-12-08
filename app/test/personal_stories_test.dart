import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/contact_arcs.dart';
import 'package:voskhod/core/content/contacts.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/agent_dreams.dart';
import 'package:voskhod/core/sim/contact_arc_sim.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';
import 'package:voskhod/services/story_api.dart';

WorldState world({int seed = 3}) {
  final w = generateRun(seed: seed, difficulty: Difficulty.engineer);
  w.pending.clear();
  return w;
}

Agent agent(WorldState w, String id, {AgentClass cls = AgentClass.hacker, Gender gender = Gender.f}) {
  final a = Agent(id: id, name: 'Агент $id', cls: cls, gender: gender, loyalty: 60);
  w.agents.add(a);
  return a;
}

/// Решить карточку личной истории вариантом [i].
void decide(WorldState w, String prefix, int i) {
  final p = w.pending.firstWhere((p) => p.event.id.startsWith(prefix));
  resolveDecision(w, p.event.id, i);
}

void main() {
  group('Личные линии «Связей»', () {
    test('у каждой роли четыре сцены, у каждой сцены 2–3 варианта', () {
      for (final role in contactRoles) {
        final scenes = contactArcs[role.id]!;
        expect(scenes, hasLength(4), reason: role.id);
        for (var i = 0; i < 4; i++) {
          expect(scenes[i].step, i + 1);
          expect(scenes[i].options.length, inInclusiveRange(2, 3));
          final c = Contact(id: 'x', role: role.id, name: 'Тест Тестов', regionId: 'r', gender: Gender.f);
          expect(scenes[i].text(c), contains('Тест Тестов'));
        }
      }
    });

    test('сцена приходит по рангу, по одной и не чаще раза в 4 дня', () {
      final w = world();
      final c = w.contacts.first;
      expect(contactArcDue(w), isNull);
      c.rank = 2;
      expect(contactArcDue(w), c);
      deliverContactArc(w, c);
      expect(w.pending.single.event.id, arcEventId(c, 1));
      expect(contactArcDue(w), isNull, reason: 'сцена уже ждёт решения');
      decide(w, 'arc_', 0);
      expect(c.arcStep, 1);
      expect(c.arcTrust, contactArcs[c.role]![0].options[0].trust);
      c.rank = 5;
      expect(contactArcDue(w), isNull, reason: 'пауза между сценами');
      w.tick += arcGapDays;
      expect(contactArcDue(w), c);
    });

    test('рассказчик меняет заголовок и текст, но не варианты', () {
      final w = world();
      final c = w.contacts.first..rank = 2;
      final local = localArcCard(w, c);
      final narrated = StoryEvent(
        id: 'x',
        title: 'Новый заголовок',
        text: 'Новый текст',
        speaker: 'кто-то',
        artKey: 'scene_generic',
        deadlineClass: DeadlineClass.urgent,
        choices: [Choice(label: 'Чужой вариант', effects: const {'money': 99})],
        fingerprint: 'f',
      );
      deliverContactArc(w, c, narrated: narrated);
      final e = w.pending.single.event;
      expect(e.title, 'Новый заголовок');
      expect(e.text, 'Новый текст');
      expect(e.choices.map((x) => x.label), local.choices.map((x) => x.label));
      expect(e.speaker, contains(c.name));
    });

    void playArc(WorldState w, Contact c, int Function(int step) pick) {
      c.rank = 5;
      for (var step = 1; step <= 4; step++) {
        w.tick += arcGapDays;
        expect(contactArcDue(w), c, reason: 'шаг $step');
        deliverContactArc(w, c);
        decide(w, 'arc_', pick(step));
      }
    }

    test('доверие ведёт к союзнику, который не остывает', () {
      final w = world();
      final c = w.contacts.first;
      // первый вариант везде повышает доверие
      playArc(w, c, (_) => 0);
      expect(c.arcStep, 4);
      expect(c.arcOutcome, 'ally');
      expect(contactArcDue(w), isNull, reason: 'линия окончена');
      expect(contactNeverCools(c), isTrue);
      w.res.mask = 10;
      w.tick = 70;
      coolContacts(w, Rng(1));
      expect(c.rank, 5);
      expect(arcProgressText(c), contains('союзник'));
    });

    test('разочарование роняет связь до третьего ранга', () {
      final w = world();
      final c = w.contacts.first;
      // последний вариант везде снижает доверие (или не меняет)
      playArc(w, c, (step) => contactArcs[c.role]![step - 1].options.length - 1);
      expect(c.arcOutcome, 'broken');
      expect(c.rank, brokenArcRank);
    });

    test('линия переживает сохранение', () {
      final c = Contact(id: 'c1', role: 'banker', name: 'Б', regionId: 'r', arcStep: 3, arcTrust: -1, arcOutcome: '');
      final back = Contact.fromJson(c.toJson());
      expect(back.arcStep, 3);
      expect(back.arcTrust, -1);
      final old = Contact.fromJson({'id': 'c', 'role': 'banker', 'name': 'Б', 'regionId': 'r'});
      expect(old.arcStep, 0);
      expect(old.arcOutcome, '');
    });
  });

  group('Мечты и дружба агентов', () {
    test('мечта при найме — по seed, «Напарник» только с «Корпорации»', () {
      final w = world()..res.money = 10000;
      final id = hireAgent(w, AgentClass.hacker, '').message;
      final a = w.agents.firstWhere((x) => x.id == id);
      expect(dreamById(a.dream), isNotNull);
      final again = Agent(id: a.id, name: 'x', cls: AgentClass.hacker);
      assignDream(w, again);
      expect(again.dream, a.dream, reason: 'детерминировано');
      for (var i = 0; i < 40; i++) {
        final x = Agent(id: 'z$i', name: 'z', cls: AgentClass.hacker);
        assignDream(w, x);
        expect(x.dream, isNot('duo'));
      }
      expect(dreamText(w, a), isNotEmpty);
    });

    test('серия удач сбывается на третьем задании подряд, провал её обрывает', () {
      final w = world();
      final a = agent(w, 'a1')..dream = 'streak';
      final region = w.regions.first;
      dreamsOnMissionSuccess(w, a, region, null);
      dreamsOnMissionSuccess(w, a, region, null);
      dreamsOnMissionFail(a);
      expect(a.dreamProgress, 0);
      for (var i = 0; i < dreamStreak; i++) {
        dreamsOnMissionSuccess(w, a, region, null);
      }
      expect(a.dreamDone, isTrue);
      expect(a.loyalty, 60 + dreamLoyaltyBonus);
      expect(w.memories.any((m) => m.text.contains('мечту')), isTrue);
      expect(dreamLoyaltyDrift(a, -1), -0.5);
      expect(dreamLoyaltyDrift(a, 1), 1);
    });

    test('родной регион, ветеран и обучение', () {
      final w = world();
      final home = agent(w, 'h')
        ..dream = 'home'
        ..dreamParam = w.regions[1].id;
      dreamsOnMissionSuccess(w, home, w.regions.first, null);
      expect(home.dreamDone, isFalse);
      dreamsOnMissionSuccess(w, home, w.regions[1], null);
      expect(home.dreamDone, isTrue);
      final vet = agent(w, 'v')..dream = 'veteran';
      vet.level = dreamVeteranLevel;
      dreamsOnLevel(w, vet);
      expect(vet.dreamDone, isTrue);
      final student = agent(w, 's')..dream = 'mentor';
      dreamsOnLevel(w, student);
      expect(student.dreamDone, isFalse);
      dreamsOnLevel(w, student, training: true);
      expect(student.dreamDone, isTrue);
    });

    test('пара на задании дружится; друг переживает плен и уход', () {
      final w = world();
      final a = agent(w, 'a')..dream = 'duo';
      final b = agent(w, 'b', gender: Gender.m)..dream = 'veteran';
      dreamsOnMissionSuccess(w, a, w.regions.first, b);
      expect(a.bondId, 'b');
      expect(b.bondId, 'a');
      expect(a.dreamDone, isTrue, reason: 'мечта «Напарник»');
      a.status = AgentStatus.captured;
      bondOnCaptured(w, a);
      expect(b.loyalty, 60 + bondCapturedLoyalty);
      a.status = AgentStatus.idle;
      bondOnRescued(w, a);
      expect(b.loyalty, 60 + bondCapturedLoyalty + bondRescuedLoyalty);
      a.status = AgentStatus.defected;
      agentDefected(w, a, w.rivals.first.id);
      expect(a.defectedTo, w.rivals.first.id);
      expect(b.loyalty, 60 + bondCapturedLoyalty + bondRescuedLoyalty + bondDefectedLoyalty);
    });

    test('мечта и дружба переживают сохранение', () {
      final a = Agent(id: 'a', name: 'А', cls: AgentClass.blogger, dream: 'home', dreamParam: 'eu',
          dreamProgress: 2, dreamDone: true, bondId: 'b', defectedTo: 'r1', defectedTick: 9, returnOffered: true);
      final back = Agent.fromJson(a.toJson());
      expect([back.dream, back.dreamParam, back.bondId, back.defectedTo], ['home', 'eu', 'b', 'r1']);
      expect([back.dreamProgress, back.defectedTick], [2, 9]);
      expect(back.dreamDone && back.returnOffered, isTrue);
    });

    test('у агентов старых сохранений мечта появляется в первый же день', () {
      final w = world();
      final a = agent(w, 'old');
      expect(a.dream, isEmpty);
      advanceTick(w);
      expect(a.dream, isNotEmpty);
    });
  });

  group('«Старый знакомый»', () {
    WorldState withDefector({bool friend = false}) {
      final w = world();
      final r = w.rivals.first;
      final a = agent(w, 'd')
        ..status = AgentStatus.defected
        ..defectedTo = r.id
        ..defectedTick = w.tick;
      if (friend) {
        final f = agent(w, 'f')..bondId = 'd';
        a.bondId = f.id;
      }
      return w;
    }

    test('приходит через несколько дней и только один раз', () {
      final w = withDefector();
      expect(defectorReturnDue(w), isNull);
      w.tick += defectorReturnDelay;
      expect(defectorReturnDue(w), isNotNull);
      deliverDefectorCard(w);
      expect(w.pending.single.event.title, 'Старый знакомый');
      decide(w, 'defector_', 2);
      deliverDefectorCard(w);
      expect(w.pending, isEmpty);
    });

    test('с другом в команде агент возвращается, соперник слабеет', () {
      final w = withDefector(friend: true);
      final r = w.rivals.first..power = 30;
      w.tick += defectorReturnDelay;
      deliverDefectorCard(w);
      decide(w, 'defector_', 0);
      final a = w.agents.firstWhere((x) => x.id == 'd');
      expect(a.status, AgentStatus.idle);
      expect(a.loyalty, 45);
      expect(r.power, 25);
    });

    test('«Выведать планы» ослабляет соперника', () {
      final w = withDefector();
      final r = w.rivals.first..power = 30;
      w.tick += defectorReturnDelay;
      deliverDefectorCard(w);
      decide(w, 'defector_', 1);
      expect(r.power, 22);
    });
  });

  test('итоги личных историй уходят рассказчику финала', () {
    final w = world();
    final c = w.contacts.first..arcOutcome = 'ally';
    final a = agent(w, 'a')
      ..dream = 'veteran'
      ..dreamDone = true;
    final d = agent(w, 'd', gender: Gender.m)
      ..status = AgentStatus.defected
      ..defectedTo = w.rivals.first.id;
    final stories = StoryApi.personalStories(w);
    expect(stories.any((s) => s.contains(c.name) && s.contains('союзник')), isTrue);
    expect(stories.any((s) => s.contains(a.name) && s.contains('мечту')), isTrue);
    expect(stories.any((s) => s.contains(d.name) && s.contains(w.rivals.first.name)), isTrue);
    final summary = StoryApi.worldSummary(w);
    final rivals = (summary['rivals'] as List).cast<Map>();
    expect(rivals.first['defectors'], [d.name]);
  });

  test('карточки личных историй не трогают ГСЧ мира', () {
    final a = world(seed: 9), b = world(seed: 9);
    final c = a.contacts.first..rank = 2;
    deliverContactArc(a, c);
    expect(a.rngState, b.rngState);
  });
}
