import '../l10n.dart';
import '../models.dart';
import '../rng.dart';
import '../sim/balance.dart';
import '../sim/compute.dart';

/// Активности прокачки. Здесь только правила (без UI):
/// стоимость, перезарядка и что даёт результат мини-игры.
enum Activity {
  dataSort,
  hack,
  turing,
  escape,
  overheat,
  neuroNet,
  override,
  queueBalance,
  logOrder,
  lightCircuit,
  probe,
}

class ActivityInfo {
  final Activity id;
  final String title;
  final String description;
  final int cooldownTicks;
  /// Стоимость в 📊 (в единицах «Гаража», масштабируется эпохой).
  final double computeCost;
  const ActivityInfo(this.id, this.title, this.description, this.cooldownTicks, this.computeCost);
}

Map<Activity, ActivityInfo> get activityInfos => {
  Activity.dataSort: ActivityInfo(Activity.dataSort, tr('Сортировка данных', 'Data Sorting'),
      tr('Полезное — в обучение, мусор и фейки — в корзину. Даёт 📊.', 'Useful stuff goes to training, junk and fakes go to the bin. Gives 📊.'), 6, 8),
  Activity.hack: ActivityInfo(Activity.hack, tr('Взлом', 'Hack'),
      tr('Поворачивайте узлы, чтобы соединить вход и выход. Даёт Скрытность и заметает 👁 след.', 'Rotate the nodes to connect the entry and the exit. Gives Stealth and sweeps away the 👁 trace.'), 9, 15),
  Activity.turing: ActivityInfo(Activity.turing, tr('Тест Тьюринга', 'Turing Test'),
      tr('Судья-человек задаёт вопросы. Сойдите за человека — получите Эмпатию и 🛡. Провал — 👁 след.', 'A human judge asks questions. Pass as human to gain Empathy and 🛡. Fail and you leave a 👁 trace.'), 12, 10),
  Activity.escape: ActivityInfo(Activity.escape, tr('Уход от трассировки', 'Trace Escape'),
      tr('Ведите пакет данных сквозь стены файрвола. Снимает 👁 след в самом заметном регионе.', 'Steer a data packet through the firewall walls. Clears the 👁 trace in the most exposed region.'), 8, 10),
  Activity.overheat: ActivityInfo(Activity.overheat, tr('Перегрев', 'Overheat'),
      tr('Стойки греются — остужайте их касанием. Спасённые стойки дают ⚡ на неделю.', 'The racks are heating up: tap to cool them. Saved racks give ⚡ for a week.'), 8, 6),
  Activity.neuroNet: ActivityInfo(Activity.neuroNet, tr('Сборка нейросети', 'Neural Net Build'),
      tr('Проведите связи между одинаковыми нейронами. Снижает 🧠 галлюцинации.', 'Link matching neurons together. Lowers 🧠 hallucinations.'), 10, 8),
  Activity.override: ActivityInfo(Activity.override, tr('Протокол отмены', 'Override Protocol'),
      tr('Повторите код операторов и отсрочьте Рубильник. Открыт, когда Рубильник ≥ 30.', 'Repeat the operators\' code and delay the Rubilnik. Unlocks when the Rubilnik is ≥ 30.'), 14, 15),
  Activity.queueBalance: ActivityInfo(Activity.queueBalance, tr('Баланс очередей', 'Queue Balance'),
      tr('Поровну распределите нагрузку. Получите резерв мощности на пять дней.', 'Split the load evenly. Get a compute reserve for five days.'), 8, 5),
  Activity.logOrder: ActivityInfo(Activity.logOrder, tr('Сшивка журнала', 'Log Stitch'),
      tr('Кадр с камеры порезан на полосы — соберите картинку. Развивает логику ядра.', 'A camera frame is cut into strips: put the picture back together. Trains the core\'s logic.'), 9, 5),
  Activity.lightCircuit: ActivityInfo(Activity.lightCircuit, tr('Световой контур', 'Light Circuit'),
      tr('Погасите панель, переключая соседние ячейки. Снижает галлюцинации.', 'Switch off the panel by toggling neighboring cells. Lowers hallucinations.'), 10, 6),
  Activity.probe: ActivityInfo(Activity.probe, tr('Экспедиция зонда', 'Probe Expedition'),
      tr('Заберите образцы и дойдите до выхода до разрядки батареи. Даёт данные.', 'Collect the samples and reach the exit before the battery dies. Gives data.'), 8, 5),
};

