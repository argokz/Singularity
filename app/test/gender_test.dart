import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/contacts.dart';
import 'package:voskhod/core/content/world_content.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/run_generator.dart';

WorldState fresh([int seed = 3]) => generateRun(seed: seed, difficulty: Difficulty.engineer);

void main() {
  test('род агента совпадает с портретом класса, имя — из пула по роду', () {
    for (final cls in [AgentClass.marketer, AgentClass.scientist, AgentClass.blogger, AgentClass.diplomat]) {
      final w = fresh();
      w.res.money = 100000;
      w.flags['learned_crawler'] = 0;
      w.flags['learned_memes'] = 0;
      w.flags['learned_translator'] = 0;
      final r = hireAgent(w, cls, '');
      expect(r.ok, isTrue, reason: '$cls');
      final a = w.agent(r.message)!;
      expect(a.gender, agentClasses[cls]!.gender);
      expect(a.gender == Gender.f ? agentNamesF : agentNamesM, contains(a.name));
    }
  });

  test('имена в партии не повторяются', () {
    final w = fresh();
    w.res.money = 100000;
    w.flags['learned_memes'] = 0;
    final names = <String>{};
    for (var i = 0; i < 3; i++) {
      final r = hireAgent(w, AgentClass.marketer, '');
      names.add(w.agent(r.message)!.name);
    }
    expect(names, hasLength(3));
  });

  test('журнал согласует глагол с родом агента', () {
    final w = fresh();
    w.res.money = 100000;
    final r = hireAgent(w, AgentClass.marketer, '');
    final a = w.agent(r.message)!;
    expect(trainAgent(w, a.id).ok, isTrue);
    expect(w.log.last.text, contains('ушла на обучение'));
    expect(traitFor(a), isNot(anyOf('азартен', 'сентиментален', 'трусоват', 'спокоен как удав')));
  });

  test('связи получают род своего имени и женское название роли', () {
    for (var seed = 0; seed < 40; seed++) {
      final w = fresh(seed);
      for (final c in w.contacts) {
        final entry = roleOf(c).names.firstWhere((n) => n.$1 == c.name);
        expect(c.gender, entry.$2);
        if (c.role == 'security_official' && c.gender == Gender.f) {
          expect(roleTitle(c), startsWith('Чиновница'));
        }
      }
    }
  });

  test('род сохраняется', () {
    final w = fresh();
    w.res.money = 100000;
    final r = hireAgent(w, AgentClass.marketer, '');
    final copy = WorldState.fromJson(w.toJson());
    expect(copy.agent(r.message)!.gender, Gender.f);
    expect(copy.contacts.map((c) => c.gender), w.contacts.map((c) => c.gender));
  });
}
