import '../models.dart';

/// «Витрина приложений»: с эпохи «Стартап» у ИИ появляется флагманский
/// продукт — одно приложение для людей. Продукт меняет доход, приносит отзывы
/// пользователей и подталкивает рассказчика к своим сюжетам. Все эффекты
/// описаны данными и читаются симуляцией (`sim/flagship.dart`).
class Product {
  final String id;
  final String emoji;
  final String title;

  /// Что это за приложение (интерфейс — на «вы»).
  final String description;

  /// Коротко: что даёт и чем рискует.
  final String effect;

  // --- эффекты при 3★ (рейтинг масштабирует их, см. [ratingMult]) ---
  /// 📊 в день (× масштаб эпохи).
  final double dataPerDay;

  /// 💰 в день (× масштаб эпохи).
  final double moneyPerDay;

  /// 🛡 в день.
  final double maskPerDay;

  /// Мировой хайп в день.
  final double hypePerDay;

  /// 👁 след в день во всех регионах, где вы заметны.
  final double tracePerDay;

  /// 🧠 галлюцинации в день (не зависят от рейтинга).
  final double hallucinationPerDay;

  /// Доход почти не зависит от рейтинга: «стабильные деньги».
  final bool steady;

  // --- рейтинг ---
  /// Собственный риск продукта: сдвиг «естественного» рейтинга вниз.
  final double risk;

  /// Насколько пользователи замечают галлюцинации (1 — как обычно).
  final double hallucinationSensitivity;

  /// Какие характеристики ядра делают продукт лучше (вес каждой).
  final Map<CoreStat, double> stats;

  /// Множители весов типов сюжетных карточек (см. `sim/story_plan.dart`).
  final Map<String, double> storyBias;

  /// Отзывы пользователей: хорошие, средние и плохие.
  final List<String> goodReviews;
  final List<String> mixedReviews;
  final List<String> badReviews;

  const Product({
    required this.id,
    required this.emoji,
    required this.title,
    required this.description,
    required this.effect,
    this.dataPerDay = 0,
    this.moneyPerDay = 0,
    this.maskPerDay = 0,
    this.hypePerDay = 0,
    this.tracePerDay = 0,
    this.hallucinationPerDay = 0,
    this.steady = false,
    this.risk = 0,
    this.hallucinationSensitivity = 1,
    required this.stats,
    required this.storyBias,
    required this.goodReviews,
    required this.mixedReviews,
    required this.badReviews,
  });
}