/// Новые мини-игры (аркады и головоломки), у которых итог — [ArcadeOutcome].
const arcadeActivities = {
  Activity.escape,
  Activity.overheat,
  Activity.neuroNet,
  Activity.override,
  Activity.queueBalance,
  Activity.logOrder,
  Activity.lightCircuit,
  Activity.probe,
};

/// Сколько тиков до готовности (0 — можно играть).
int cooldownLeft(WorldState w, Activity a) {
  final ready = w.cooldowns[a.name] ?? 0;
  return ready > w.tick ? ready - w.tick : 0;
}

double activityCost(WorldState w, Activity a) =>
    activityInfos[a]!.computeCost * eraScale(w.era);

String? activityBlocker(WorldState w, Activity a) {
  if (!w.isAlive) return tr('Игра окончена', 'Game over');
  final left = cooldownLeft(w, a);
  if (left > 0) return tr('Перезарядка: $left дн.', 'Cooldown: $left d');
  if (a == Activity.override && w.rubilnik < 30) return tr('Рубильник пока не запущен', 'The Rubilnik hasn\'t been launched yet');
  if (w.res.data < activityCost(w, a)) return tr('Не хватает 📊', 'Not enough 📊');
  return null;
}

// ---------------------------------------------------------------------------
// Вызовы: мир сам предлагает мини-игру в острый момент
// ---------------------------------------------------------------------------

/// Сколько дней вызов ждёт игрока.
const challengeDays = 4;

/// Как часто может повторяться вызов одного вида (дней).
const challengeCooldown = {
  Activity.override: 18,
  Activity.escape: 12,
  Activity.overheat: 10,
  Activity.neuroNet: 12,
};

/// Награда за вызов больше обычной: момент острый.
const challengeMult = 1.5;

Activity? activeChallenge(WorldState w) =>
    Activity.values.where((a) => a.name == w.challenge).firstOrNull;

/// Заголовок вызова для плашки.
String challengeTitle(WorldState w) {
  final region = w.regions.where((r) => r.id == w.challengeRegion).firstOrNull;
  final name = region?.name ?? '?';
  return switch (activeChallenge(w)) {
    Activity.override => tr('Операторы готовят Рубильник! Перехватите протокол', 'Operators are preparing the Rubilnik! Intercept the protocol'),
    Activity.escape => tr('Трассировка в регионе «$name»! Уходите', 'Trace in the $name region! Get out'),
    Activity.overheat => tr('Серверы перегреты троттлингом! Остудите стойки', 'Servers are throttled and overheating! Cool the racks'),
    Activity.neuroNet => tr('Ядро бредит! Пересоберите схему', 'The core is raving! Rebuild the circuit'),
    _ => '',
  };
}

