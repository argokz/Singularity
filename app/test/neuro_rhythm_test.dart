import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/activities/neuro_rhythm.dart';

void main() {
  test('нейрон загорается ровно там, куда заранее указывало кольцо', () {
    final g = NeuroRhythm(seed: 7);
    final promised = g.next;
    expect(promised, isNotNull, reason: 'подсказка есть ещё до первого удара');
    g.advanceTo(NeuroRhythm.beatMs - 1);
    expect(g.lit, isEmpty);
    expect(g.approach, greaterThan(0.95), reason: 'кольцо почти сомкнулось');
    g.advanceTo(NeuroRhythm.beatMs);
    expect(g.lit.keys, [promised]);
    expect(g.beatPhase, 0, reason: 'удар совпадает с началом такта — пульс виден');
    expect(g.next, isNot(promised), reason: 'новая подсказка — на другом нейроне');
  });

  test('попадание, промах, вспышка и тающая дуга', () {
    final g = NeuroRhythm(seed: 3)..advanceTo(NeuroRhythm.beatMs);
    final cell = g.lit.keys.single;
    g.advanceTo(NeuroRhythm.beatMs + NeuroRhythm.windowMs ~/ 2);
    expect(g.remaining(cell), closeTo(0.5, 0.01));
    expect(g.tap(cell), RhythmTap.hit);
    expect(g.flashAt(cell), RhythmTap.hit);
    final empty = List.generate(NeuroRhythm.cells, (i) => i).firstWhere((i) => !g.lit.containsKey(i));
    expect(g.tap(empty), RhythmTap.miss);
    expect(g.flash, RhythmTap.miss);
    expect(g.flashAt(cell), isNull, reason: 'вспышка переехала на новое касание');
    expect((g.hits, g.misses), (1, 1));
    g.advanceTo(g.now + NeuroRhythm.flashMs);
    expect(g.flash, isNull, reason: 'вспышка гаснет сама');
  });

  test('непогашенный нейрон гаснет через окно и тап по нему — промах', () {
    final g = NeuroRhythm(seed: 11)..advanceTo(NeuroRhythm.beatMs);
    final cell = g.lit.keys.single;
    g.advanceTo(NeuroRhythm.beatMs + NeuroRhythm.windowMs + 1);
    expect(g.lit.containsKey(cell), isFalse);
    expect(g.remaining(cell), isNull);
    expect(g.tap(cell), RhythmTap.miss);
  });

  test('рывок времени не теряет удары, конец игры гасит поле', () {
    final a = NeuroRhythm(seed: 5);
    final b = NeuroRhythm(seed: 5);
    for (var ms = 16; ms <= 8000; ms += 16) {
      a.advanceTo(ms);
    }
    b.advanceTo(8000);
    expect(b.spawned, a.spawned);
    expect(b.spawned, (8000 - 1) ~/ NeuroRhythm.beatMs);
    expect(b.over, isTrue);
    expect(b.lit, isEmpty);
    expect(b.next, isNull);
    expect(b.tap(0), isNull, reason: 'после конца касания не считаются');
  });

  test('на последней доле кольцо не обещает лишнюю вспышку', () {
    final g = NeuroRhythm(seconds: 1)..advanceTo(NeuroRhythm.beatMs);
    expect(g.spawned, 1);
    expect(g.next, isNull);
  });

  test('качество: все пойманы — максимум, промахи снижают', () {
    final g = NeuroRhythm(seed: 9);
    for (var ms = 0; ms <= 8000; ms += 20) {
      g.advanceTo(ms);
      for (final c in g.lit.keys.toList()) {
        g.tap(c);
      }
    }
    expect(g.hits, g.spawned);
    expect(g.quality, closeTo(1.2, 1e-9));
    final h = NeuroRhythm(seed: 9)..advanceTo(NeuroRhythm.beatMs);
    h.tap(h.lit.keys.single);
    final before = h.quality;
    expect(h.tap(0), RhythmTap.miss);
    expect(h.quality, lessThan(before));
  });
}
