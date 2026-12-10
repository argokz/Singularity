import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voskhod/content/art_keys.dart';
import 'package:voskhod/ui/live_scene.dart';
import 'package:voskhod/ui/screens/event_card.dart' show SceneArt;

Widget host(Widget child, {bool reduceMotion = false}) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(width: 320, child: child),
      ),
    );

void main() {
  test('у каждой сцены свой эффект или только наезд камеры', () {
    for (final k in sceneArtKeys) {
      expect(sceneFxFor(k), isA<SceneFx>());
    }
    expect(sceneFxFor('scene_server_room_alarm'), SceneFx.alarm);
    expect(sceneFxFor('scene_city_night'), SceneFx.lights);
    expect(sceneFxFor('scene_press'), SceneFx.flash);
    expect(sceneFxFor('scene_generic'), SceneFx.none);
    expect(sceneFxFor('неизвестная'), SceneFx.none);
  });

  test('эффекты рисуются в любой момент круга без ошибок', () {
    for (final fx in SceneFx.values) {
      for (var i = 0; i <= 20; i++) {
        final rec = ui.PictureRecorder();
        SceneFxPainter(fx, i / 20, 7).paint(Canvas(rec), const Size(320, 170));
        rec.endRecording().dispose();
      }
    }
    expect(SceneFxPainter(SceneFx.alarm, 0.1, 1).shouldRepaint(SceneFxPainter(SceneFx.alarm, 0.2, 1)), isTrue);
  });

  testWidgets('живой кадр: наезд и эффект сцены', (tester) async {
    await tester.pumpWidget(host(const SceneArt(artKey: 'scene_server_room_alarm', height: 170, animate: true)));
    expect(find.byType(LiveScene), findsOneWidget);
    expect(find.byKey(const Key('scene-fx-alarm')), findsOneWidget);
    // круг идёт и повторяется
    await tester.pump(liveSceneLoop * 1.5);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('без анимаций — статичная картинка', (tester) async {
    await tester.pumpWidget(host(const SceneArt(artKey: 'scene_server_room_alarm', height: 170)));
    expect(find.byType(LiveScene), findsNothing);
    await tester.pumpWidget(
        host(const SceneArt(artKey: 'scene_server_room_alarm', height: 170, animate: true), reduceMotion: true));
    expect(find.byType(LiveScene), findsNothing);
  });
}
