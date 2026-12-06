import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/content/world_content.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';

void main() {
  test('12 стран: у каждой регион карты, города и трое героев во всех падежах', () {
    expect(countries, hasLength(12));
    final regionIds = {for (final r in regionTemplates) r.id};
    for (final c in countries) {
      expect(regionIds, contains(c.regionId), reason: c.id);
      expect(c.cities, isNotEmpty, reason: c.id);
      for (final m in c.cast.all) {
        expect(m.name.all, hasLength(6));
        expect(m.full.all, hasLength(6));
        expect(m.full.nom, contains(m.name.nom), reason: '${c.id}: полное имя содержит короткое');
      }
    }
    // каждый регион карты доступен для старта
    expect({for (final c in countries) c.regionId}, regionIds);
  });

  test('выбранная страна задаёт родной регион, город и героев', () {
    final w = generateRun(seed: 11, difficulty: Difficulty.engineer, country: 'kz');
    expect(w.country, 'kz');
    expect(w.regions.first.id, 'eurasia');
    expect(countryById('kz').cities, contains(w.startCity));
    expect(w.cast.guide.full.nom, 'Динара Сейтказиева');
  });

  test('выбор страны и основателя не меняет остальной мир того же seed', () {
    final a = generateRun(seed: 5, difficulty: Difficulty.engineer, country: 'jp');
    final b = generateRun(seed: 5, difficulty: Difficulty.engineer, country: 'br', founder: 'бывший хакер');
    expect(a.rivals.map((r) => r.name), b.rivals.map((r) => r.name));
    expect(b.founderTrait, 'бывший хакер');
  });

  test('шаблоны подставляют нужный падеж', () {
    final kz = countryById('kz').cast;
    expect(castText(kz, '{investor.dat} пишут, {journalist.full.acc} ждут'),
        'Ерлану пишут, Камилу Абенову ждут');
    expect(castText(countryById('jp').cast, 'у {guide.gen}'), 'у Юко');
  });

  test('старое сохранение без страны — исходные герои', () {
    final w = generateRun(seed: 3, difficulty: Difficulty.intern);
    final json = w.toJson()..remove('country');
    expect(WorldState.fromJson(json).cast.guide.name.nom, 'Ирина');
    expect(castMemberBySpeaker(countryById('us').cast, 'Марк Седов')?.role, 'investor');
  });
}
