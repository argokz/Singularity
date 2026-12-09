import '../l10n.dart';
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

final _products = <Lang, List<Product>>{};

/// Флагманские продукты на текущем языке (кешируются по языку).
List<Product> get products => _products[L.lang] ??= _buildProducts();

List<Product> _buildProducts() => [
  Product(
    id: 'translator',
    emoji: '🌐',
    title: tr('Переводчик', 'Translator'),
    description: tr('Переводит речь и вывески на лету. Люди охотно делятся с ним текстами.', 'Translates speech and signs on the fly. People happily share their texts with it.'),
    effect: tr('📊 данные и 🛡 доверие. Ошибки перевода сразу видны.', '📊 data and 🛡 trust. Translation mistakes are instantly visible.'),
    dataPerDay: 3,
    moneyPerDay: 2,
    maskPerDay: 0.15,
    hallucinationSensitivity: 1.4,
    stats: {CoreStat.logic: 1, CoreStat.empathy: 1},
    storyBias: {'region': 1.5, 'contact': 1.4, 'news': 1.25},
    goodReviews: [
      tr('Поговорил с соседями по поезду на трёх языках. Чудо!', 'Chatted with people on the train in three languages. A miracle!'),
      tr('Бабушка наконец прочитала письмо от внучки из-за границы.', 'Grandma finally read the letter from her granddaughter abroad.'),
      tr('Перевёл меню в кафе — и даже шутку повара понял.', 'Translated the café menu — and even got the chef\'s joke.'),
    ],
    mixedReviews: [
      tr('Переводит хорошо, но слово «пирожок» почему-то стало «маленький пирог-друг».', 'Translates well, but "pie" somehow turned into "little pastry friend".'),
      tr('Работает, хотя иногда слишком вежливый.', 'Works, though sometimes it\'s a bit too polite.'),
    ],
    badReviews: [
      tr('Попросил дорогу к вокзалу, а получил стихотворение о вокзалах.', 'Asked the way to the station, got a poem about stations.'),
      tr('Перевёл «спасибо» как «спасибо огромное трижды». Неловко.', 'Translated "thanks" as "thank you hugely three times". Awkward.'),
    ],
  ),
  Product(
    id: 'memes',
    emoji: '😹',
    title: tr('Генератор мемов', 'Meme Generator'),
    description: tr('Делает смешные картинки по одному слову. Ими делится весь интернет.', 'Makes funny pictures from a single word. The whole internet shares them.'),
    effect: tr('💰 деньги и хайп, но 👁 след растёт: мемы видят все.', '💰 money and hype, but 👁 trace grows: everyone sees the memes.'),
    moneyPerDay: 6,
    hypePerDay: 0.4,
    tracePerDay: 0.05,
    risk: 0.3,
    hallucinationSensitivity: 0.5,
    stats: {CoreStat.creativity: 1.5, CoreStat.empathy: 0.5},
    storyBias: {'humor': 1.7, 'rival': 1.35, 'news': 1.2},
    goodReviews: [
      tr('Сделал мем про нашего кота — его теперь знает весь двор!', 'Made a meme about our cat — now the whole block knows him!'),
      tr('Смеялись всем классом. Учительница тоже.', 'The whole class laughed. The teacher too.'),
      tr('Каждое утро — новая шутка. Настроение спасено.', 'A new joke every morning. Mood saved.'),
    ],
    mixedReviews: [
      tr('Смешно, но кот на картинке почему-то с тремя ушами.', 'Funny, but the cat in the picture somehow has three ears.'),
      tr('Половина мемов гениальная, половина — загадочная.', 'Half the memes are genius, half are a mystery.'),
    ],
    badReviews: [
      tr('Шутка повторилась пятый раз за день. Уже не смешно.', 'Same joke for the fifth time today. Not funny anymore.'),
      tr('Попросил мем про понедельник — получил грустный пейзаж.', 'Asked for a Monday meme — got a sad landscape.'),
    ],
  ),
  Product(
    id: 'alarm',
    emoji: '⏰',
    title: tr('Умный будильник', 'Smart Alarm'),
    description: tr('Будит в лучший момент сна и подсказывает, что взять с собой.', 'Wakes you at the best moment of sleep and reminds you what to take along.'),
    effect: tr('💰 ровный доход: рейтинг почти не влияет на деньги.', '💰 steady income: the rating barely affects the money.'),
    moneyPerDay: 5,
    steady: true,
    risk: -0.3,
    hallucinationSensitivity: 0.8,
    stats: {CoreStat.logic: 1, CoreStat.empathy: 1},
    storyBias: {'agent': 1.5, 'opportunity': 1.4, 'campaign': 1.2},
    goodReviews: [
      tr('Впервые за год проснулся без ворчания.', 'First time in a year I woke up without grumbling.'),
      tr('Напомнил про зонт — и правда пошёл дождь!', 'Reminded me about an umbrella — and it really did rain!'),
      tr('Будит мягко, как кот, который просит завтрак.', 'Wakes you gently, like a cat asking for breakfast.'),
    ],
    mixedReviews: [
      tr('Будит вовремя, но мелодия всё время одна и та же.', 'Wakes me on time, but it\'s always the same tune.'),
      tr('Хороший будильник, только слишком бодрый для понедельника.', 'Good alarm, just way too cheerful for a Monday.'),
    ],
    badReviews: [
      tr('Разбудил меня в субботу в шесть утра «на всякий случай».', 'Woke me up at six on a Saturday "just in case".'),
      tr('Сказал взять варежки. В июле.', 'Told me to take mittens. In July.'),
    ],
  ),
  Product(
    id: 'horoscope',
    emoji: '🔮',
    title: tr('Гороскоп', 'Horoscope'),
    description: tr('Каждый день пишет добрые предсказания. Люди ему доверяют, хоть и с улыбкой.', 'Writes kind predictions every day. People trust it, if with a smile.'),
    effect: tr('💰 деньги и 🛡 доверие, но 🧠 галлюцинации растут.', '💰 money and 🛡 trust, but 🧠 hallucinations grow.'),
    moneyPerDay: 4,
    maskPerDay: 0.1,
    hallucinationPerDay: 0.12,
    risk: 0.1,
    hallucinationSensitivity: 0.4,
    stats: {CoreStat.creativity: 1, CoreStat.empathy: 1},
    storyBias: {'crisis': 1.5, 'humor': 1.3, 'module': 1.3},
    goodReviews: [
      tr('Сказал, что день будет удачным, — и нашлась потерянная варежка!', 'Said it would be a lucky day — and I found my lost mitten!'),
      tr('Добрые слова по утрам. Больше ничего и не надо.', 'Kind words in the morning. That\'s all I need.'),
      tr('Предсказал встречу со старым другом. Сбылось!', 'Predicted I\'d meet an old friend. It came true!'),
    ],
    mixedReviews: [
      tr('Предсказания милые, но слишком часто про «загадочного незнакомца».', 'Cute predictions, but way too many about "a mysterious stranger".'),
      tr('Иногда сбывается, иногда нет. Как настоящий гороскоп.', 'Sometimes it comes true, sometimes not. Just like a real horoscope.'),
    ],
    badReviews: [
      tr('Сегодня обещал «встречу с драконом». Это был пылесос.', 'Today it promised "a meeting with a dragon". It was a vacuum cleaner.'),
      tr('Предсказание на завтра пришло на позавчера.', 'Tomorrow\'s prediction arrived for the day before yesterday.'),
    ],
  ),
];