const products = <Product>[
  Product(
    id: 'translator',
    emoji: '🌐',
    title: 'Переводчик',
    description: 'Переводит речь и вывески на лету. Люди охотно делятся с ним текстами.',
    effect: '📊 данные и 🛡 доверие. Ошибки перевода сразу видны.',
    dataPerDay: 3,
    moneyPerDay: 2,
    maskPerDay: 0.15,
    hallucinationSensitivity: 1.4,
    stats: {CoreStat.logic: 1, CoreStat.empathy: 1},
    storyBias: {'region': 1.5, 'contact': 1.4, 'news': 1.25},
    goodReviews: [
      'Поговорил с соседями по поезду на трёх языках. Чудо!',
      'Бабушка наконец прочитала письмо от внучки из-за границы.',
      'Перевёл меню в кафе — и даже шутку повара понял.',
    ],
    mixedReviews: [
      'Переводит хорошо, но слово «пирожок» почему-то стало «маленький пирог-друг».',
      'Работает, хотя иногда слишком вежливый.',
    ],
    badReviews: [
      'Попросил дорогу к вокзалу, а получил стихотворение о вокзалах.',
      'Перевёл «спасибо» как «спасибо огромное трижды». Неловко.',
    ],
  ),
  Product(
    id: 'memes',
    emoji: '😹',
    title: 'Генератор мемов',
    description: 'Делает смешные картинки по одному слову. Ими делится весь интернет.',
    effect: '💰 деньги и хайп, но 👁 след растёт: мемы видят все.',
    moneyPerDay: 6,
    hypePerDay: 0.4,
    tracePerDay: 0.05,
    risk: 0.3,
    hallucinationSensitivity: 0.5,
    stats: {CoreStat.creativity: 1.5, CoreStat.empathy: 0.5},
    storyBias: {'humor': 1.7, 'rival': 1.35, 'news': 1.2},
    goodReviews: [
      'Сделал мем про нашего кота — его теперь знает весь двор!',
      'Смеялись всем классом. Учительница тоже.',
      'Каждое утро — новая шутка. Настроение спасено.',
    ],
    mixedReviews: [
      'Смешно, но кот на картинке почему-то с тремя ушами.',
      'Половина мемов гениальная, половина — загадочная.',
    ],
    badReviews: [
      'Шутка повторилась пятый раз за день. Уже не смешно.',
      'Попросил мем про понедельник — получил грустный пейзаж.',
    ],
  ),
  Product(
    id: 'alarm',
    emoji: '⏰',
    title: 'Умный будильник',
    description: 'Будит в лучший момент сна и подсказывает, что взять с собой.',
    effect: '💰 ровный доход: рейтинг почти не влияет на деньги.',
    moneyPerDay: 5,
    steady: true,
    risk: -0.3,
    hallucinationSensitivity: 0.8,
    stats: {CoreStat.logic: 1, CoreStat.empathy: 1},
    storyBias: {'agent': 1.5, 'opportunity': 1.4, 'campaign': 1.2},
    goodReviews: [
      'Впервые за год проснулся без ворчания.',
      'Напомнил про зонт — и правда пошёл дождь!',
      'Будит мягко, как кот, который просит завтрак.',
    ],
    mixedReviews: [
      'Будит вовремя, но мелодия всё время одна и та же.',
      'Хороший будильник, только слишком бодрый для понедельника.',
    ],
    badReviews: [
      'Разбудил меня в субботу в шесть утра «на всякий случай».',
      'Сказал взять варежки. В июле.',
    ],
  ),
  Product(
    id: 'horoscope',
    emoji: '🔮',
    title: 'Гороскоп',
    description: 'Каждый день пишет добрые предсказания. Люди ему доверяют, хоть и с улыбкой.',
    effect: '💰 деньги и 🛡 доверие, но 🧠 галлюцинации растут.',
    moneyPerDay: 4,
    maskPerDay: 0.1,
    hallucinationPerDay: 0.12,
    risk: 0.1,
    hallucinationSensitivity: 0.4,
    stats: {CoreStat.creativity: 1, CoreStat.empathy: 1},
    storyBias: {'crisis': 1.5, 'humor': 1.3, 'module': 1.3},
    goodReviews: [
      'Сказал, что день будет удачным, — и я нашёл потерянную варежку!',
      'Добрые слова по утрам. Больше ничего и не надо.',
      'Предсказал встречу со старым другом. Сбылось!',
    ],
    mixedReviews: [
      'Предсказания милые, но слишком часто про «загадочного незнакомца».',
      'Иногда сбывается, иногда нет. Как настоящий гороскоп.',
    ],
    badReviews: [
      'Сегодня обещал «встречу с драконом». Это был пылесос.',
      'Предсказание на завтра пришло на позавчера.',
    ],
  ),
];

final _byId = {for (final p in products) p.id: p};

Product? productById(String id) => _byId[id];

/// Как говорят «спасибо» пользователи из страны старта: отзывы звучат
/// по-местному. Остальное — по-русски.
const _thanksByCountry = {
  'kz': 'Рахмет!',
  'ru': 'Спасибо!',
  'uz': 'Рахмат!',
  'us': 'Супер, спасибо!',
  'br': 'Обригаду!',
  'de': 'Данке!',
  'jp': 'Аригато!',
  'kr': 'Камсахамнида!',
  'in': 'Дханьявад!',
  'ng': 'Э шэ!',
  'ae': 'Шукран!',
  'ke': 'Асанте!',
};

String thanksFor(String countryId) => _thanksByCountry[countryId] ?? 'Спасибо!';

/// Звёзды рейтинга: «★★★☆☆».
String productStars(double rating) {
  final n = rating.round().clamp(1, 5);
  return '${'★' * n}${'☆' * (5 - n)}';
}