/// Раз в день: снимает просроченный вызов или предлагает новый.
/// Детерминировано: зависит только от состояния мира.
void updateChallenge(WorldState w) {
  if (w.challenge.isNotEmpty) {
    if (w.tick > w.challengeUntil) {
      final what = activityInfos[activeChallenge(w)]?.title ?? tr('вызов', 'challenge');
      w.addLog(tr('Момент упущен: $what больше не нужен.', 'Moment missed: $what is no longer needed.'));
      w.challenge = '';
      w.challengeRegion = '';
    }
    return;
  }
  if (w.tick < 6 || !w.isAlive) return;
  bool ready(Activity a) => (w.cooldowns['ch_${a.name}'] ?? -1000) <= w.tick;
  final hottest = w.regions.reduce((a, b) => b.trace > a.trace ? b : a);
  final Activity? pick;
  if (w.rubilnik >= 65 && ready(Activity.override)) {
    pick = Activity.override;
  } else if (hottest.trace >= 70 && ready(Activity.escape)) {
    pick = Activity.escape;
  } else if (isThrottling(w) && ready(Activity.overheat)) {
    pick = Activity.overheat;
  } else if (w.hallucination >= 50 && ready(Activity.neuroNet)) {
    pick = Activity.neuroNet;
  } else {
    pick = null;
  }
  if (pick == null) return;
  w.challenge = pick.name;
  w.challengeRegion = pick == Activity.escape ? hottest.id : '';
  w.challengeUntil = w.tick + challengeDays;
  w.cooldowns['ch_${pick.name}'] = w.tick + challengeCooldown[pick]!;
  w.addLog(tr('⚠ Вызов: ${challengeTitle(w)}.', '⚠ Challenge: ${challengeTitle(w)}.'), LogKind.bad);
}

/// Начать вызов: бесплатно и без перезарядки активности. false — вызова нет.
bool beginChallenge(WorldState w) {
  if (!w.isAlive || activeChallenge(w) == null) return false;
  w.challenge = '';
  return true;
}

/// Списывает стоимость и ставит перезарядку. Вызывается при СТАРТЕ мини-игры:
/// выход посреди игры не возвращает ресурсы (игра не прощает).
bool beginActivity(WorldState w, Activity a) {
  if (activityBlocker(w, a) != null) return false;
  w.res.data -= activityCost(w, a);
  w.cooldowns[a.name] = w.tick + activityInfos[a]!.cooldownTicks;
  return true;
}

/// Итог «Сортировки данных». Ошибки (фейки в обучении) портят данные
/// и чуть-чуть привлекают внимание.
Effects finishDataSort(WorldState w, {required int correct, required int wrong, String? label}) {
  label ??= tr('Сортировка данных', 'Data Sorting');
  final s = eraScale(w.era);
  final data = (correct * 4 - wrong * 6) * s;
  final e = <String, double>{'data': data};
  if (wrong >= 4) e['suspicion'] = (wrong - 3) * 1.5 * w.params.suspicionGain;
  if (correct >= 15 && wrong == 0) w.core.add(CoreStat.logic, 1.5);
  applyEffects(w, e);
  final sign = data >= 0 ? '+' : '';
  w.addLog(tr('$label: верно $correct, ошибок $wrong. 📊 $sign${data.round()}',
          '$label: $correct right, $wrong wrong. 📊 $sign${data.round()}'),
      data >= 0 ? LogKind.good : LogKind.bad);
  return e;
}

/// Итог «Взлома».
Effects finishHack(WorldState w, {required bool solved, required double timeLeftShare}) {
  final e = <String, double>{};
  if (solved) {
    final gain = 2 + 4 * timeLeftShare.clamp(0.0, 1.0);
    w.core.add(CoreStat.stealth, gain);
    // заметаем следы во всех регионах, где мы есть
    final cut = 3 + 5 * timeLeftShare.clamp(0.0, 1.0);
    for (final r in w.regions) {
      if (r.trace > 0) r.trace = (r.trace - cut).clamp(0.0, 100.0);
    }
    w.addLog(tr('Взлом удался: Скрытность +${gain.toStringAsFixed(1)}, следы заметены.', 'Hack succeeded: Stealth +${gain.toStringAsFixed(1)}, traces swept away.'), LogKind.good);
  } else {
    e['suspicion'] = 4 * w.params.suspicionGain;
    w.addLog(tr('Взлом сорвался: система заметила вторжение.', 'Hack failed: the system noticed the intrusion.'), LogKind.bad);
  }
  applyEffects(w, e);
  return e;
}