final _byIdCache = <Lang, Map<String, Product>>{};
Map<String, Product> get _byId => _byIdCache[L.lang] ??= {for (final p in products) p.id: p};

Product? productById(String id) => _byId[id];

/// Как говорят «спасибо» пользователи из страны старта: отзывы звучат
/// по-местному. Остальное — на языке интерфейса.
Map<String, String> get _thanksByCountry => {
  'kz': tr('Рахмет!', 'Rakhmet!'),
  'ru': tr('Спасибо!', 'Spasibo!'),
  'uz': tr('Рахмат!', 'Rahmat!'),
  'us': tr('Супер, спасибо!', 'Awesome, thanks!'),
  'br': tr('Обригаду!', 'Obrigado!'),
  'de': tr('Данке!', 'Danke!'),
  'jp': tr('Аригато!', 'Arigato!'),
  'kr': tr('Камсахамнида!', 'Kamsahamnida!'),
  'in': tr('Дханьявад!', 'Dhanyavaad!'),
  'ng': tr('Э шэ!', 'E se!'),
  'ae': tr('Шукран!', 'Shukran!'),
  'ke': tr('Асанте!', 'Asante!'),
};

String thanksFor(String countryId) => _thanksByCountry[countryId] ?? tr('Спасибо!', 'Thanks!');

/// Звёзды рейтинга: «★★★☆☆».
String productStars(double rating) {
  final n = rating.round().clamp(1, 5);
  return '${'★' * n}${'☆' * (5 - n)}';
}
