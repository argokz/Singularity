import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/services/save_service.dart';

void main() {
  test('частые сохранения склеиваются и пишут самое свежее состояние', () async {
    SharedPreferences.setMockInitialValues({});
    final saves = SaveService(await SharedPreferences.getInstance());
    final w = generateRun(seed: 3, difficulty: Difficulty.intern);
    final writes = [for (var day = 1; day <= 5; day++) saves.saveRun(w..tick = day)];
    await Future.wait(writes);
    expect(saves.loadRun()!.tick, 5);
  });

  test('закрытый забег не воскрешает недописанное сохранение', () async {
    SharedPreferences.setMockInitialValues({});
    final saves = SaveService(await SharedPreferences.getInstance());
    final w = generateRun(seed: 4, difficulty: Difficulty.intern);
    final p = saves.loadProfile();
    final pending = saves.saveRun(w);
    unawaited(saves.saveRun(w..tick = 9));
    await saves.closeRun(w, p);
    await pending;
    expect(saves.loadRun(), isNull);
    expect(p.history, hasLength(1));
  });

  test('нечитаемые забег и профиль уходят в резерв, а не стираются', () async {
    SharedPreferences.setMockInitialValues({
      'voskhod_run_v1': '{"v": 1, "битый": true}',
      'voskhod_profile_v1': 'не json',
    });
    final prefs = await SharedPreferences.getInstance();
    final saves = SaveService(prefs);
    expect(saves.loadRun(), isNull);
    expect(saves.loadProfile().history, isEmpty);
    await Future<void>.delayed(Duration.zero);
    expect(prefs.getString(SaveService.backupKey('voskhod_run_v1')), contains('битый'));
    expect(prefs.getString(SaveService.backupKey('voskhod_profile_v1')), 'не json');
  });
}
