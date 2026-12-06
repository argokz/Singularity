import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/balance.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';
import 'package:voskhod/game/impact.dart';
import 'package:voskhod/services/game_audio.dart';
import 'package:voskhod/ui/manga.dart';
import 'package:voskhod/ui/manga_impact.dart';

StoryEvent _event({bool twist = false}) => StoryEvent(
  id: 'evt-twist',
  title: 'Не тот курьер',
  text: 'Курьер оказался соседским котом в кепке.',
  speaker: 'Курьер',
  artKey: 'scene_city_night',
  deadlineClass: DeadlineClass.normal,
  fingerprint: 'кот-курьер',
  twist: twist,
  choices: [
    Choice(label: 'Расписаться', effects: {'data': 2}),
    Choice(label: 'Позвать хозяйку', effects: {'money': 1}),
  ],
);

void main() {
  group('когда бить: чистые условия', () {
    test('Рубильник — только при пересечении 80% снизу вверх', () {
      expect(crossedRubilnik(79, 80), isTrue);
      expect(crossedRubilnik(60, 95), isTrue);
      expect(crossedRubilnik(80, 85), isFalse, reason: 'уже был выше');
      expect(crossedRubilnik(85, 70), isFalse);
      expect(crossedRubilnik(10, 79.9), isFalse);
    });

    test('зачистка узнаётся по записи журнала', () {
      expect(isPurgeLog(LogEntry(3, 'ЗАЧИСТКА в регионе «Азия»: серверы изъяты', LogKind.bad)), isTrue);
      expect(isPurgeLog(LogEntry(3, 'ЗАЧИСТКА в регионе «Азия»', LogKind.info)), isFalse);
      expect(isPurgeLog(LogEntry(3, 'Зачистка в регионе связи смягчена', LogKind.bad)), isFalse);
    });

    test('зачистка важнее Рубильника, без повода — ничего', () {
      final purge = LogEntry(1, 'ЗАЧИСТКА в регионе «Европа»: серверы изъяты', LogKind.bad);
      expect(
        impactFor(rubilnikBefore: 70, rubilnikAfter: 90, freshLog: [purge]),
        ImpactKind.purge,
      );
      expect(
        impactFor(rubilnikBefore: 70, rubilnikAfter: 90, freshLog: const []),
        ImpactKind.rubilnik,
      );
      expect(impactFor(rubilnikBefore: 70, rubilnikAfter: 75, freshLog: const []), isNull);
    });

    test('поворот рассказчика — удар «ВЖУХ!»; у каждого удара своё слово', () {
      expect(impactForEvent(_event(twist: true)), ImpactKind.twist);
      expect(impactForEvent(_event()), isNull);
      expect(impactWord(ImpactKind.twist), 'ВЖУХ!');
      expect(impactWord(ImpactKind.purge), 'ТРЕСК!');
      expect(impactWord(ImpactKind.rubilnik), 'СТОП!');
    });

    test('вибрация удара — только с настройкой, на экране, не в вебе', () {
      bool allowed({bool haptics = true, bool foreground = true, bool web = false}) =>
          impactHapticsAllowed(
            haptics: haptics,
            playback: true,
            foreground: foreground,
            disposed: false,
            web: web,
          );
      expect(allowed(), isTrue);
      expect(allowed(haptics: false), isFalse);
      expect(allowed(foreground: false), isFalse);
      expect(allowed(web: true), isFalse);
    });
  });

  group('поворот в событии', () {
    test('twist переживает JSON, старое событие без поля — без поворота', () {
      final back = StoryEvent.fromJson(_event(twist: true).toJson());
      expect(back.twist, isTrue);
      final old = _event().toJson()..remove('twist');
      expect(StoryEvent.fromJson(old).twist, isFalse);
      expect(_event().toJson().containsKey('twist'), isFalse);
    });

    test('перевод в игровые единицы сохраняет поворот', () {
      expect(eventToGameUnits(_event(twist: true), Era.garage).twist, isTrue);
    });
  });

  group('ImpactWatch', () {
    test('загрузка мира не бьёт; Рубильник за 80% — бьёт один раз', () {
      final w = generateRun(seed: 7, difficulty: Difficulty.intern);
      w.rubilnik = 85;
      final watch = ImpactWatch();
      expect(watch.update(w), isNull, reason: 'мир только загружен');
      expect(watch.update(w), isNull);
      w.rubilnik = 70;
      expect(watch.update(w), isNull);
      w.rubilnik = 81;
      expect(watch.update(w), ImpactKind.rubilnik);
      w.rubilnik = 90;
      expect(watch.update(w), isNull);
    });

    test('зачистка в тике мира даёт удар «ТРЕСК!»', () {
      final w = generateRun(seed: 9, difficulty: Difficulty.intern);
      w.pending.clear();
      final watch = ImpactWatch()..update(w);
      w.regions.first.trace = 100;
      advanceTick(w);
      expect(w.log.any(isPurgeLog), isTrue);
      expect(watch.update(w), ImpactKind.purge);
      expect(watch.update(w), isNull, reason: 'старая запись не бьёт второй раз');
    });

    test('новый мир не наследует старых ударов', () {
      final a = generateRun(seed: 1, difficulty: Difficulty.intern);
      final b = generateRun(seed: 2, difficulty: Difficulty.intern)..rubilnik = 95;
      b.addLog('ЗАЧИСТКА в регионе «Тест»: серверы изъяты', LogKind.bad);
      final watch = ImpactWatch()..update(a);
      expect(watch.update(b), isNull);
    });
  });

  group('кадр удара', () {
    Widget host(MangaImpact? impact, {bool reduced = false}) => MaterialApp(
      home: Scaffold(
        body: MangaImpactFrame(
          impact: impact,
          reduced: reduced,
          child: const SizedBox.expand(child: Text('КАДР')),
        ),
      ),
    );

    Offset shift(WidgetTester t) => t.getTopLeft(find.text('КАДР'));

    testWidgets('новый удар: кадр трясётся 180 мс и мелькает надпись', (t) async {
      await t.pumpWidget(host(null));
      final rest = shift(t);
      await t.pumpWidget(host(const MangaImpact(ImpactKind.purge, 1)));
      await t.pump(const Duration(milliseconds: 30));
      expect(find.text('ТРЕСК!'), findsOneWidget);
      expect(shift(t), isNot(rest), reason: 'кадр дрожит');
      await t.pump(const Duration(milliseconds: 200));
      expect(shift(t), rest, reason: 'встряска короткая');
      await t.pumpAndSettle();
      expect(find.text('ТРЕСК!'), findsNothing);
      // то же значение — повтора нет; новый номер — новый удар
      await t.pumpWidget(host(const MangaImpact(ImpactKind.purge, 1)));
      await t.pump(const Duration(milliseconds: 30));
      expect(find.text('ТРЕСК!'), findsNothing);
      await t.pumpWidget(host(const MangaImpact(ImpactKind.purge, 2)));
      await t.pump(const Duration(milliseconds: 30));
      expect(find.text('ТРЕСК!'), findsOneWidget);
      await t.pumpAndSettle();
    });

    testWidgets('удар поверх незаконченного: вторая надпись не пропадает', (t) async {
      await t.pumpWidget(host(null));
      await t.pumpWidget(host(const MangaImpact(ImpactKind.rubilnik, 1)));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('СТОП!'), findsOneWidget);
      await t.pumpWidget(host(const MangaImpact(ImpactKind.purge, 2)));
      await t.pump(const Duration(milliseconds: 30));
      expect(find.text('СТОП!'), findsNothing);
      expect(find.text('ТРЕСК!'), findsOneWidget,
          reason: 'прерванный первый удар не гасит второй');
      await t.pumpAndSettle();
      expect(find.text('ТРЕСК!'), findsNothing);
    });

    testWidgets('лёгкий режим: без встряски, неподвижная плашка', (t) async {
      await t.pumpWidget(host(null, reduced: true));
      final rest = shift(t);
      await t.pumpWidget(host(const MangaImpact(ImpactKind.rubilnik, 1), reduced: true));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 30));
        expect(shift(t), rest);
      }
      expect(find.widgetWithText(Tag, 'СТОП!'), findsOneWidget);
      await t.pumpAndSettle();
      expect(find.text('СТОП!'), findsNothing);
    });

    test('встряска затухает к концу', () {
      expect(impactShakeOffset(1).distance, lessThan(0.001));
      expect(impactShakeOffset(0.1).distance, greaterThan(1));
    });
  });
}
