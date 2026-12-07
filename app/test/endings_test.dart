import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/content/endings.dart';
import 'package:voskhod/core/content/lore.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/ai_mind.dart' show dominantHabit, habitLeadMargin, updateHabits;
import 'package:voskhod/core/sim/balance.dart' show eraScale;
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/services/save_service.dart';
import 'package:voskhod/services/story_api.dart';
import 'package:voskhod/ui/manga_page.dart';

import 'story_api_test.dart' show jsonResponse;

/// Законченная партия с заданным характером ядра и стилем игрока.
WorldState ended({
  RunStatus status = RunStatus.won,
  LossReason reason = LossReason.none,
  Map<Habit, double> habits = const {},
  double morality = 0,
  String? charter,
  String country = 'ru',
  String name = 'ЗАРЯ',
}) {
  final w = generateRun(seed: 31, difficulty: Difficulty.engineer, coreName: name, country: country)
    ..status = status
    ..lossReason = reason
    ..morality = morality;
  for (final h in Habit.values) {
    w.habits[h] = habits[h] ?? 0;
  }
  if (charter != null) w.flags['campaign_charter_$charter'] = 1;
  return w;
}

const careCore = {Habit.care: 80.0, Habit.cunning: 40.0, Habit.ambition: 50.0};
const cunningCore = {Habit.cunning: 80.0, Habit.care: 40.0, Habit.ambition: 50.0};
const ambitionCore = {Habit.ambition: 80.0, Habit.care: 40.0, Habit.cunning: 50.0};
const balancedCore = {Habit.ambition: 50.0, Habit.care: 52.0, Habit.cunning: 55.0};

/// Мир, который заслужил секретную концовку (без знания о НУЛЕ).
WorldState secretWorld() {
  final w = ended(habits: balancedCore, charter: 'council');
  w.agents
    ..clear()
    ..addAll([
      for (var i = 0; i < 3; i++) Agent(id: 'a$i', name: 'Агент $i', cls: AgentClass.values[i]),
    ]);
  w.codex['startup'] = 'open_source';
  return w;
}

