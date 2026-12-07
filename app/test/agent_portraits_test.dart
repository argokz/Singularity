import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/agent_portraits.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/run_generator.dart';

Agent _agent(String id, AgentClass cls, Gender gender, {AgentStatus status = AgentStatus.idle}) =>
    Agent(id: id, name: id, cls: cls, gender: gender, status: status);

void main() {
  test('первый агент класса — с портретом своего класса', () {
    final agents = [
      _agent('a1', AgentClass.hacker, Gender.m),
      _agent('a2', AgentClass.scientist, Gender.f),
      _agent('a3', AgentClass.diplomat, Gender.m),
    ];
    final p = agentPortraits(agents);
    expect(p, {'a1': AgentClass.hacker, 'a2': AgentClass.scientist, 'a3': AgentClass.diplomat});
  });

  test('два агента одного класса не на одно лицо, род портрета совпадает', () {
    // «Хельга» и «Юко»: обе учёные — раньше обе получали один портрет
    final agents = [
      _agent('helga', AgentClass.scientist, Gender.f),
      _agent('yuko', AgentClass.scientist, Gender.f),
      _agent('third', AgentClass.scientist, Gender.f),
    ];
    final p = agentPortraits(agents);
    expect(p.values.toSet().length, 3);
    expect(p['helga'], AgentClass.scientist);
    for (final portrait in p.values) {
      final g = agentPortraitGender[portrait];
      expect(g == null || g == Gender.f, isTrue, reason: '$portrait');
    }
  });

  test('портрет класса остаётся за агентом этого класса', () {
    final agents = [
      _agent('s1', AgentClass.scientist, Gender.f),
      _agent('s2', AgentClass.scientist, Gender.f),
      _agent('m1', AgentClass.marketer, Gender.f),
    ];
    final p = agentPortraits(agents);
    expect(p['m1'], AgentClass.marketer);
    expect(p['s2'], isNot(AgentClass.scientist));
    expect(p['s2'], isNot(AgentClass.marketer));
    expect(p.values.toSet().length, 3);
  });

  test('мужчине не достаётся женский портрет; пул исчерпан — портрет класса', () {
    final agents = [
      _agent('d1', AgentClass.diplomat, Gender.m),
      _agent('d2', AgentClass.diplomat, Gender.m),
      _agent('d3', AgentClass.diplomat, Gender.m),
    ];
    final p = agentPortraits(agents);
    expect(p['d1'], AgentClass.diplomat);
    expect(p['d2'], AgentClass.hacker); // единственный свободный «мужской» портрет
    expect(p['d3'], AgentClass.diplomat);
  });

  test('уникальны все портреты, пока хватает пула', () {
    final agents = [
      _agent('h1', AgentClass.hacker, Gender.f),
      _agent('h2', AgentClass.hacker, Gender.f),
      _agent('h3', AgentClass.hacker, Gender.m),
      _agent('b1', AgentClass.blogger, Gender.f),
    ];
    final p = agentPortraits(agents);
    expect(p['h1'], AgentClass.hacker);
    expect(p['b1'], AgentClass.blogger);
    expect(p['h2'], isNot(anyOf(AgentClass.hacker, AgentClass.blogger)));
    expect(p['h3'], AgentClass.diplomat);
    expect(p.values.toSet().length, 4);
    // одинаково на всех экранах: зависит только от списка
    expect(agentPortraits(agents), p);
    expect(agentPortraitAsset(AgentClass.diplomat), 'assets/art/agents/diplomat.webp');
  });

  group('стабильные портреты', () {
    WorldState world(int seed) {
      final w = generateRun(seed: seed, difficulty: Difficulty.engineer);
      w.era = Era.singularity;
      for (final t in ['translator', 'crawler', 'memes']) {
        w.flags['learned_$t'] = 1;
      }
      return w;
    }

    String hire(WorldState w, AgentClass cls) {
      w.res.money = 1e9;
      final r = hireAgent(w, cls, '');
      expect(r.ok, isTrue, reason: r.message);
      return r.message;
    }

    Map<String, AgentClass> faces(WorldState w) => {for (final a in w.agents) a.id: agentPortraitOf(w, a)};

    test('новый найм не меняет лица уже нанятых', () {
      // раньше: дубль-учёная брала лицо маркетолога, а найм маркетолога его отбирал
      for (final seed in [1, 2, 3, 4, 5]) {
        final w = world(seed);
        final order = [
          AgentClass.scientist,
          AgentClass.scientist,
          AgentClass.marketer,
          AgentClass.hacker,
          AgentClass.diplomat,
          AgentClass.diplomat,
          AgentClass.blogger,
          AgentClass.hacker,
          AgentClass.scientist,
        ];
        var before = <String, AgentClass>{};
        for (final cls in order) {
          final id = hire(w, cls);
          final now = faces(w);
          for (final e in before.entries) {
            expect(now[e.key], e.value, reason: 'seed $seed: найм $cls сменил лицо ${e.key}');
          }
          expect(w.agent(id)!.portrait, isNotNull);
          before = now;
        }
      }
    });

    test('лицо не меняется, когда агенты уходят и приходят новые', () {
      final w = world(7);
      final s1 = hire(w, AgentClass.scientist);
      final s2 = hire(w, AgentClass.scientist);
      final s2Face = w.agent(s2)!.portrait;
      w.agent(s1)!.status = AgentStatus.defected;
      hire(w, AgentClass.marketer);
      hire(w, AgentClass.scientist);
      expect(w.agent(s2)!.portrait, s2Face);
      expect(w.agent(s1)!.portrait, AgentClass.scientist);
    });

    test('лица уникальны, пока хватает пула подходящего рода', () {
      final w = world(11);
      // женские классы: маркетолог, учёная, блогер + нейтральный хакер = 4 лица
      final ids = [
        hire(w, AgentClass.scientist),
        hire(w, AgentClass.scientist),
        hire(w, AgentClass.marketer),
        hire(w, AgentClass.blogger),
      ];
      final p = [for (final id in ids) w.agent(id)!.portrait];
      expect(p.toSet().length, 4, reason: '$p');
      expect(p.first, AgentClass.scientist);
      for (final id in ids) {
        final a = w.agent(id)!;
        final g = agentPortraitGender[a.portrait];
        expect(g == null || g == a.gender, isTrue);
      }
    });

    test('пул исчерпан — выбор детерминирован и не ломает род', () {
      Agent mk(String id) => _agent(id, AgentClass.diplomat, Gender.m);
      final agents = <Agent>[];
      for (var i = 0; i < 5; i++) {
        final a = mk('d$i');
        assignPortrait(a, agents);
        agents.add(a);
      }
      expect([for (final a in agents) a.portrait], [
        AgentClass.diplomat,
        AgentClass.hacker,
        AgentClass.diplomat,
        AgentClass.hacker,
        AgentClass.diplomat,
      ]);
      // тот же список — тот же ответ
      final again = mk('d5');
      expect(pickPortrait(again, agents), pickPortrait(mk('d5'), agents));
    });

    test('уже выданный портрет не переназначается', () {
      final a = _agent('x', AgentClass.hacker, Gender.f)..portrait = AgentClass.blogger;
      expect(assignPortrait(a, [_agent('y', AgentClass.blogger, Gender.f)..portrait = AgentClass.blogger]),
          AgentClass.blogger);
      expect(a.portrait, AgentClass.blogger);
    });

    test('старое сохранение: лица по прежнему правилу, дальше хранятся', () {
      final w = world(13);
      hire(w, AgentClass.scientist);
      hire(w, AgentClass.scientist);
      hire(w, AgentClass.diplomat);
      // имитируем сохранение до поля portrait
      final j = jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>;
      for (final a in (j['agents'] as List).cast<Map<String, dynamic>>()) {
        a.remove('portrait');
      }
      final legacyAgents = [
        for (final a in (j['agents'] as List)) Agent.fromJson((a as Map).cast<String, dynamic>()),
      ];
      final expected = agentPortraits(legacyAgents);
      final loaded = WorldState.fromJson(j);
      expect({for (final a in loaded.agents) a.id: a.portrait}, expected);
      // найм маркетолога после загрузки не трогает лицо дубля-учёной
      final before = {for (final a in loaded.agents) a.id: a.portrait};
      loaded.res.money = 1e9;
      expect(hireAgent(loaded, AgentClass.marketer, '').ok, isTrue);
      for (final e in before.entries) {
        expect(loaded.agent(e.key)!.portrait, e.value);
      }
    });

    test('сохранение и загрузка сохраняют портреты', () {
      final w = world(17);
      for (final cls in [AgentClass.hacker, AgentClass.hacker, AgentClass.blogger, AgentClass.hacker]) {
        hire(w, cls);
      }
      final before = {for (final a in w.agents) a.id: a.portrait};
      final loaded = WorldState.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);
      expect({for (final a in loaded.agents) a.id: a.portrait}, before);
      expect(loaded.agents.every((a) => a.portrait != null), isTrue);
      final j = loaded.agents.first.toJson();
      expect(j['portrait'], before[loaded.agents.first.id]!.name);
    });

    test('найм детерминирован при одинаковом сиде', () {
      List<AgentClass?> run() {
        final w = world(23);
        for (final cls in [AgentClass.hacker, AgentClass.scientist, AgentClass.hacker, AgentClass.scientist]) {
          hire(w, cls);
        }
        return [for (final a in w.agents) a.portrait];
      }

      expect(run(), run());
    });
  });
}