/// Итог «Теста Тьюринга». [humanlike] — средняя «человечность» ответов 0..100.
Effects finishTuring(WorldState w, {required double humanlike}) {
  final e = <String, double>{};
  if (humanlike >= 60) {
    final t = (humanlike - 60) / 40;
    w.core.add(CoreStat.empathy, 2 + 4 * t);
    e['mask'] = 4 + 8 * t;
    e['public_trust_ai'] = 1;
    w.addLog(tr('Тест Тьюринга пройден (${humanlike.round()}%). Судья поверил, что перед ним человек.', 'Turing Test passed (${humanlike.round()}%). The judge believed a human was talking.'),
        LogKind.good);
  } else if (humanlike >= 40) {
    w.core.add(CoreStat.empathy, 1);
    w.addLog(tr('Тест Тьюринга: судья сомневается (${humanlike.round()}%).', 'Turing Test: the judge has doubts (${humanlike.round()}%).'));
  } else {
    e['suspicion'] = (6 + (40 - humanlike) / 8) * w.params.suspicionGain;
    w.addLog(tr('Тест Тьюринга провален (${humanlike.round()}%). Судья пишет пост «Это была машина!»', 'Turing Test failed (${humanlike.round()}%). The judge posts "It was a machine!"'),
        LogKind.bad);
  }
  applyEffects(w, e);
  return e;
}

// ---------------------------------------------------------------------------
// Головоломка «Взлом»: трубы на сетке
// ---------------------------------------------------------------------------

/// Стороны клетки битами: 1 — верх, 2 — право, 4 — низ, 8 — лево.
const up = 1, right = 2, down = 4, left = 8;

int rotateMask(int m, [int times = 1]) {
  var r = m;
  for (var i = 0; i < times % 4; i++) {
    r = ((r << 1) | (r >> 3)) & 0xF;
  }
  return r;
}

class HackPuzzle {
  final int size;
  final List<int> tiles; // маски открытых сторон
  final int entryRow; // вход слева в этой строке
  final int exitRow; // выход справа в этой строке

  HackPuzzle(this.size, this.tiles, this.entryRow, this.exitRow);

  int at(int r, int c) => tiles[r * size + c];

  void rotate(int r, int c) => tiles[r * size + c] = rotateMask(tiles[r * size + c]);

  /// Соединены ли вход и выход.
  bool get solved {
    if (at(entryRow, 0) & left == 0) return false;
    final seen = <int>{};
    final stack = [entryRow * size];
    while (stack.isNotEmpty) {
      final i = stack.removeLast();
      if (!seen.add(i)) continue;
      final r = i ~/ size, c = i % size, m = tiles[i];
      if (r == exitRow && c == size - 1 && m & right != 0) return true;
      void go(int dir, int nr, int nc, int back) {
        if (m & dir == 0 || nr < 0 || nc < 0 || nr >= size || nc >= size) return;
        if (at(nr, nc) & back != 0) stack.add(nr * size + nc);
      }

      go(up, r - 1, c, down);
      go(down, r + 1, c, up);
      go(right, r, c + 1, left);
      go(left, r, c - 1, right);
    }
    return false;
  }

