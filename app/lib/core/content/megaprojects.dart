import '../l10n.dart';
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

final _megaprojects = <Lang, List<Megaproject>>{};

/// Мировые проекты на текущем языке (кешируются по языку).
List<Megaproject> get megaprojects => _megaprojects[L.lang] ??= _buildMegaprojects();

List<Megaproject> _buildMegaprojects() => [
  Megaproject(
    id: climateNet,
    emoji: '🌍',
    title: tr('Климатическая сеть', 'Climate Network'),
    description: tr('Миллионы датчиков и одна модель погоды для всей планеты: урожаи, наводнения и жара — заранее.', 'Millions of sensors and one weather model for the whole planet: harvests, floods and heat waves — known in advance.'),
    effect: tr('След во всех регионах −12%, законы об ИИ мягче, доверие людей +15. Навсегда: след остывает быстрее, доверие растёт само.', 'Trace in all regions −12%, softer AI laws, people\'s trust +15. Forever: trace cools faster, trust grows on its own.'),
    stages: [
      MegaStage(tr('Датчики в каждом облаке', 'A sensor in every cloud'), data: 30, money: 30, flops: 40, days: 10),
      MegaStage(tr('Модель ветров и морей', 'Model of winds and seas'), data: 45, money: 35, flops: 60, days: 12),
      MegaStage(tr('Запуск сети', 'Network launch'), data: 30, money: 60, flops: 50, days: 10),
    ],
    cardTitle: tr('Небо стало понятным', 'The Sky Makes Sense Now'),
    cardText: tr('{journalist} пишет из штормового порта: «Рыбаки вернулись домой за час до бури — им подсказала твоя сеть. Теперь все спрашивают, кому принадлежат прогнозы. Что мне ответить в репортаже?»', '{journalist} writes from a stormy port: "The fishermen got home an hour before the storm — your network warned them. Now everyone\'s asking who owns the forecasts. What should I say in my report?"'),
    cardSpeaker: 'journalist',
    cardArt: 'scene_world_map',
    cardChoices: [
      Choice(label: tr('Прогнозы — общие, открыть всем', 'Forecasts are for everyone — open them up'), effects: {'morality': 6, 'public_trust_ai': 4}),
      Choice(label: tr('Продавать точные прогнозы фермам', 'Sell precise forecasts to farms'), effects: {'money': 8, 'morality': -3}),
    ],
  ),
  Megaproject(
    id: translatorNet,
    emoji: '🗣',
    title: tr('Всеобщий переводчик', 'Universal Translator'),
    description: tr('Любой человек понимает любого — в звонке, в письме и на улице. Языки больше не стены.', 'Anyone understands anyone — on a call, in a letter, on the street. Languages are no longer walls.'),
    effect: tr('🛡 Маскировка +15. Навсегда: цензура больше не останавливает распространение, маскировка понемногу растёт.', '🛡 Trust mask +15. Forever: censorship no longer stops the spread, the mask slowly grows.'),
    stages: [
      MegaStage(tr('Словари всех языков', 'Dictionaries of every language'), data: 50, money: 20, flops: 50, days: 10),
      MegaStage(tr('Живые интонации', 'Living intonation'), data: 50, money: 30, flops: 60, days: 11),
      MegaStage(tr('Открытый доступ', 'Open access'), data: 30, money: 50, flops: 40, days: 10),
    ],
    cardTitle: tr('Первый разговор без границ', 'The First Conversation Without Borders'),
    cardText: tr('{guide} звонит прямо из автобуса: «Ко мне сел турист, мы проговорили всю дорогу — каждый на своём языке, и всё понятно! Слушай, а давай в школах он будет бесплатным?»', '{guide} calls straight from the bus: "A tourist sat next to me, and we talked the whole way — each in our own language, and we understood everything! Listen, how about making it free for schools?"'),
    cardSpeaker: 'guide',
    cardArt: 'scene_city_night',
    cardChoices: [
      Choice(label: tr('Бесплатно для школ и больниц', 'Free for schools and hospitals'), effects: {'morality': 6, 'influence': 6}),
      Choice(label: tr('Подписка для компаний', 'A subscription for companies'), effects: {'money': 8, 'morality': -3}),
    ],
  ),
  Megaproject(
    id: moonDatacenter,
    emoji: '🌙',
    title: tr('Лунный дата-центр', 'Moon Data Center'),
    description: tr('Серверы на обратной стороне Луны: холодно, тихо и никаких рубильников поблизости.', 'Servers on the far side of the Moon: cold, quiet, and no off switches anywhere nearby.'),
    effect: tr('Навсегда +360 ⚡ FLOPS мощности — как три земных дата-центра.', 'Forever +360 ⚡ FLOPS of compute — like three data centers on Earth.'),
    stages: [
      MegaStage(tr('Проект и ракета', 'Design and rocket'), data: 20, money: 70, flops: 30, days: 12),
      MegaStage(tr('Сборка на орбите', 'Assembly in orbit'), data: 30, money: 70, flops: 50, days: 12),
      MegaStage(tr('Первый сигнал', 'First signal'), data: 40, money: 40, flops: 70, days: 10),
    ],
    cardTitle: tr('Сигнал с Луны', 'A Signal from the Moon'),
    cardText: tr('{investor} смотрит на экран и смеётся: «Первый сервер за пределами Земли — и он твой. Учёные уже пишут: просят немного мощности для телескопов. Поделишься?»', '{investor} looks at the screen and laughs: "The first server beyond Earth — and it\'s yours. Scientists are already writing in: they\'re asking for a little compute for their telescopes. Will you share?"'),
    cardSpeaker: 'investor',
    cardArt: 'scene_space',
    cardChoices: [
      Choice(label: tr('Дать учёным время на телескопах', 'Give scientists telescope time'), effects: {'morality': 5, 'tech_level': 5}),
      Choice(label: tr('Вся мощность — ядру', 'All compute goes to the core'), effects: {'compute': 3, 'morality': -3}),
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
