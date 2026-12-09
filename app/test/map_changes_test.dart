import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/activities/route_case.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/rescue.dart';
import 'package:voskhod/game/map_changes.dart';
import 'package:voskhod/game/world_map.dart';
import 'package:voskhod/services/game_audio.dart';
import 'package:voskhod/ui/screens/event_card.dart' show resultArtFor;

import 'route_case_test.dart' show addAgent, campaignWorld, succeed;

/// Мир с открытым «Делом агента».
(WorldState, RouteCaseLog) openCase() {
  final w = campaignWorld();
  succeed(w, addAgent(w, 'Ника'));
  return (w, RouteCaseLog.of(w, w.routeCase!));
}

/// Мир после каждого исхода дела.
WorldState found() {
  final (w, log) = openCase();
  expect(
    solveRouteCase(w, List.generate(log.count, (i) => i), log.missing),
    isNull,
  );
  return w;
}

WorldState accepted() {
  final (w, _) = openCase();
  resolveDecision(w, routeCaseEventId, 0);
  return w;
}

WorldState hearing({int? choice}) {
  final w = accepted();
  w.tick = w.routeCase!.hearingTick;
  deliverRouteHearing(w);
  if (choice != null) resolveDecision(w, routeHearingEventId, choice);
  return w;
}

/// Прямоугольник целиком внутри проверяемого.
Matcher _contains(Rect inner) => predicate<Rect>(
  (outer) =>
      inner.left >= outer.left - 1e-6 &&
      inner.top >= outer.top - 1e-6 &&
      inner.right <= outer.right + 1e-6 &&
      inner.bottom <= outer.bottom + 1e-6,
  'содержит $inner',
);

