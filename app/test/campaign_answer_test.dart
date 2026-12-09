import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/route_audit.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/balance.dart';
import 'package:voskhod/core/sim/codex_rules.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/manga.dart';
import 'package:voskhod/ui/screens/event_card.dart';

import 'app_smoke_test.dart' show waitFor;

/// Первый вопрос кампании в стране [country].
WorldState _firstQuestion(String country, {int seed = 11, Difficulty difficulty = Difficulty.engineer}) {
  final w = generateRun(
    seed: seed,
    difficulty: difficulty,
    withCampaign: true,
    country: country,
  );
  expect(w.pending.single.event.title, 'Договор на салфетке');
  return w;
}

/// Вопрос эпохи [era] (предыдущие уже отвечены первым вариантом).
WorldState _questionOf(Era era, String country) {
  final w = _firstQuestion(country);
  for (final e in Era.values.takeWhile((e) => e != era)) {
    w.era = e;
    if (w.pending.isEmpty) enqueueEvent(w, campaignEvent(w)!);
    resolveDecision(w, w.pending.single.event.id, 0);
  }
  w.era = era;
  w.pending.clear();
  enqueueEvent(w, campaignEvent(w)!);
  return w;
}

WorldState _reload(WorldState w) => WorldState.fromJson(
  jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>,
);

