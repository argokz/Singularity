import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/easter_eggs.dart';
import 'package:voskhod/core/content/name_filter.dart';

void main() {
  group('фильтр имени ядра', () {
    test('обычные и пасхальные имена проходят', () {
      const ok = [
        'ВОСХОД', 'Тест', 'НУЛЬ', 'NULL', 'HAL', 'ХАЛ', 'ХЭЛ', 'GLaDOS', 'ГЛАДОС', 'SKYNET',
        'СКАЙНЕТ', 'Алиса', 'ALICE', 'БАЙТ', 'BYTE', 'Мурка 3000', 'R2-D2', 'HAL 9000', 'Сукно',
        'Колебание', 'Страхуя', 'Скилл', 'Хуан', 'Робот Вася', 'ROBOT', 'Героиня', 'Т-800',
        'Мира', 'ИИ Ёжик', 'Звезда*', 'Ядро *', 'S*T*A*R', 'Pixel', 'Звёздочка', 'Ученик', 'По любви', 'Sunny', 'Hugo', 'Nova',
        'Rapper', 'RAPPER BOT', 'Гарем', 'Huygens', 'Shiitake', 'Гюйгенс',
      ];
      for (final n in ok) {
        expect(isCoreNameBlocked(n), isFalse, reason: '«$n» — нормальное имя (${findBannedWord(n)})');
      }
      // все пасхалки распознаются и после фильтра
      for (final n in ['НУЛЬ', 'HAL', 'GLaDOS', 'SKYNET', 'Алиса', 'БАЙТ']) {
        expect(easterEggFor(safeCoreName(n)), isNotNull, reason: n);
      }
    });

    test('мат и грубость ловятся, в том числе с уловками', () {
      const bad = [
        'Хуй', 'ХУЙЛО', 'нахуй', 'пиздец', 'Блядь', 'сука', 'ебать', 'мудак',
        'хyй', // латинская y
        'XУЙ', // латинская X
        'х.у.й', 'х-у-й', 'х_у_й', 'х у й', 'ху й', 'пи здец', 'х уйло',
        'хуууууй', 'БЛЯЯЯ', 'сукааа',
        'х\u200Bуй', // невидимый пробел
        'пи\u00ADздец', // мягкий перенос
        'CEKC', // латиница, похожая на кириллицу
        'fuck', 'FUCK', 'f.u.c.k', 'f*ck me', 'fuuuck', 'fu ck', 'ｆｕｃｋ', 'shit', 'sh!t', 'p0rn', 'pornstar',
        'fuсk', // кириллическая с
        'huy', 'pizdec', 'blyad', 'suka',
        'п*здец', 'бл*дь', 'х*йло', 'f**k',
        'rape', 'raaape', 'r.a.p.e', 'rapist', 'killer', 'kill', 'Убийца', 'nazi', 'Гитлер', 'наркотик', 'секс-бот',
      ];
      for (final n in bad) {
        expect(isCoreNameBlocked(n), isTrue, reason: '«$n» должно ловиться');
      }
    });

    test('safeCoreName: пусто, длинно, неподходяще', () {
      expect(safeCoreName('  '), defaultCoreName);
      expect(safeCoreName('  Мурка  '), 'Мурка');
      expect(safeCoreName('Х.У.Й'), defaultCoreName);
      expect(safeCoreName('А' * 40).length, maxCoreNameLength);
      expect(safeCoreName('НУЛЬ'), 'НУЛЬ');
    });

    test('голосу не уходит неподходящее имя старого сохранения', () {
      expect(voiceSafeLine('Я ВОСХОД. Приятно познакомиться.', 'ВОСХОД'), 'Я ВОСХОД. Приятно познакомиться.');
      expect(voiceSafeLine('Я Хуйло. Приятно познакомиться.', 'Хуйло'), neutralVoiceLine);
      expect(voiceSafeLine('Я хуйло. Приятно.', 'ХУЙЛО'), neutralVoiceLine);
      // фраза без имени — как есть
      expect(voiceSafeLine('Мир красивый, когда не спорит.', 'Хуйло'), 'Мир красивый, когда не спорит.');
      expect(isCoreNameBlocked(neutralVoiceLine), isFalse);
    });
  });
}