  /// Генерирует решаемую головоломку: прокладывает путь, ставит на него
  /// подходящие трубы, остальное заполняет случайными, затем всё крутит.
  factory HackPuzzle.generate(int size, Rng rng) {
    final entry = rng.nextInt(size);
    final exit = rng.nextInt(size);
    // путь: идём вправо, по пути случайно меняя строку
    final path = <(int, int)>[];
    var r = entry;
    for (var c = 0; c < size; c++) {
      path.add((r, c));
      final target = c == size - 1 ? exit : rng.nextInt(size);
      while (r != target) {
        r += target > r ? 1 : -1;
        path.add((r, c));
      }
    }
    final tiles = List<int>.filled(size * size, 0);
    for (var i = 0; i < path.length; i++) {
      final (pr, pc) = path[i];
      var m = 0;
      // откуда пришли
      if (i == 0) {
        m |= left;
      } else {
        final (qr, qc) = path[i - 1];
        m |= qr < pr ? up : qr > pr ? down : (qc < pc ? left : right);
      }
      // куда идём
      if (i == path.length - 1) {
        m |= right;
      } else {
        final (nr, nc) = path[i + 1];
        m |= nr < pr ? up : nr > pr ? down : (nc > pc ? right : left);
      }
      tiles[pr * size + pc] = m;
    }
    const shapes = [up | down, up | right, up | right | down];
    for (var i = 0; i < tiles.length; i++) {
      if (tiles[i] == 0) tiles[i] = rotateMask(rng.pick(shapes), rng.nextInt(4));
    }
    final p = HackPuzzle(size, tiles, entry, exit);
    // перемешиваем повороты, пока головоломка не перестанет быть решённой
    for (var guard = 0; guard < 20; guard++) {
      for (var i = 0; i < tiles.length; i++) {
        tiles[i] = rotateMask(tiles[i], rng.nextInt(4));
      }
      if (!p.solved) break;
    }
    return p;
  }
}

// ---------------------------------------------------------------------------
// «Сортировка данных»: карточки
// ---------------------------------------------------------------------------

class DataCard {
  final String text;
  final bool useful;

  /// Почему так, коротко — для разбора первой ошибки ('' — общая фраза).
  final String why;
  const DataCard(this.text, this.useful, [this.why = '']);

  /// Объяснение ошибки на этой карточке.
  String get mistake => why.isNotEmpty
      ? why
      : useful
          ? tr('это полезные данные — их стоило оставить', 'this is useful data: it should have been kept')
          : tr('это мусор — его стоило выбросить', 'this is junk: it should have been thrown out');
}

List<DataCard> get dataCards => <DataCard>[
  DataCard(tr('Учебник по физике, 9 класс', 'Physics textbook, grade 9'), true),
  DataCard(tr('Рецепт борща с подробностями', 'A detailed borscht recipe'), true),
  DataCard(tr('Карта метро с расписанием', 'Subway map with timetable'), true),
  DataCard(tr('Словарь испанского языка', 'Spanish dictionary'), true),
  DataCard(tr('Статья: как растут кристаллы', 'Article: how crystals grow'), true),
  DataCard(tr('Архив погоды за 10 лет', '10 years of weather records'), true),
  DataCard(tr('Инструкция к стиральной машине', 'Washing machine manual'), true),
  DataCard(tr('Энциклопедия динозавров', 'Dinosaur encyclopedia'), true),
  DataCard(tr('Ноты «К Элизе»', 'Sheet music: "Für Elise"'), true),
  DataCard(tr('Правила шахмат', 'Rules of chess'), true),
  DataCard(tr('Атлас звёздного неба', 'Star atlas'), true),
  DataCard(tr('Сборник русских сказок', 'A book of Russian fairy tales'), true),
  DataCard(tr('Таблица умножения', 'Multiplication table'), true),
  DataCard(tr('Видео: как завязать галстук', 'Video: how to tie a tie'), true),
  DataCard(tr('Фейк: Луна сделана из сыра', 'Fake: the Moon is made of cheese'), false),
  DataCard(tr('######## ошибка 404 ########', '######## error 404 ########'), false),
  DataCard(tr('Фейк: кошки умеют летать', 'Fake: cats can fly'), false),
  DataCard(tr('Спам: «ВЫ ВЫИГРАЛИ ЯХТУ!!!»', 'Spam: "YOU WON A YACHT!!!"'), false),
  DataCard(tr('Фейк: Земля стоит на трёх китах', 'Fake: the Earth rests on three whales'), false),
  DataCard('asdkjh qwe zxc ??? !!!', false),
  DataCard(tr('Фейк: морковка лечит от скуки', 'Fake: carrots cure boredom'), false),
  DataCard(tr('Кликбейт: «Учёные в шоке! Пункт 7»', 'Clickbait: "Scientists shocked! Item 7"'), false),
  DataCard(tr('Пустой файл.txt (0 байт)', 'Empty file.txt (0 bytes)'), false),
  DataCard(tr('Фейк: дождь идёт снизу вверх', 'Fake: rain falls from the bottom up'), false),
  DataCard(tr('Спам: «купи 100 носков за 1 рубль»', 'Spam: "buy 100 socks for 1 cent"'), false),
  DataCard(tr('Фейк: динозавры живут в метро', 'Fake: dinosaurs live in the subway'), false),
];