void main() {
  group('кадр к итогу решения', () {
    test('город изменился — его новый вид с подписью', () {
      final w = accepted();
      final art = resultArtFor(w, 'scene_city_night')!;
      expect(art.asset, HomeMapState.closedStop.asset);
      expect(art.caption, homeMapCaption(w, HomeMapState.closedStop));
      expect(art.caption, isNotEmpty);
    });

    test('слушания вернули остановку — кадр меняется на слушания', () {
      final w = hearing(choice: 0);
      final art = resultArtFor(
        w,
        'scene_government',
        mapBefore: HomeMapState.closedStop,
      )!;
      expect(art.asset, HomeMapState.hearing.asset);
    });

    test('город не изменился — сцена события без подписи', () {
      final w = found();
      final art = resultArtFor(
        w,
        'scene_office',
        mapBefore: HomeMapState.litStop,
      )!;
      expect(art.asset, isNull);
      expect(art.sceneKey, 'scene_office');
      expect(art.caption, isEmpty);
      expect(resultArtFor(campaignWorld(), 'scene_garage')!.asset, isNull);
      expect(resultArtFor(null, 'scene_garage'), isNull);
    });

    test('картинки перемен есть в ассетах', () {
      for (final s in HomeMapState.values) {
        expect(File(s.asset).existsSync(), isTrue, reason: s.asset);
      }
    });
  });

  group('родной город на карте: итог дела о вечернем рейсе', () {
    test('нет дела или оно открыто — плашки нет', () {
      expect(homeMapState(campaignWorld()), isNull);
      expect(homeMapState(openCase().$1), isNull);
    });

    test('каждый исход — своя иллюстрация', () {
      expect(homeMapState(found()), HomeMapState.litStop);
      expect(homeMapState(accepted()), HomeMapState.closedStop);
      expect(
        homeMapState(hearing()),
        HomeMapState.hearing,
        reason: 'водитель на слушаниях',
      );
      expect(
        homeMapState(hearing(choice: 0)),
        HomeMapState.hearing,
        reason: 'остановку вернули',
      );
      expect(
        homeMapState(hearing(choice: 1)),
        HomeMapState.closedStop,
        reason: 'остановку не вернули',
      );
    });

    test('подпись и «почему так» — из фактов дела и памяти ядра', () {
      final w = found();
      final stop = w.routeCase!.missingStop;
      expect(homeMapCaption(w, HomeMapState.litStop), contains(stop));
      final reasons = homeMapReasons(w);
      expect(reasons, isNotEmpty);
      expect(reasons.first, startsWith('День ${w.routeCase!.resolvedTick}.'));
      expect(reasons.join(' '), contains(stop));
      expect(reasons.join(' '), contains('Ника'));

      final kept = hearing(choice: 1);
      final why = homeMapReasons(kept);
      expect(why.length, 2, reason: 'принятый отчёт и слушания');
      expect(why.last, contains(kept.routeCase!.driverName));
      expect(
        homeMapCaption(kept, HomeMapState.closedStop),
        contains('так и не вернули'),
      );

      // память вытеснена — остаётся сводка дела
      final bare = found()..memories.clear();
      expect(
        homeMapReasons(bare).single,
        contains(bare.routeCase!.missingStop),
      );
    });

    test('иллюстрации на месте и подключены в pubspec', () {
      for (final s in HomeMapState.values) {
        final file = File(s.asset);
        expect(file.existsSync(), isTrue, reason: s.asset);
        final bytes = file.readAsBytesSync();
        expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WEBP');
        expect(bytes.length, lessThan(80 * 1024), reason: 'маленькая плашка');
      }
      expect(
        File('pubspec.yaml').readAsStringSync(),
        contains('- assets/art/map/'),
      );
      expect(File('tool/gen_map_states.py').existsSync(), isTrue);
    });
  });

  group('агент в пути', () {
    test('аватар едет по дуге задания от штаба к цели', () {
      final w = campaignWorld();
      final a = addAgent(w, 'Ника');
      final home = mapPins[w.regions.first.id]!;
      final target = w.regions.firstWhere((r) => r.id != w.regions.first.id);
      final pin = mapPins[target.id]!;
      a.mission = Mission(
        type: MissionType.campaign,
        regionId: target.id,
        startTick: w.tick,
        endTick: w.tick + 4,
        successChance: 1,
      );
      a.status = AgentStatus.mission;
      expect(travellingAgents(w), [a]);
      expect(agentMapPosition(w, a), home);
      w.tick += 2;
      expect(missionProgress(w, a.mission!), 0.5);
      expect(agentMapPosition(w, a), missionArcPoint(home, pin, 0.5));
      w.tick += 2;
      final end = agentMapPosition(w, a)!;
      expect((end - pin).distance, lessThan(0.001));
      w.tick += 5;
      expect(
        missionProgress(w, a.mission!),
        1,
        reason: 'не уезжает дальше цели',
      );
    });

    test('задание дома — круг около штаба, напарник не дублирует аватар', () {
      final w = campaignWorld();
      final lead = addAgent(w, 'Ника');
      final partner = addAgent(w, 'Тимур', gender: Gender.m);
      final home = mapPins[w.regions.first.id]!;
      lead.mission = Mission(
        type: MissionType.campaign,
        regionId: w.regions.first.id,
        startTick: w.tick,
        endTick: w.tick + 2,
        successChance: 1,
      );
      partner.mission = Mission(
        type: MissionType.campaign,
        regionId: w.regions.first.id,
        startTick: w.tick,
        endTick: w.tick + 2,
        successChance: 1,
        leadId: lead.id,
      );
      lead.status = AgentStatus.mission;
      partner.status = AgentStatus.mission;
      expect(travellingAgents(w), [lead]);
      expect((agentMapPosition(w, lead)! - home).distance, closeTo(26, 0.01));
    });
  });

  group('статус не только цветом', () {
    test('SOS: самое срочное окно вызволения в регионе', () {
      final w = campaignWorld();
      final region = w.regions[1];
      final a = addAgent(w, 'Ника');
      final b = addAgent(w, 'Тимур', gender: Gender.m);
      openRescue(w, a, region);
      w.rescues.add(
        Rescue(agentId: b.id, regionId: region.id, untilTick: w.tick + 2),
      );
      expect(sosByRegion(w), {region.id: 2});
      w.tick += 3;
      expect(sosByRegion(w), {region.id: rescueWindow - 3});
    });

    test(
      'плашка итога и SOS не закрывают соседние точки ни при каком штабе',
      () {
        // карта от телефона ~340 dp (минус поля и рамка) до планшета; на
        // 360 dp карта шириной ~322 dp
        for (var width = 296.0; width <= 760; width += 2) {
          final bounds = Size(width, width / mapSize.aspectRatio);
          final sx = bounds.width / mapSize.width;
          final sy = bounds.height / mapSize.height;
          final pins = {
            for (final MapEntry(:key, :value) in mapPins.entries)
              key: Offset(value.dx * sx, value.dy * sy),
          };
          final discs = [for (final p in pins.values) pinDisc(p)];
          for (final home in pins.keys) {
            final badge = placeMarker(
              pins[home]!,
              const Size(72, 48),
              bounds,
              discs,
              gap: 24,
            );
            expect(
              Offset.zero & bounds,
              _contains(badge),
              reason: 'в пределах карты',
            );
            for (final MapEntry(:key, :value) in pins.entries) {
              expect(
                badge.contains(value),
                isFalse,
                reason: 'штаб $home ($width dp): плашка закрыла точку $key',
              );
            }
            for (final region in pins.keys) {
              final sos = placeMarker(
                pins[region]!,
                const Size.square(48),
                bounds,
                [...discs, badge],
                gap: mapPinDisc / 2,
                aboveFirst: true,
              );
              expect(Offset.zero & bounds, _contains(sos));
              for (final MapEntry(:key, :value) in pins.entries) {
                expect(
                  sos.contains(value),
                  isFalse,
                  reason:
                      'SOS у $region (штаб $home, $width dp) закрыл точку $key',
                );
              }
            }
          }
        }
      },
    );

    test('владелец региона и буквы соперников', () {
      final w = campaignWorld();
      final r = w.regions.first;
      r.control = 0;
      r.rivalControl.clear();
      expect(regionOwner(r), '');
      r.control = 10;
      expect(regionOwner(r), 'you');
      final rival = w.rivals.first;
      r.rivalControl[rival.id] = 30;
      expect(regionOwner(r), rival.id);
      final marks = {for (final x in w.rivals) rivalMark(w, x.id)};
      expect(marks.length, w.rivals.length, reason: 'буквы не повторяются');
      expect(rivalMark(w, rival.id), rival.name[0].toUpperCase());
    });
  });

  group('лейтмотив ночного рейса', () {
    test('моменты эпизода → стингеры: фортепиано, струнные, целиком', () {
      expect(motifCue(MotifMoment.garageQuestion), GameCue.motifPiano);
      expect(motifCue(MotifMoment.caseCheck), GameCue.motifStrings);
      expect(motifCue(MotifMoment.litStop), GameCue.motifFull);
      expect(
        {for (final m in MotifMoment.values) motifCue(m)}.length,
        MotifMoment.values.length,
      );
      for (final m in MotifMoment.values) {
        expect(motifCue(m).isMotif, isTrue);
      }
      expect(GameCue.success.isMotif, isFalse);
    });

    test('у каждого сигнала свой файл; стингеры 2–6 с моно 80k', () {
      expect(
        {for (final c in GameCue.values) c.asset}.length,
        GameCue.values.length,
      );
      expect(
        GameCue.event.asset,
        'audio/event.mp3',
        reason: 'старые файлы не переименованы',
      );
      expect(GameCue.motifFull.asset, 'audio/motif_full.mp3');
      for (final c in GameCue.values.where((c) => c.isMotif)) {
        final file = File('assets/${c.asset}');
        expect(file.existsSync(), isTrue, reason: c.asset);
        // 80 кбит/с = 10 000 байт в секунду
        final seconds = file.lengthSync() / 10000;
        expect(seconds, inInclusiveRange(2, 6.2), reason: c.asset);
      }
      expect(File('tool/gen_motif.py').existsSync(), isTrue);
    });
  });
}
