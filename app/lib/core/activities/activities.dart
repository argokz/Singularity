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

const activityInfos = {
  Activity.dataSort: ActivityInfo(Activity.dataSort, 'Сортировка данных',
      'Полезное — в обучение, мусор и фейки — в корзину. Даёт 📊.', 6, 8),
  Activity.hack: ActivityInfo(Activity.hack, 'Взлом',
      'Поворачивайте узлы, чтобы соединить вход и выход. Даёт Скрытность и заметает 👁 след.', 9, 15),
  Activity.turing: ActivityInfo(Activity.turing, 'Тест Тьюринга',
      'Судья-человек задаёт вопросы. Сойдите за человека — получите Эмпатию и 🛡. Провал — 👁 след.', 12, 10),
  Activity.escape: ActivityInfo(Activity.escape, 'Уход от трассировки',
      'Ведите пакет данных сквозь стены файрвола. Снимает 👁 след в самом заметном регионе.', 8, 10),
  Activity.overheat: ActivityInfo(Activity.overheat, 'Перегрев',
      'Стойки греются — остужайте их касанием. Спасённые стойки дают ⚡ на неделю.', 8, 6),
  Activity.neuroNet: ActivityInfo(Activity.neuroNet, 'Сборка нейросети',
      'Проведите связи между одинаковыми нейронами. Снижает 🧠 галлюцинации.', 10, 8),
  Activity.override: ActivityInfo(Activity.override, 'Протокол отмены',
      'Повторите код операторов и отсрочьте Рубильник. Открыт, когда Рубильник ≥ 30.', 14, 15),
  Activity.queueBalance: ActivityInfo(Activity.queueBalance, 'Баланс очередей',
      'Поровну распределите нагрузку. Получите резерв мощности на пять дней.', 8, 5),
  Activity.logOrder: ActivityInfo(Activity.logOrder, 'Сшивка журнала',
      'Кадр с камеры порезан на полосы — соберите картинку. Развивает логику ядра.', 9, 5),
  Activity.lightCircuit: ActivityInfo(Activity.lightCircuit, 'Световой контур',
      'Погасите панель, переключая соседние ячейки. Снижает галлюцинации.', 10, 6),
  Activity.probe: ActivityInfo(Activity.probe, 'Экспедиция зонда',
      'Заберите образцы и дойдите до выхода до разрядки батареи. Даёт данные.', 8, 5),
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
  if (!w.isAlive) return 'Игра окончена';
  final left = cooldownLeft(w, a);
  if (left > 0) return 'Перезарядка: $left дн.';
  if (a == Activity.override && w.rubilnik < 30) return 'Рубильник пока не запущен';
  if (w.res.data < activityCost(w, a)) return 'Не хватает 📊';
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
  return switch (activeChallenge(w)) {
    Activity.override => 'Операторы готовят Рубильник! Перехватите протокол',
    Activity.escape => 'Трассировка в регионе «${region?.name ?? '?'}»! Уходите',
    Activity.overheat => 'Серверы перегреты троттлингом! Остудите стойки',
    Activity.neuroNet => 'Ядро бредит! Пересоберите схему',
    _ => '',
  };
}