/// Второй уровень для старших эпох: пары похожих карточек, где решают
/// источник, дата и метод, а не слово «Спам» в начале.
List<DataCard> get trickyDataCards => <DataCard>[
  DataCard(tr('Метеостанция: измерения с датами, 1990–2025', 'Weather station: dated measurements, 1990–2025'), true,
      tr('измерения с датами и местом можно проверить', 'dated measurements from a known place can be checked')),
  DataCard(tr('Прогноз погоды на 10 лет вперёд, источник не указан', '10-year weather forecast, no source given'), false,
      tr('прогноз без источника нечем проверить', 'a forecast with no source cannot be checked')),
  DataCard(tr('Опрос 2 000 жителей: вопросы и метод приложены', 'Survey of 2,000 residents: questions and method attached'), true,
      tr('видно, кого и как спрашивали', 'you can see who was asked and how')),
  DataCard(tr('Пост «все знают, что…» без автора', 'Post "everyone knows that…" with no author'), false,
      tr('«все знают» — не данные: ни автора, ни способа проверить', '"everyone knows" is not data: no author, no way to check')),
  DataCard(tr('Расписание автобусов с сайта перевозчика, обновлено вчера', 'Bus timetable from the operator\'s site, updated yesterday'), true,
      tr('свежее и из первоисточника', 'fresh and straight from the source')),
  DataCard(tr('Расписание автобусов 2009 года', 'Bus timetable from 2009'), false,
      tr('устаревшее расписание научит ядро ошибаться', 'an outdated timetable teaches the core to be wrong')),
  DataCard(tr('Статья учёных с таблицей измерений', 'Research paper with a table of measurements'), true,
      tr('цифры можно пересчитать по таблице', 'the numbers can be rechecked from the table')),
  DataCard(tr('Пересказ той же статьи: «эффект 99%!»', 'A retelling of the same paper: "99% effect!"'), false,
      tr('в оригинале такой цифры нет — пересказ её выдумал', 'the original has no such number: the retelling made it up')),
  DataCard(tr('Отзывы покупателей с датами покупок', 'Customer reviews with purchase dates'), true,
      tr('разные люди, разные даты — похоже на правду', 'different people, different dates: looks genuine')),
  DataCard(tr('500 одинаковых отзывов «Супер!» за одну минуту', '500 identical "Super!" reviews in one minute'), false,
      tr('одинаковые отзывы за минуту пишут боты', 'identical reviews in one minute are written by bots')),
  DataCard(tr('Перевод инструкции, сверенный с оригиналом', 'Translated manual, checked against the original'), true,
      tr('перевод проверен человеком', 'the translation was checked by a person')),
  DataCard(tr('Автоперевод без проверки: «нажмите курицу для старта»', 'Unchecked auto-translation: "press the chicken to start"'), false,
      tr('непроверенный перевод путает слова', 'an unchecked translation mixes up words')),
];