/// Телефон 360 × 800 dp с масштабом шрифта [scale].
void _phone(WidgetTester t, {double scale = 1.0}) {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 3;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> _open(WidgetTester t, WorldState w) async {
  SharedPreferences.setMockInitialValues({
    'voskhod_run_v1': jsonEncode(w.toJson()),
  });
  await t.runAsync(
    () => rootBundle.loadString('assets/content/fallback_events.json'),
  );
  await t.pumpWidget(const SingularityApp(enableAudio: false));
  await waitFor(t, find.byType(EventCardScreen));
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

/// Абзацы, обрезанные коробкой постоянной высоты (без [Text.maxLines]).
List<String> _clippedTexts(WidgetTester t) {
  final out = <String>[];
  void visit(RenderObject o) {
    if (o is RenderParagraph && o.hasSize && o.maxLines == null) {
      final need = o.getMaxIntrinsicHeight(o.size.width);
      if (need > o.size.height + 0.5) out.add(o.text.toPlainText());
    }
    o.visitChildren(visit);
  }

  for (final v in t.binding.renderViews) {
    visit(v);
  }
  return out;
}

void main() {
  group('цена ответа и обещание (модель)', () {
    test('короткая цена: ресурсы без пояснений, запятые внутри пояснения '
        'не режут', () {
      expect(
        shortPrice('💰 немного денег: проверки жителей стоят времени'),
        '💰 немного денег',
      );
      expect(
        shortPrice('☯️ доброту: соседи, у которых нет машины, останутся '
            'без прогноза, 👁️ след растёт'),
        '☯️ доброту, 👁️ след растёт',
      );
      expect(shortPrice('📊 много данных, 🤝 доверие жителей'),
          '📊 много данных, 🤝 доверие жителей');
      expect(shortPrice('ничего заметного'), 'ничего заметного');
    });

    test('короткая цена каждого вопроса эпохи: все значки на месте, '
        'строка короче полной', () {
      final icon = RegExp(r'[\u{2600}-\u{27BF}\u{1F300}-\u{1FAFF}]',
          unicode: true);
      for (final country in ['kz', 'ng', 'us', 'jp']) {
        for (final era in Era.values) {
          final w = _questionOf(era, country);
          final e = w.pending.single.event;
          for (var i = 0; i < e.choices.length; i++) {
            final price = choicePrice(w, e, i);
            for (final full in [price.gives, price.gets]) {
              final short = shortPrice(full);
              final why = '$country $era $i: $full';
              expect(short, isNotEmpty, reason: why);
              expect(short.length, lessThanOrEqualTo(full.length), reason: why);
              expect(short, isNot(contains(':')), reason: why);
              // значок, с которого начинается ресурс, остаётся;
              // значки внутри пояснения («вернёт часть 💰») уходят с ним
              final leads = RegExp(
                r'(?:^|,\s*)([\u{2600}-\u{27BF}\u{1F300}-\u{1FAFF}])',
                unicode: true,
              ).allMatches(full).map((m) => m[1]!).toList();
              final kept = icon.allMatches(short).map((m) => m[0]!).toList();
              for (final lead in leads) {
                expect(kept, contains(lead), reason: why);
              }
              expect(short.length, lessThanOrEqualTo(60), reason: why);
            }
          }
        }
      }
    });

    test('у каждого вопроса эпохи у каждого варианта есть цена и обещание', () {
      for (final country in ['kz', 'ng', 'us']) {
        for (final era in Era.values) {
          final w = _questionOf(era, country);
          final e = w.pending.single.event;
          expect(isCampaignQuestion(e), isTrue);
          expect(campaignQuestionLine(e), isNotNull);
          for (var i = 0; i < e.choices.length; i++) {
            final price = choicePrice(w, e, i);
            expect(price.gives, isNotEmpty, reason: '$country $era $i');
            expect(price.gets, isNotEmpty, reason: '$country $era $i');
            expect(price.promise, isNotEmpty, reason: '$country $era $i');
            // герои — из страны партии, без чужих имён
            final speaker = castMemberBySpeaker(w.cast, e.speaker)!;
            expect(price.promise, startsWith(speaker.name.dat));
            for (final name in ['Ирина', 'Марк', 'Софи', 'Нгози']) {
              if (w.cast.all.any((m) => m.name.nom.startsWith(name))) continue;
              expect(price.promise, isNot(contains(name)));
            }
          }
        }
      }
    });

    test('подпись кнопки — имя героя в дательном падеже', () {
      expect(
        campaignAnswerLabel(
          _firstQuestion('kz'),
          _firstQuestion('kz').pending.single.event,
        ),
        'Ответить Динаре',
      );
      final ng = _firstQuestion('ng');
      expect(
        campaignAnswerLabel(ng, ng.pending.single.event),
        'Ответить Нгози',
      );
      final startup = _questionOf(Era.startup, 'kz');
      expect(
        campaignAnswerLabel(startup, startup.pending.single.event),
        'Ответить ${startup.cast.investor.name.dat}',
      );
      final corp = _questionOf(Era.corporation, 'ru');
      expect(
        campaignAnswerLabel(corp, corp.pending.single.event),
        'Ответить ${corp.cast.journalist.name.dat}',
      );
    });

    test('реплика героя убрана из текста карточки, остальное на месте', () {
      for (final era in Era.values) {
        final e = _questionOf(era, 'kz').pending.single.event;
        final body = campaignQuestionBody(e);
        expect(body, isNot(contains(campaignQuestionLine(e)!)));
        expect(body, isNotEmpty);
        expect(body, isNot(startsWith('.')));
        expect(body, isNot(contains('\n\n\n')));
      }
      final garage = _firstQuestion('kz').pending.single.event;
      expect(campaignQuestionBody(garage), startsWith('Динара предлагает'));
    });

    test('ответ записывает обещание, оно переживает сохранение', () {
      final w = _firstQuestion('kz');
      final e = w.pending.single.event;
      resolveDecision(w, e.id, 0);
      final said = w.promises[e.id]!;
      expect(said, startsWith('Вы пообещали Динаре, что жители'));
      // на карточке — «за 14 дн.», в записи — последний день срока
      final due = campaignPromiseDue(w, Era.garage)!;
      expect(due, w.tick + 14);
      expect(said, endsWith('агент успешно выполнит задание до конца $due-го дня.'));
      expect(said, isNot(contains('через')));
      expect(choicePrice(w, e, 0).promise, endsWith('за 14\u00A0дн.'));
      expect(campaignPromiseRecall(w), said);
      expect(_reload(w).promises, {e.id: said});
    });

    test('срок каждого обещания со сроком записан последним днём', () {
      for (var i = 0; i < 3; i++) {
        final garage = _firstQuestion('kz');
        resolveDecision(garage, garage.pending.single.event.id, i);
        expect(garage.promises.values.single, contains('до конца ${campaignPromiseDue(garage, Era.garage)}-го дня'));
        final startup = _questionOf(Era.startup, 'kz');
        resolveDecision(startup, startup.pending.single.event.id, i);
        expect(startup.promises['campaign_episode_startup'],
            contains('контракт из ленты до конца ${campaignPromiseDue(startup, Era.startup)}-го дня'));
      }
      expect(promiseWithDeadline('что-то за 14 дн.', null), 'что-то за 14 дн.');
    });

    test('цена платного пилота названа прямо: только один маршрут', () {
      final w = _firstQuestion('kz');
      final e = w.pending.single.event;
      expect(shortPrice(choicePrice(w, e, 2).gives), 'только один маршрут');
    });

    test('«Последняя подпись» без проверки извне называет вопрос журналистки из дела', () {
      final w = _questionOf(Era.singularity, 'kz');
      w.flags.remove('campaign_review_open');
      w.flags['campaign_review_central'] = w.tick;
      final j = w.cast.journalist.name.nom;
      w.pending.clear();
      enqueueEvent(w, campaignEvent(w)!);
      expect(w.pending.single.event.text,
          contains('$j так и не получила ответа на свой вопрос из дела о ночном рейсе: «Почему рейс пропал из прогноза?»'));
      for (final lead in AuditLead.values) {
        for (final l in AuditLead.values) {
          w.flags.remove(l.flag);
        }
        w.flags[lead.flag] = w.tick;
        w.pending.clear();
        enqueueEvent(w, campaignEvent(w)!);
        expect(w.pending.single.event.text, contains('«${lead.question}»'));
        expect(lead.reply, contains(lead.question));
      }
    });

    test('просрочка тоже записывает обещание (решение по договору)', () {
      final w = _firstQuestion('ng');
      final e = w.pending.single.event;
      resolveDecision(w, e.id, 0, timedOut: true);
      expect(w.promises[e.id], startsWith('Вы пообещали Нгози'));
    });

    test('обещания копятся по эпохам по порядку', () {
      final w = _questionOf(Era.singularity, 'kz');
      resolveDecision(w, w.pending.single.event.id, 2);
      expect(w.promises.keys, [
        'campaign_episode_garage',
        'campaign_episode_startup',
        'campaign_episode_corporation',
        'campaign_episode_singularity',
      ]);
      expect(campaignPromiseRecall(w), contains('только у ядра'));
    });

    test('старое сохранение: без обещаний и без цены у карточки', () {
      final w = _firstQuestion('kz');
      final json = jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>;
      json.remove('promises');
      final event = ((json['pending'] as List).single as Map)['event'] as Map;
      for (final c in (event['choices'] as List).cast<Map>()) {
        c
          ..remove('gives')
          ..remove('gets')
          ..remove('promise');
      }
      final old = WorldState.fromJson(json);
      expect(old.promises, isEmpty);
      final e = old.pending.single.event;
      expect(e.choices.first.promise, isEmpty);
      // цена и обещание берутся из текущего текста кампании
      final price = choicePrice(old, e, 0);
      expect(price.promise, startsWith('Динаре'));
      expect(price.gives, isNotEmpty);
      resolveDecision(old, e.id, 0);
      expect(old.promises[e.id], startsWith('Вы пообещали Динаре'));
    });

    test('вопрос без написанной цены: цена из эффектов', () {
      final w = _firstQuestion('kz');
      final e = StoryEvent(
        id: 'campaign_episode_test',
        title: 'Проверка',
        text: 'Текст',
        speaker: w.cast.guide.full.nom,
        artKey: 'scene_garage',
        deadlineClass: DeadlineClass.normal,
        fingerprint: 'x',
        choices: [
          Choice(label: 'Взять', effects: {'money': 5, 'suspicion': 3}),
        ],
      );
      final price = choicePrice(w, e, 0);
      expect(price.gets, contains('деньги'));
      expect(price.gives, contains('след растёт'));
      enqueueEvent(w, e);
      resolveDecision(w, e.id, 0);
      expect(w.promises[e.id], 'Вы пообещали «Взять».');
    });

    test('обычные события обещаний не пишут', () {
      final w = _firstQuestion('kz');
      w.pending.clear();
      final e = StoryEvent(
        id: 'ev_plain',
        title: 'Обычное',
        text: 'Текст',
        speaker: '',
        artKey: 'scene_garage',
        deadlineClass: DeadlineClass.normal,
        fingerprint: 'y',
        choices: [
          Choice(label: 'Да', effects: {'money': 1}, promise: 'x'),
        ],
      );
      enqueueEvent(w, e);
      resolveDecision(w, e.id, 0);
      expect(w.promises, isEmpty);
    });
  });

  group('карточка вопроса эпохи', () {
    for (final country in ['kz', 'ng', 'jp']) {
      testWidgets('$country: «Ответить …» под пальцем → цена → обещание', (
        t,
      ) async {
        _phone(t);
        final w = _firstQuestion(country);
        final guide = w.cast.guide;
        await _open(t, w);
        // реплика героя и портрет видны сразу
        expect(find.byKey(const Key('campaign-line')), findsOneWidget);
        expect(
          find.textContaining('После десяти из района не выбраться'),
          findsOneWidget,
        );
        expect(find.text(guide.full.nom), findsOneWidget);
        // кнопка ответа видна без прокрутки и подписана именем героя
        final answer = find.byKey(const Key('campaign-answer'));
        expect(answer.hitTestable(), findsOneWidget);
        expect(find.text('Ответить ${guide.name.dat}'), findsOneWidget);
        final bottom = t.getBottomLeft(answer).dy;
        expect(bottom, greaterThan(800 - 120), reason: 'внизу экрана');
        // задание и кат-сцена остаются доступны до ответа
        expect(find.text('СОБРАТЬ НОЧНОЙ МАРШРУТ', skipOffstage: false), findsOneWidget);
        // варианты — только в шторке
        final first = w.pending.single.event.choices.first.label;
        expect(find.text(first), findsNothing);

        await t.tap(answer);
        await _settle(t);
        expect(find.byKey(const Key('answer-sheet')), findsOneWidget);
        // все варианты сразу на экране — короткими строками, без прокрутки
        final choices = w.pending.single.event.choices;
        for (var i = 0; i < choices.length; i++) {
          expect(find.text(choices[i].label).hitTestable(), findsOneWidget,
              reason: choices[i].label);
          expect(find.byKey(Key('answer-short-$i')), findsOneWidget);
        }
        // подробная цена и кнопка подтверждения — только у раскрытого
        expect(find.textContaining('ОТДАЁТЕ'), findsNothing);
        expect(find.byKey(const Key('answer-confirm')), findsNothing);

        await t.tap(find.text(first));
        await _settle(t);
        expect(find.textContaining('ОТДАЁТЕ'), findsOneWidget);
        expect(find.textContaining('ПОЛУЧАЕТЕ'), findsOneWidget);
        expect(
          find.textContaining('ОБЕЩАЕТЕ  ${guide.name.dat}'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('answer-short-0')), findsNothing);
        // нажатие на вариант ещё не решение
        final before = GameScope.read(t.element(find.byType(EventCardScreen)));
        expect(before.world!.pending, hasLength(1));
        // другой вариант раскрывается вместо первого (под раскрытым —
        // докрутить: подсказка «Ещё ниже» занимает свою полосу)
        await t.ensureVisible(find.text(choices[1].label));
        await _settle(t);
        await t.tap(find.text(choices[1].label));
        await _settle(t);
        expect(find.byKey(const Key('answer-short-0')), findsOneWidget);
        expect(find.byKey(const Key('answer-short-1')), findsNothing);
        expect(find.textContaining('ОТДАЁТЕ'), findsOneWidget);
        await t.ensureVisible(find.text(first));
        await _settle(t);
        await t.tap(find.text(first));
        await _settle(t);

        final confirm = find.byKey(const Key('answer-confirm'));
        expect(confirm.hitTestable(), findsOneWidget);
        await t.tap(confirm);
        await waitFor(t, find.text('РЕШЕНО!'));
        // кадр места рядом с итогом
        expect(find.byKey(const Key('result-art')), findsOneWidget);
        final promise = find.byKey(const Key('result-promise'));
        expect(promise, findsOneWidget);
        final said = t.widget<Text>(promise).data!;
        expect(said, startsWith('Вы пообещали ${guide.name.dat}'));
        final game = GameScope.read(t.element(promise));
        expect(game.world!.promises.values.single, said);

        // обещание остаётся на вкладке «Ядро» (под кадром итога — докрутить)
        await t.ensureVisible(find.text('ДАЛЬШЕ'));
        await _settle(t);
        await t.tap(find.text('ДАЛЬШЕ'));
        await _settle(t);
        expect(find.byType(EventCardScreen), findsNothing);
        final kept = find.text('🤝 $said');
        await t.scrollUntilVisible(
          kept,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('ВАШИ ОБЕЩАНИЯ'), findsOneWidget);
        expect(find.text('🤝 $said'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      });
    }

    testWidgets('«Стажёр» видит точную цену ответа до подтверждения', (t) async {
      _phone(t);
      final w = _firstQuestion('kz', difficulty: Difficulty.intern);
      await _open(t, w);
      await t.tap(find.byKey(const Key('campaign-answer')));
      await _settle(t);
      await t.tap(find.text(w.pending.single.event.choices.first.label));
      await _settle(t);
      final exact = describeEffects(
          clampEffects(w.pending.single.event.choices.first.effects, w.params, w.era), era: w.era);
      expect(exact, contains('−'));
      expect(find.text(exact), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('«Инженер» до выбора видит цену словами, без чисел', (t) async {
      _phone(t);
      final w = _firstQuestion('kz');
      await _open(t, w);
      await t.tap(find.byKey(const Key('campaign-answer')));
      await _settle(t);
      await t.tap(find.text(w.pending.single.event.choices.first.label));
      await _settle(t);
      final exact = describeEffects(
          clampEffects(w.pending.single.event.choices.first.effects, w.params, w.era), era: w.era);
      expect(find.text(exact), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('шторку можно закрыть: решение не принимается', (t) async {
      _phone(t);
      final w = _firstQuestion('kz');
      await _open(t, w);
      await t.tap(find.byKey(const Key('campaign-answer')));
      await _settle(t);
      await t.tap(find.byTooltip('Назад к карточке'));
      await _settle(t);
      expect(find.byKey(const Key('answer-sheet')), findsNothing);
      final game = GameScope.read(t.element(find.byType(EventCardScreen)));
      expect(game.world!.pending, hasLength(1));
      expect(game.world!.promises, isEmpty);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('вопрос решился, пока шторка открыта: шторка закрывается', (
      t,
    ) async {
      _phone(t);
      final w = _firstQuestion('kz');
      await _open(t, w);
      await t.tap(find.byKey(const Key('campaign-answer')));
      await _settle(t);
      expect(find.byKey(const Key('answer-sheet')), findsOneWidget);
      final game = GameScope.read(t.element(find.byType(EventCardScreen)));
      final id = game.world!.pending.single.event.id;
      // решение пришло не из шторки (как просрочка в часах реального времени)
      await t.runAsync(() => game.decide(id, 1));
      await _settle(t);
      expect(t.takeException(), isNull);
      expect(find.byKey(const Key('answer-sheet')), findsNothing);
      expect(find.byType(EventCardScreen), findsNothing);
      expect(game.world!.promises[id], startsWith('Вы пообещали Динаре'));
      await t.pumpWidget(const SizedBox());
    });

    for (final (country, era) in [
      ('kz', Era.startup),
      ('ng', Era.corporation),
      ('us', Era.singularity),
    ]) {
      testWidgets('360 dp ×1.3, $country $era: карточка и шторка без '
          'переполнения', (t) async {
        _phone(t, scale: 1.3);
        final w = _questionOf(era, country);
        // директива Кодекса принята: экран выбора не заслоняет карточку
        w.codex.putIfAbsent(era.name, () => 'ghost');
        final event = w.pending.single.event;
        final free = [
          for (var i = 0; i < event.choices.length; i++)
            if (!codexLocks(w, event).containsKey(i)) i,
        ].last;
        await _open(t, w);
        expect(t.takeException(), isNull);
        final answer = find.byKey(const Key('campaign-answer'));
        expect(answer.hitTestable(), findsOneWidget);
        expect(_clippedTexts(t), isEmpty);
        final member = castMemberBySpeaker(
          w.cast,
          w.pending.single.event.speaker,
        )!;
        expect(find.text('Ответить ${member.name.dat}'), findsOneWidget);
        await t.tap(answer);
        await _settle(t);
        expect(t.takeException(), isNull);
        final sheet = find
            .descendant(
              of: find.byKey(const Key('answer-sheet')),
              matching: find.byType(Scrollable),
            )
            .first;
        for (final c in w.pending.single.event.choices) {
          final label = find.text(c.label);
          await t.scrollUntilVisible(label, 150, scrollable: sheet);
          await t.pump(const Duration(milliseconds: 100));
          expect(t.takeException(), isNull, reason: c.label);
          expect(_clippedTexts(t), isEmpty, reason: c.label);
        }
        final pick = find.text(event.choices[free].label);
        await t.ensureVisible(pick);
        await t.pump(const Duration(milliseconds: 100));
        await t.tap(pick.hitTestable());
        await _settle(t);
        // раскрытый вариант с кнопкой целиком на экране и без переполнения
        final confirm = find.byKey(const Key('answer-confirm'));
        expect(confirm.hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
        expect(_clippedTexts(t), isEmpty);
        await t.tap(confirm);
        await waitFor(t, find.text('РЕШЕНО!'));
        expect(t.takeException(), isNull);
        expect(find.byKey(const Key('result-promise')), findsOneWidget);
        expect(_clippedTexts(t), isEmpty);
        await t.pumpWidget(const SizedBox());
      });
    }
  });
}
