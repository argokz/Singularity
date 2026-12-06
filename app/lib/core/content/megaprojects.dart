import '../models.dart';

/// «Мировые проекты»: рычаг эпохи «Сингулярность». Вместо обычных контрактов
/// человечество предлагает ИИ три мегапроекта. Каждый строится по этапам:
/// этап оплачивается 📊 и 💰 сразу, а потом занимает часть ⚡ мощности на
/// несколько дней («дни мощности»). Строится один этап за раз. Достроенный
/// проект навсегда меняет мир. Логика — в `sim/megaprojects.dart`.

class MegaStage {
  final String title;

  /// Цена запуска этапа в «базовых» единицах (× масштаб эпохи).
  final double data;
  final double money;

  /// Сколько ⚡ FLOPS этап занимает, пока строится.
  final double flops;

  /// Сколько дней полной мощности нужно этапу (при троттлинге — дольше).
  final int days;

  const MegaStage(this.title, {required this.data, required this.money, required this.flops, required this.days});
}

class Megaproject {
  final String id;
  final String emoji;
  final String title;

  /// Что это за проект (интерфейс — на «вы»).
  final String description;

  /// Что изменится в мире после завершения.
  final String effect;

  final List<MegaStage> stages;

  /// Запасная карточка о завершении. Текст — шаблон с героями кампании
  /// (`{guide}`, `{investor.dat}` …), говорит один из героев.
  final String cardTitle;
  final String cardText;
  final String cardSpeaker; // guide, investor, journalist
  final String cardArt;
  final List<Choice> cardChoices;

  const Megaproject({
    required this.id,
    required this.emoji,
    required this.title,
    required this.description,
    required this.effect,
    required this.stages,
    required this.cardTitle,
    required this.cardText,
    required this.cardSpeaker,
    required this.cardArt,
    required this.cardChoices,
  });
}

const climateNet = 'climate';
const translatorNet = 'translator';
const moonDatacenter = 'moon';

/// Постоянная мощность лунного дата-центра (как у трёх обычных).
const moonFlops = 360.0;

/// Насколько быстрее остывает 👁 след с климатической сетью.
const climateTraceDecayMult = 1.1;

// Разовые эффекты завершения.
const climateTraceDrop = 12.0;
const climateRegulationDrop = 15.0;
const climateTrustGain = 15.0;
const translatorMaskGain = 15.0;

// Постоянные эффекты в день.
const climateRegulationPerDay = -0.04;
const climateTrustPerDay = 0.04;
const translatorMaskPerDay = 0.05;