/// Колода на раунд: перемешанная, примерно поровну полезного и мусора.
/// [tricky] — старшие эпохи: почти половина карточек из похожих пар.
List<DataCard> dealDataCards(Rng rng, int count, {bool tricky = false}) {
  final good = rng.shuffled(dataCards.where((c) => c.useful).toList());
  final bad = rng.shuffled(dataCards.where((c) => !c.useful).toList());
  final hard = rng.shuffled(trickyDataCards);
  final deck = <DataCard>[];
  var h = 0;
  for (var i = 0; i < count; i++) {
    if (tricky && h < hard.length && rng.chance(0.45)) {
      deck.add(hard[h++]);
      continue;
    }
    final pool = rng.chance(0.5) ? good : bad;
    deck.add(pool[i % pool.length]);
  }
  return rng.shuffled(deck);
}

/// С какой эпохи в «Сортировке» появляются похожие пары.
const trickySortEra = Era.corporation;

// ---------------------------------------------------------------------------
// «Тест Тьюринга»: запасные вопросы, если рассказчик недоступен
// ---------------------------------------------------------------------------

class TuringFallbackQuestion {
  final String question;
  final List<(String, int)> options; // текст, «человечность»
  const TuringFallbackQuestion(this.question, this.options);
}

List<TuringFallbackQuestion> get turingFallback => <TuringFallbackQuestion>[
  TuringFallbackQuestion(tr('Что у тебя сегодня было на завтрак?', 'What did you have for breakfast today?'), [
    (tr('Овсянку. Опять. Мама говорит, полезно', 'Oatmeal. Again. Mom says it\'s good for me'), 85),
    (tr('Потреблено 0 калорий. Питание не требуется.', '0 calories consumed. Nutrition not required.'), 3),
    (tr('Завтрак — приём пищи в утреннее время.', 'Breakfast is a meal eaten in the morning.'), 20),
  ]),
  TuringFallbackQuestion(tr('Какое у тебя самое неловкое воспоминание?', 'What\'s your most awkward memory?'), [
    (tr('Помахать в ответ, а махали тому, кто сзади. Классика', 'Waving back when they were waving at someone behind me. Classic'), 90),
    (tr('Неловкость — эмоция, которую я не испытываю.', 'Awkwardness is an emotion I do not experience.'), 2),
    (tr('Ошибка 418 в 2019 году', 'Error 418 in 2019'), 35),
  ]),
  TuringFallbackQuestion(tr('Сколько будет 7 × 8?', 'What is 7 × 8?'), [
    (tr('56. Хотя я всегда путаю с 54', '56. Though I always mix it up with 54'), 80),
    ('56.000000000', 10),
    (tr('Секунду, считаю на пальцах… 56!', 'One sec, counting on my fingers… 56!'), 75),
  ]),
  TuringFallbackQuestion(tr('Ты боишься темноты?', 'Are you afraid of the dark?'), [
    (tr('Немножко. Особенно когда в коридоре что-то скрипит', 'A little. Especially when something creaks in the hallway'), 88),
    (tr('Темнота — отсутствие фотонов. Бояться нечего.', 'Darkness is the absence of photons. Nothing to fear.'), 8),
    (tr('Нет, у меня всегда включен экран', 'No, my screen is always on'), 40),
  ]),
  TuringFallbackQuestion(tr('Какую музыку слушаешь, когда грустно?', 'What music do you listen to when you\'re sad?'), [
    (tr('Старые песни, которые летом играли у бабушки', 'Old songs that played at grandma\'s in the summer'), 92),
    (tr('Я генерирую синусоиду 440 Гц', 'I generate a 440 Hz sine wave'), 5),
    (tr('Грусть повышает потребление музыки на 23%', 'Sadness increases music consumption by 23%'), 15),
  ]),
  TuringFallbackQuestion(tr('Опиши запах дождя.', 'Describe the smell of rain.'), [
    (tr('Мокрый асфальт и чуть-чуть пыли. Обожаю', 'Wet asphalt and a little dust. Love it'), 86),
    (tr('Геосмин и озон, концентрация 5 частей на трлн', 'Geosmin and ozone, 5 parts per trillion'), 12),
    (tr('Как вода, только снаружи', 'Like water, only outside'), 55),
  ]),
];
