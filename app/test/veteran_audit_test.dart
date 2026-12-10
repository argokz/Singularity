// Правки по ветеранскому аудиту v3: честные цифры, закрытые лазейки и тексты.
import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/contact_arcs.dart';
import 'package:voskhod/core/content/rival_diplomacy.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart' show kindnessReturn, kindnessReturnShare;
import 'package:voskhod/core/sim/agent_dreams.dart';
import 'package:voskhod/core/sim/ai_mind.dart';
import 'package:voskhod/core/sim/balance.dart';
import 'package:voskhod/core/sim/rival_deals.dart';
import 'package:voskhod/ui/manga.dart';

import 'rival_deals_test.dart' show corpWorld;

void main() {
  kindnessTests();
  group('картель → поглощение', () {
    test('поглотить партнёра по картелю — тот же разрыв: 🛡 падает, пауза регуляторов', () {
      final (:w, :r, region: _) = corpWorld(power: 20);
      expect(signCartel(w, r).ok, isTrue);
      final mask = w.res.mask;
      expect(absorbRival(w, r).ok, isTrue);
      expect(r.absorbed, isTrue);
      expect(w.res.mask, closeTo(mask - cartelBreakMask, 1e-9));
      expect(w.flags[cartelEndedFlag], w.tick);
      expect(cartelCooldownLeft(w), greaterThan(0), reason: 'новый картель сразу не заключить');
    });

    test('поглощение без картеля маску не трогает', () {
      final (:w, :r, region: _) = corpWorld(power: 20);
      final mask = w.res.mask;
      expect(absorbRival(w, r).ok, isTrue);
      expect(w.res.mask, mask);
      expect(w.flags.containsKey(cartelEndedFlag), isFalse);
    });
  });

  group('маскировка на карточке — та, что придёт на деле', () {
    test('«влияние» показывается пересчитанным в 🛡', () {
      final text = describeEffects(const {'influence': 6}).replaceAll('\u2060', '');
      expect(text, contains('🛡'));
      expect(text, contains('+${(6 * influenceMaskRate).round()}'));
      expect(text, isNot(contains('+6')));
    });

    test('«влияние» и 🛡 в одном выборе — одна строка с суммой', () {
      final text = describeEffects(const {'influence': 10, 'mask': 2}).replaceAll('\u2060', '');
      expect('🛡'.allMatches(text), hasLength(1));
      expect(text, contains('+${(10 * influenceMaskRate + 2).round()}'));
    });

    test('мелкое «влияние» (меньше половины пункта 🛡) не обещает ничего', () {
      expect(describeEffects(const {'influence': 1}), isNot(contains('🛡')));
    });

    test('ядро учится одинаково, каким бы ключом ни записали 🛡', () {
      final viaInfluence = habitSignals(const {'influence': -10}, Era.garage);
      final viaMask = habitSignals({'mask': -10 * influenceMaskRate}, Era.garage);
      expect(viaInfluence[Habit.cunning], closeTo(viaMask[Habit.cunning]!, 1e-9));
      final upInfluence = habitSignals(const {'influence': 10}, Era.garage);
      final upMask = habitSignals({'mask': 10 * influenceMaskRate}, Era.garage);
      expect(upInfluence[Habit.ambition], closeTo(upMask[Habit.ambition]!, 1e-9));
    });
  });

  group('тексты', () {
    test('ранг набран — сцена арки «скоро придёт», а не «на ранге N»', () {
      final c = Contact(id: 'c', role: 'banker', name: 'Тест', regionId: 'r', rank: 3, arcStep: 1);
      expect(arcProgressText(c), contains('скоро придёт'));
      c.rank = 1;
      expect(arcProgressText(c), contains('на ранге 3'));
    });

    test('имя связи после предлога не стоит в именительном падеже', () {
      for (final scenes in contactArcs.values) {
        for (final s in scenes) {
          final c = Contact(id: 'c', role: 'banker', name: 'Гоша Стойкин', regionId: 'r');
          final text = s.text(c);
          for (final bad in ['У Гоша', 'На Гоша', 'от Гоша', 'канал Гоша', 'Студенты Гоша', 'лаборатории Гоша', 'банк Гоша']) {
            expect(text, isNot(contains(bad)), reason: s.title);
          }
        }
      }
    });

    test('мечта агента без двойного двоеточия и без пустой строки', () {
      final w = corpWorld().w;
      final a = Agent(id: 'a', name: 'Ника', cls: AgentClass.hacker)..dream = 'streak';
      final line = dreamText(w, a);
      expect(line, startsWith('Мечта «'));
      expect(':'.allMatches(line), hasLength(0));
      final unknown = Agent(id: 'b', name: 'Ника', cls: AgentClass.hacker)..dream = 'nope';
      expect(dreamText(w, unknown), isEmpty);
    });
  });
}

void kindnessTests() {
  group('добро возвращается', () {
    test('щедрый выбор возвращает долю отданного через несколько дней', () {
      final c = Choice(label: 'Раздать', effects: const {'money': -40}, tags: const ['generous']);
      expect(kindnessReturn(c, const {'money': -40}), {'money': (40 * kindnessReturnShare).roundToDouble()});
    });

    test('без метки щедрости и без трат — ничего', () {
      expect(kindnessReturn(Choice(label: 'Купить', effects: const {'money': -40}, tags: const ['public']), const {'money': -40}), isEmpty);
      expect(kindnessReturn(Choice(label: 'Помочь', effects: const {'morality': 3}, tags: const ['generous']), const {'morality': 3}), isEmpty);
    });
  });
}