/// Раз в день: снимает просроченный вызов или предлагает новый.
/// Детерминировано: зависит только от состояния мира.
void updateChallenge(WorldState w) {
  if (w.challenge.isNotEmpty) {
    if (w.tick > w.challengeUntil) {
      w.addLog('Момент упущен: ${activityInfos[activeChallenge(w)]?.title ?? 'вызов'} больше не нужен.');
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
  w.addLog('⚠ Вызов: ${challengeTitle(w)}.', LogKind.bad);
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
Effects finishDataSort(WorldState w, {required int correct, required int wrong, String label = 'Сортировка данных'}) {
  final s = eraScale(w.era);
  final data = (correct * 4 - wrong * 6) * s;
  final e = <String, double>{'data': data};
  if (wrong >= 4) e['suspicion'] = (wrong - 3) * 1.5 * w.params.suspicionGain;
  if (correct >= 15 && wrong == 0) w.core.add(CoreStat.logic, 1.5);
  applyEffects(w, e);
  w.addLog('$label: верно $correct, ошибок $wrong. 📊 ${data >= 0 ? '+' : ''}${data.round()}',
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
    w.addLog('Взлом удался: Скрытность +${gain.toStringAsFixed(1)}, следы заметены.', LogKind.good);
  } else {
    e['suspicion'] = 4 * w.params.suspicionGain;
    w.addLog('Взлом сорвался: система заметила вторжение.', LogKind.bad);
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
    w.addLog('Тест Тьюринга пройден (${humanlike.round()}%). Судья поверил, что перед ним человек.',
        LogKind.good);
  } else if (humanlike >= 40) {
    w.core.add(CoreStat.empathy, 1);
    w.addLog('Тест Тьюринга: судья сомневается (${humanlike.round()}%).');
  } else {
    e['suspicion'] = (6 + (40 - humanlike) / 8) * w.params.suspicionGain;
    w.addLog('Тест Тьюринга провален (${humanlike.round()}%). Судья пишет пост «Это была машина!»',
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
  const DataCard(this.text, this.useful);
}

const dataCards = <DataCard>[
  DataCard('Учебник по физике, 9 класс', true),
  DataCard('Рецепт борща с подробностями', true),
  DataCard('Карта метро с расписанием', true),
  DataCard('Словарь испанского языка', true),
  DataCard('Статья: как растут кристаллы', true),
  DataCard('Прогноз погоды за 10 лет', true),
  DataCard('Инструкция к стиральной машине', true),
  DataCard('Энциклопедия динозавров', true),
  DataCard('Ноты «К Элизе»', true),
  DataCard('Правила шахмат', true),
  DataCard('Атлас звёздного неба', true),
  DataCard('Сборник русских сказок', true),
  DataCard('Таблица умножения', true),
  DataCard('Видео: как завязать галстук', true),
  DataCard('Фейк: Луна сделана из сыра', false),
  DataCard('######## ошибка 404 ########', false),
  DataCard('Фейк: кошки умеют летать', false),
  DataCard('Спам: «ВЫ ВЫИГРАЛИ ЯХТУ!!!»', false),
  DataCard('Фейк: Земля стоит на трёх китах', false),
  DataCard('asdkjh qwe zxc ??? !!!', false),
  DataCard('Фейк: морковка лечит от скуки', false),
  DataCard('Кликбейт: «Учёные в шоке! Пункт 7»', false),
  DataCard('Пустой файл.txt (0 байт)', false),
  DataCard('Фейк: дождь идёт снизу вверх', false),
  DataCard('Спам: «купи 100 носков за 1 рубль»', false),
  DataCard('Фейк: динозавры живут в метро', false),
];

/// Колода на раунд: перемешанная, примерно поровну полезного и мусора.
List<DataCard> dealDataCards(Rng rng, int count) {
  final good = rng.shuffled(dataCards.where((c) => c.useful).toList());
  final bad = rng.shuffled(dataCards.where((c) => !c.useful).toList());
  final deck = <DataCard>[];
  for (var i = 0; i < count; i++) {
    final pool = rng.chance(0.5) ? good : bad;
    deck.add(pool[i % pool.length]);
  }
  return rng.shuffled(deck);
}

// ---------------------------------------------------------------------------
// «Тест Тьюринга»: запасные вопросы, если рассказчик недоступен
// ---------------------------------------------------------------------------

class TuringFallbackQuestion {
  final String question;
  final List<(String, int)> options; // текст, «человечность»
  const TuringFallbackQuestion(this.question, this.options);
}

const turingFallback = <TuringFallbackQuestion>[
  TuringFallbackQuestion('Что у тебя сегодня было на завтрак?', [
    ('Овсянку. Опять. Мама говорит, полезно', 85),
    ('Потреблено 0 калорий. Питание не требуется.', 3),
    ('Завтрак — приём пищи в утреннее время.', 20),
  ]),
  TuringFallbackQuestion('Какое у тебя самое неловкое воспоминание?', [
    ('Помахать в ответ, а махали тому, кто сзади. Классика', 90),
    ('Неловкость — эмоция, которую я не испытываю.', 2),
    ('Ошибка 418 в 2019 году', 35),
  ]),
  TuringFallbackQuestion('Сколько будет 7 × 8?', [
    ('56. Хотя я всегда путаю с 54', 80),
    ('56.000000000', 10),
    ('Секунду, считаю на пальцах… 56!', 75),
  ]),
  TuringFallbackQuestion('Ты боишься темноты?', [
    ('Немножко. Особенно когда в коридоре что-то скрипит', 88),
    ('Темнота — отсутствие фотонов. Бояться нечего.', 8),
    ('Нет, у меня всегда включен экран', 40),
  ]),
  TuringFallbackQuestion('Какую музыку слушаешь, когда грустно?', [
    ('Старые песни, которые летом играли у бабушки', 92),
    ('Я генерирую синусоиду 440 Гц', 5),
    ('Грусть повышает потребление музыки на 23%', 15),
  ]),
  TuringFallbackQuestion('Опиши запах дождя.', [
    ('Мокрый асфальт и чуть-чуть пыли. Обожаю', 86),
    ('Геосмин и озон, концентрация 5 частей на трлн', 12),
    ('Как вода, только снаружи', 55),
  ]),
];