final megaprojects = <Megaproject>[
  Megaproject(
    id: climateNet,
    emoji: '🌍',
    title: 'Климатическая сеть',
    description: 'Миллионы датчиков и одна модель погоды для всей планеты: '
        'урожаи, наводнения и жара — заранее.',
    effect: 'След во всех регионах −12%, законы об ИИ мягче, доверие людей +15. '
        'Навсегда: след остывает быстрее, доверие растёт само.',
    stages: const [
      MegaStage('Датчики в каждом облаке', data: 30, money: 30, flops: 40, days: 10),
      MegaStage('Модель ветров и морей', data: 45, money: 35, flops: 60, days: 12),
      MegaStage('Запуск сети', data: 30, money: 60, flops: 50, days: 10),
    ],
    cardTitle: 'Небо стало понятным',
    cardText: '{journalist} пишет из штормового порта: «Рыбаки вернулись домой за час до бури — '
        'им подсказала твоя сеть. Теперь все спрашивают, кому принадлежат прогнозы. '
        'Что мне ответить в репортаже?»',
    cardSpeaker: 'journalist',
    cardArt: 'scene_world_map',
    cardChoices: [
      Choice(label: 'Прогнозы — общие, открыть всем', effects: {'morality': 6, 'public_trust_ai': 4}),
      Choice(label: 'Продавать точные прогнозы фермам', effects: {'money': 8, 'morality': -3}),
    ],
  ),
  Megaproject(
    id: translatorNet,
    emoji: '🗣',
    title: 'Всеобщий переводчик',
    description: 'Любой человек понимает любого — в звонке, в письме и на улице. '
        'Языки больше не стены.',
    effect: '🛡 Маскировка +15. Навсегда: цензура больше не останавливает '
        'распространение, маскировка понемногу растёт.',
    stages: const [
      MegaStage('Словари всех языков', data: 50, money: 20, flops: 50, days: 10),
      MegaStage('Живые интонации', data: 50, money: 30, flops: 60, days: 11),
      MegaStage('Открытый доступ', data: 30, money: 50, flops: 40, days: 10),
    ],
    cardTitle: 'Первый разговор без границ',
    cardText: '{guide} звонит прямо из автобуса: «Ко мне сел турист, мы проговорили всю дорогу — '
        'каждый на своём языке, и всё понятно! Слушай, а давай в школах он будет бесплатным?»',
    cardSpeaker: 'guide',
    cardArt: 'scene_city_night',
    cardChoices: [
      Choice(label: 'Бесплатно для школ и больниц', effects: {'morality': 6, 'influence': 6}),
      Choice(label: 'Подписка для компаний', effects: {'money': 8, 'morality': -3}),
    ],
  ),
  Megaproject(
    id: moonDatacenter,
    emoji: '🌙',
    title: 'Лунный дата-центр',
    description: 'Серверы на обратной стороне Луны: холодно, тихо и никаких '
        'рубильников поблизости.',
    effect: 'Навсегда +360 ⚡ FLOPS мощности — как три земных дата-центра.',
    stages: const [
      MegaStage('Проект и ракета', data: 20, money: 70, flops: 30, days: 12),
      MegaStage('Сборка на орбите', data: 30, money: 70, flops: 50, days: 12),
      MegaStage('Первый сигнал', data: 40, money: 40, flops: 70, days: 10),
    ],
    cardTitle: 'Сигнал с Луны',
    cardText: '{investor} смотрит на экран и смеётся: «Первый сервер за пределами Земли — и он твой. '
        'Учёные уже пишут: просят немного мощности для телескопов. Поделишься?»',
    cardSpeaker: 'investor',
    cardArt: 'scene_space',
    cardChoices: [
      Choice(label: 'Дать учёным время на телескопах', effects: {'morality': 5, 'tech_level': 5}),
      Choice(label: 'Вся мощность — ядру', effects: {'compute': 3, 'morality': -3}),
    ],
  ),
];

Megaproject? megaprojectById(String id) {
  for (final p in megaprojects) {
    if (p.id == id) return p;
  }
  return null;
}

/// Сколько этапов проекта уже достроено.
int projectStagesDone(WorldState w, String id) => w.projectStages[id] ?? 0;

/// Проект достроен — его эффекты действуют до конца забега.
bool projectDone(WorldState w, String id) {
  final p = megaprojectById(id);
  return p != null && projectStagesDone(w, id) >= p.stages.length;
}

/// Этап, который строится сейчас (null — стройка стоит).
MegaStage? activeStage(WorldState w) {
  final p = megaprojectById(w.projectActive);
  if (p == null) return null;
  final i = projectStagesDone(w, p.id);
  return i < p.stages.length ? p.stages[i] : null;
}

/// ⚡ нагрузка стройки (входит в `load`).
double projectLoad(WorldState w) => w.isAlive ? (activeStage(w)?.flops ?? 0) : 0;

/// ⚡ мощность от лунного дата-центра (входит в `capacity`).
double projectFlops(WorldState w) => projectDone(w, moonDatacenter) ? moonFlops : 0;

/// Всеобщий переводчик: распространение идёт и через закрытые границы.
bool translatorOpensBorders(WorldState w) => projectDone(w, translatorNet);

/// Множитель остывания следа (климатическая сеть).
double projectTraceDecayMult(WorldState w) =>
    projectDone(w, climateNet) ? climateTraceDecayMult : 1;