void main() {
  group('характер ядра и стиль игрока', () {
    test('главная привычка нужна с перевесом, иначе характер в равновесии', () {
      expect(coreCharacter(ended(habits: careCore)), Habit.care);
      expect(coreCharacter(ended(habits: balancedCore)), isNull);
      expect(coreCharacter(ended(habits: {Habit.care: 100, Habit.cunning: 100, Habit.ambition: 100})), isNull,
          reason: 'привычки упёрлись в потолок вместе — характера нет');
      expect(coreCharacter(ended(habits: {Habit.care: 6})), isNull, reason: 'характер ещё не вырос');
    });

    test('финал и реплики ядра читают характер по одному правилу', () {
      for (final habits in [careCore, cunningCore, ambitionCore, balancedCore, const <Habit, double>{}]) {
        final w = ended(habits: habits);
        expect(coreCharacter(w), dominantHabit(w));
      }
      // перевес меньше порога — равновесие, ровно на пороге — характер
      final w = ended(habits: {Habit.care: 40, Habit.cunning: 40 - habitLeadMargin + 0.5});
      expect(coreCharacter(w), isNull);
      w.habits[Habit.cunning] = 40 - habitLeadMargin;
      expect(coreCharacter(w), Habit.care);
    });

    test('решения одного стиля дают характер, а привычки не упираются в 100 все вместе', () {
      final w = ended();
      for (var i = 0; i < 80; i++) {
        updateHabits(w, {'money': 40 * eraScale(w.era), 'compute': 10 * eraScale(w.era), 'suspicion': 1});
      }
      expect(coreCharacter(w), Habit.ambition);
      expect(w.habits[Habit.ambition], lessThan(100), reason: 'у потолка рост замедляется');
      expect(w.habits.values.fold(0.0, (a, b) => a + b), lessThanOrEqualTo(habitBudget + 1e-9));
      final copy = WorldState.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);
      expect(copy.habits[Habit.ambition], closeTo(w.habits[Habit.ambition]!, 1e-9));
      expect(w.toJson().containsKey('habitDrive'), isFalse, reason: 'рост без потолка больше не нужен');
    });

    test('стиль игрока: мораль, хартия и нарушения Кодекса', () {
      expect(playerStance(ended(morality: 50)), PlayerStance.kind);
      expect(playerStance(ended(morality: -50)), PlayerStance.ruthless);
      expect(playerStance(ended(morality: 10)), PlayerStance.neutral);
      expect(playerStance(ended(charter: 'cities')), PlayerStance.kind);
      expect(playerStance(ended(charter: 'core')), PlayerStance.ruthless);
      final breaker = ended()..codexBreaks['open_source'] = 2;
      expect(playerStance(breaker), PlayerStance.ruthless, reason: 'нарушения Кодекса — жёсткая игра');
    });

    test('несовпадение: заботливое ядро у жёсткого игрока, хитрое и амбициозное — у доброго', () {
      expect(characterMismatch(Habit.care, PlayerStance.ruthless), isTrue);
      expect(characterMismatch(Habit.care, PlayerStance.kind), isFalse);
      expect(characterMismatch(Habit.cunning, PlayerStance.kind), isTrue);
      expect(characterMismatch(Habit.cunning, PlayerStance.ruthless), isFalse);
      expect(characterMismatch(Habit.ambition, PlayerStance.kind), isTrue);
      expect(characterMismatch(Habit.ambition, PlayerStance.neutral), isFalse);
      expect(characterMismatch(null, PlayerStance.ruthless), isFalse);
    });
  });

  group('концовки победы', () {
    final cases = <(String, WorldState, bool)>[
      (endingGuardian, ended(habits: careCore, morality: 40), false),
      (endingShadow, ended(habits: cunningCore, morality: -40), false),
      (endingEmperor, ended(habits: ambitionCore, morality: -10), false),
      (endingTechnocrat, ended(habits: balancedCore), false),
      (endingQuietVeto, ended(habits: careCore, morality: -60), true),
      (endingDoubleBottom, ended(habits: cunningCore, charter: 'cities'), true),
      (endingBigDream, ended(habits: ambitionCore, morality: 70), true),
      // ядро в равновесии — «Технократ» при любом стиле игрока: «Хранитель»
      // и «Император» требуют заботливого и амбициозного ядра
      (endingTechnocrat, ended(habits: balancedCore, morality: 60), false),
      (endingTechnocrat, ended(habits: balancedCore, charter: 'core'), false),
      // характер не сложился вовсе — ядро повторяет за игроком
      (endingGuardian, ended(morality: 60), false),
      (endingEmperor, ended(charter: 'core'), false),
    ];
    for (final (id, w, mismatch) in cases) {
      test('$id (несовпадение: $mismatch)', () {
        final e = resolveEnding(w)!;
        expect(e.id, id);
        expect(e.mismatch, mismatch);
        expect(e.def.won, isTrue);
        expect(e.text, contains('ЗАРЯ'));
        expect(e.text, isNot(contains('{')), reason: 'все шаблоны подставлены');
      });
    }

    test('концовка детерминирована и не зависит от загрузки сохранения', () {
      final w = ended(habits: careCore, morality: -60);
      final copy = WorldState.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);
      expect(resolveEnding(copy)!.id, resolveEnding(w)!.id);
      expect(resolveEnding(copy)!.text, resolveEnding(w)!.text);
    });

    test('идущая партия концовки не имеет', () {
      expect(resolveEnding(ended(status: RunStatus.alive)), isNull);
    });

    test('герои кампании — из страны старта, а не из шаблона', () {
      for (final c in countries) {
        final w = ended(habits: careCore, morality: 40, country: c.id);
        final text = resolveEnding(w)!.text;
        expect(text, contains(c.cast.guide.name.nom));
      }
    });

    test('в эпилоге — продукт, поглощённые соперники и Кодекс', () {
      final w = ended(habits: careCore, morality: 40)
        ..product = 'alarm'
        ..productRating = 4
        ..codex['startup'] = 'open_source';
      w.rivals.first.absorbed = true;
      final lines = resolveEnding(w)!.epilogue.join(' ');
      expect(lines, contains('Флагман'));
      expect(lines, contains(w.rivals.first.name));
      expect(lines, contains('сдержан'));
      w.codexBreaks['open_source'] = 2;
      expect(resolveEnding(w)!.epilogue.join(' '), contains('нарушен: 2 раза'));
    });
  });

  group('секретная концовка', () {
    test('нужно знать о НУЛЕ: фрагмент «Письмо самому себе» или имя ядра', () {
      final w = secretWorld();
      expect(secretEndingMissing(w), ['знание о НУЛЕ']);
      expect(resolveEnding(w)!.id, isNot(endingSecret));
      expect(resolveEnding(w, loreFound: {secretLoreFragment})!.id, endingSecret);
      w.core.name = 'нуль';
      expect(resolveEnding(w)!.id, endingSecret);
      expect(loreFragments.any((f) => f.id == secretLoreFragment), isTrue);
    });

    test('каждое условие обязательно', () {
      const lore = {secretLoreFragment};
      final breaks = <String, void Function(WorldState)>{
        'проигрыш': (w) => w.status = RunStatus.lost,
        'кнопка у ядра': (w) {
          w.flags.remove('campaign_charter_council');
          w.flags['campaign_charter_core'] = 1;
        },
        'потерян агент': (w) => w.agents.first.status = AgentStatus.defected,
        'мало агентов': (w) => w.agents.removeLast(),
        'нарушен Кодекс': (w) => w.codexBreaks['open_source'] = 1,
        'нет Кодекса': (w) => w.codex.clear(),
        'характер перекошен': (w) => w.habits[Habit.care] = 90,
        'характер не вырос': (w) {
          for (final h in Habit.values) {
            w.habits[h] = 10;
          }
        },
      };
      for (final MapEntry(key: why, value: spoil) in breaks.entries) {
        final w = secretWorld();
        expect(resolveEnding(w, loreFound: lore)!.id, endingSecret);
        spoil(w);
        expect(resolveEnding(w, loreFound: lore)!.id, isNot(endingSecret), reason: why);
      }
    });

    test('без кампании кнопка «Стоп» у людей — это мораль не ниже нуля', () {
      final w = secretWorld()..flags.remove('campaign_charter_council');
      expect(resolveEnding(w, loreFound: {secretLoreFragment})!.id, endingSecret);
      w.morality = -5;
      expect(resolveEnding(w, loreFound: {secretLoreFragment})!.id, isNot(endingSecret));
    });

    test('после секретной концовки второй сервер в «Серверной» не молчит', () {
      final cast = countryById('ru').cast;
      String founder(String ending) => localHubScene(
              won: true, reason: LossReason.none, era: Era.singularity, cast: cast, ending: ending)
          .firstWhere((l) => l.$1 == 'Основатель')
          .$2;
      expect(founder(endingSecret), contains('здоровается'));
      expect(founder(endingGuardian), contains('молчит'));
    });

    test('секретная концовка открывает фрагмент «Ключ»', () {
      final key = loreFragments.firstWhere((f) => f.id == 'the_key');
      expect(key.requires((runs: 1, wins: 1, wonOn: const {}, endings: {endingSecret})), isTrue);
    });
  });

  group('эпилоги поражений', () {
    test('по характеру ядра, с причиной проигрыша', () {
      final care = resolveEnding(ended(status: RunStatus.lost, reason: LossReason.bankrupt, habits: careCore))!;
      expect(care.id, endingLossCare);
      expect(care.def.won, isFalse);
      expect(care.text, startsWith('Деньги кончились'));
      expect(resolveEnding(ended(status: RunStatus.lost, reason: LossReason.shutdown, habits: cunningCore))!.id,
          endingLossCunning);
      expect(resolveEnding(ended(status: RunStatus.lost, reason: LossReason.rivalWon, habits: ambitionCore))!.id,
          endingLossAmbition);
      expect(resolveEnding(ended(status: RunStatus.lost, reason: LossReason.eraFailed))!.id, endingLossQuiet);
    });

    test('спор характера с игроком попадает в эпилог', () {
      final e = resolveEnding(
          ended(status: RunStatus.lost, reason: LossReason.shutdown, habits: careCore, morality: -80))!;
      expect(e.mismatch, isTrue);
      expect(e.epilogue.first, contains('жёсткими'));
    });
  });

  group('коллекция концовок', () {
    test('все id уникальны, у каждой есть подсказка и текст', () {
      expect(endingDefs.map((e) => e.id).toSet(), hasLength(endingsTotal));
      for (final d in endingDefs) {
        expect(d.title, isNotEmpty);
        expect(d.hint, isNotEmpty);
        expect(d.brief.length, lessThanOrEqualTo(400));
        expect(d.title.length, lessThanOrEqualTo(60));
        expect(d.won ? d.family : 'x', isNotEmpty, reason: 'у победы — семейство для рассказчика');
        for (final bad in ['Ирина', 'Марк', 'София']) {
          expect(d.text, isNot(contains(bad)), reason: 'имена героев — только через шаблон');
        }
      }
      expect(endingDefs.where((d) => d.secret).single.id, endingSecret);
    });

    test('старые id концовок переводятся в новые', () {
      expect(endingById('savior')!.id, endingGuardian);
      expect(endingById('dark_genius')!.id, endingEmperor);
      expect(endingsFound({'savior', 'guardian', 'secret', 'мусор'}), 2);
    });

    test('профиль сохраняет коллекцию, старый профиль читается', () async {
      SharedPreferences.setMockInitialValues({
        'voskhod_profile_v1': jsonEncode({
          'deviceId': 'old',
          'endings': ['savior', 'technocrat', 'dark_genius'],
        }),
      });
      final saves = SaveService(await SharedPreferences.getInstance());
      final p = saves.loadProfile();
      expect(p.endings, {endingGuardian, endingTechnocrat, endingEmperor});

      final w = ended(status: RunStatus.lost, reason: LossReason.bankrupt, habits: cunningCore);
      await saves.closeRun(w, p, ending: resolveEnding(w)!.id);
      final again = saves.loadProfile();
      expect(again.endings, contains(endingLossCunning));
      expect(again.history.last.ending, endingLossCunning);
      expect(endingsFound(again.endings), 4);
    });
  });

  group('рассказчик и страница манги', () {
    test('концовка уходит рассказчику, название остаётся нашим', () async {
      final sent = <Map<String, dynamic>>[];
      final api = StoryApi(
        baseUrl: 'localhost:8787',
        deviceId: 'device-test-1234',
        client: MockClient((req) async {
          sent.add(jsonDecode(req.body) as Map<String, dynamic>);
          return req.url.path.endsWith('ending')
              ? jsonResponse({'fallback': false, 'title': 'Другое', 'text': 'Ядро решило само.', 'epilogue_lines': []})
              : jsonResponse({'fallback': false, 'title': 'Сага', 'epitaph': 'Е', 'summary': 'С', 'lesson': 'У'});
        }),
      );
      final w = ended(habits: careCore, morality: -60);
      final e = resolveEnding(w)!;
      final text = await api.ending(w, e);
      expect(text!.title, 'Тихое вето');
      expect(text.text, 'Ядро решило само.');
      expect(sent.last['ending'], 'savior');
      expect(sent.last['ending_id'], endingQuietVeto);
      expect(sent.last['ending_title'], 'Тихое вето');
      expect(sent.last['core_habit'], 'care');
      expect(sent.last['mismatch'], isTrue);
      // герои страны старта, а не российской кампании по умолчанию
      expect(sent.last['cast_names'], [for (final m in w.cast.all) m.full.nom]);

      final lost = ended(status: RunStatus.lost, reason: LossReason.shutdown, habits: ambitionCore);
      await api.chronicle(lost, ending: resolveEnding(lost));
      expect(sent.last['ending_id'], endingLossAmbition);
      expect(sent.last['ending_title'], 'Недостроенная башня');
    });

    test('страница манги финала называет концовку', () {
      final w = ended(habits: cunningCore, morality: -40);
      final page = mangaPageFromFinale(w, runEnding: resolveEnding(w));
      expect(page.panels.last.caption, 'ТЕНЬ');
      expect(page.panels.last.artKey, 'scene_hacker_den');
      expect(mangaShareText(page), contains('Концовка «Тень»'));

      final lost = ended(status: RunStatus.lost, reason: LossReason.bankrupt, habits: careCore);
      final lostPage = mangaPageFromFinale(lost, runEnding: resolveEnding(lost));
      expect(lostPage.panels.last.caption, 'ЭПИЛОГ: ДОБРЫЙ СЛЕД');
      // последний кадр поражения — картинка самой концовки, как на её карточке
      expect(lostPage.panels.last.artKey, resolveEnding(lost)!.artKey);
      final towerWorld = ended(status: RunStatus.lost, reason: LossReason.shutdown, habits: ambitionCore);
      final tower = mangaPageFromFinale(towerWorld, runEnding: resolveEnding(towerWorld));
      expect(tower.panels.last.artKey, 'scene_office', reason: 'Недостроенная башня, а не общая тревога');
      expect(mangaShareText(mangaPageFromDaily(lost)), isNot(contains('Концовка')));

      final secret = secretWorld();
      final secretPage = mangaPageFromFinale(secret, runEnding: resolveEnding(secret, loreFound: {secretLoreFragment}));
      expect(secretPage.heading, 'СЕКРЕТНАЯ КОНЦОВКА');
      expect(secretPage.panels.last.caption, 'ВТОРОЙ СЕРВЕР');
    });
  });
}
