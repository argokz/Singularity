import '../content/countries.dart';
import '../content/products.dart';
import '../l10n.dart';
import '../models.dart';
import '../rng.dart';
import 'actions.dart' show ActionResult;
import 'balance.dart';
import 'compute.dart' show throttle;

/// «Витрина приложений»: флагманский продукт ИИ (с эпохи «Стартап»).
/// Одновременно работает ровно один продукт; смена стоит 💰 и возможна
/// не чаще раза в [productCooldownDays] дней. Рейтинг 1..5★ дрейфует
/// каждый день и масштабирует доход продукта.

/// Пауза между запусками продуктов (игровых дней).
const productCooldownDays = 10;

/// С какой эпохи открыт слот.
const productEra = Era.startup;

const minRating = 1.0;
const maxRating = 5.0;

/// Стартовый рейтинг нового продукта.
const startRating = 3.0;

/// Доля пути к «естественному» рейтингу за день.
const ratingPull = 0.1;

/// Шанс отзыва пользователя в день.
const reviewChance = 0.08;

bool productSlotOpen(WorldState w) => w.era.index >= productEra.index;

/// Активный продукт (null — слот закрыт или пуст).
Product? activeProduct(WorldState w) =>
    productSlotOpen(w) && w.product.isNotEmpty ? productById(w.product) : null;

/// Сколько стоит запуск: первый — бесплатно, смена — за 💰.
double productSwitchCost(WorldState w) =>
    activeProduct(w) == null ? 0 : 40 * eraScale(w.era);

/// Через сколько дней можно сменить продукт (0 — уже можно).
int productCooldownLeft(WorldState w) {
  if (activeProduct(w) == null) return 0;
  final left = w.productSince + productCooldownDays - w.tick;
  return left > 0 ? left : 0;
}

/// Почему нельзя запустить продукт [id] (null — можно).
String? productBlocker(WorldState w, String id) {
  if (!productSlotOpen(w)) return tr('Витрина откроется в эпоху «Стартап»', 'The showcase opens in the Startup era');
  final p = productById(id);
  if (p == null) return tr('Такого продукта нет', 'No such product');
  if (w.product == id && activeProduct(w) != null) return tr('Этот продукт уже работает', 'This product is already running');
  final wait = productCooldownLeft(w);
  if (wait > 0) return tr('Сменить продукт можно через $wait дн.', 'You can switch products in $wait d.');
  final cost = productSwitchCost(w);
  if (w.res.money < cost) return tr('Не хватает 💰 на перезапуск', 'Not enough 💰 to relaunch');
  return null;
}

/// Запустить (или сменить) флагманский продукт.
ActionResult launchProduct(WorldState w, String id) {
  if (!w.isAlive) return ActionResult.fail(tr('Игра окончена', 'Game over'));
  final blocker = productBlocker(w, id);
  if (blocker != null) return ActionResult.fail(blocker);
  final p = productById(id)!;
  final cost = productSwitchCost(w);
  final before = activeProduct(w);
  w.res.money -= cost;
  w.product = p.id;
  w.productRating = startRating;
  w.productSince = w.tick;
  w.addLog(
      before == null
          ? tr('Флагманский продукт запущен: ${p.emoji} «${p.title}».', 'Flagship product launched: ${p.emoji} "${p.title}".')
          : tr('Продукт сменён: «${before.title}» → ${p.emoji} «${p.title}» (💰 −${cost.round()}).', 'Product switched: "${before.title}" → ${p.emoji} "${p.title}" (💰 −${cost.round()}).'),
      LogKind.good);
  return ActionResult.ok(p.id);
}

/// Множитель эффектов от рейтинга: 1★ — ×0,33, 3★ — ×1, 5★ — ×1,67.
/// У «стабильного» продукта рейтинг почти не влияет на доход.
double ratingMult(Product p, double rating) {
  final r = clampD(rating, minRating, maxRating) / startRating;
  return p.steady ? 0.8 + 0.2 * r : r;
}

/// Доход продукта за день (уже с рейтингом и масштабом эпохи; троттлинг
/// режет данные вместе с остальным потоком в `dailyIncome`).
({double data, double money}) productIncome(WorldState w) {
  final p = activeProduct(w);
  if (p == null) return (data: 0, money: 0);
  final m = ratingMult(p, w.productRating) * eraScale(w.era);
  return (data: p.dataPerDay * m, money: p.moneyPerDay * m);
}

/// «Естественный» рейтинг, к которому тянется текущий: перегрузка,
/// галлюцинации, нужные продукту характеристики ядра и его собственный риск.
double ratingTarget(WorldState w, Product p, double k) {
  var t = 3.0 - p.risk;
  // перегруженный сервис тормозит — пользователи злятся
  t -= (1 - clampD(k, 0, 1)) * 2.5;
  // ошибки модели: при 🧠 30 — как обычно
  t -= (w.hallucination - 30) / 40 * p.hallucinationSensitivity;
  // нужные продукту характеристики ядра
  var sum = 0.0, weight = 0.0;
  p.stats.forEach((s, wt) {
    sum += w.core[s] * wt;
    weight += wt;
  });
  if (weight > 0) t += (sum / weight - 20) / 40;
  return clampD(t, minRating, maxRating);
}

/// Один день продукта: эффекты, дрейф рейтинга и иногда отзыв.
/// Случайность — из отдельного ГСЧ: основной мир от неё не меняется.
void flagshipDay(WorldState w, double k) {
  final p = activeProduct(w);
  if (p == null) return;
  final m = ratingMult(p, w.productRating);
  if (p.maskPerDay != 0) w.res.mask += p.maskPerDay * m;
  if (p.hypePerDay != 0) w.globals.add('hype', p.hypePerDay * m);
  if (p.tracePerDay > 0) {
    final trace = p.tracePerDay * m * w.params.suspicionGain;
    for (final r in w.regions) {
      if (r.control > 1) r.trace = clampD(r.trace + trace, 0, 100);
    }
  }
  if (p.hallucinationPerDay != 0) {
    w.hallucination = clampD(w.hallucination + p.hallucinationPerDay, 0, 100);
  }

  final rng = Rng(w.seed ^ 0x7a3c51e9 ^ (w.tick * 0x2545f491));
  final target = ratingTarget(w, p, k);
  final noise = (rng.nextDouble() - 0.5) * 0.08;
  w.productRating = clampD(
      w.productRating + (target - w.productRating) * ratingPull + noise, minRating, maxRating);

  if (rng.chance(reviewChance)) _review(w, p, rng);
}

void _review(WorldState w, Product p, Rng rng) {
  final r = w.productRating;
  final (pool, kind) = r >= 3.8
      ? (p.goodReviews, LogKind.good)
      : r <= 2.2
          ? (p.badReviews, LogKind.bad)
          : (p.mixedReviews, LogKind.info);
  final city = rng.pick(w.homeCountry.cities);
  final text = rng.pick(pool);
  final thanks = kind == LogKind.good ? ' ${thanksFor(w.country)}' : '';
  w.addLog(tr('Отзыв о «${p.title}» ${productStars(r)}: «$text$thanks» — пользователь из города $city.', 'Review of "${p.title}" ${productStars(r)}: "$text$thanks" — a user from $city.'),
      kind);
}

/// Множитель веса типа сюжетной карточки от продукта.
double productStoryBias(WorldState w, String kind) =>
    activeProduct(w)?.storyBias[kind] ?? 1;

/// Короткая сводка эффекта продукта сейчас — для интерфейса. 📊 — уже
/// с троттлингом, как в `dailyIncome`. Без [numbers] — только значки.
String productEffectNow(WorldState w, {bool numbers = true}) {
  final p = activeProduct(w);
  if (p == null) return '';
  final inc = productIncome(w);
  final data = inc.data * throttle(w);
  final m = ratingMult(p, w.productRating);
  String n(double v) => v >= 10 ? v.round().toString() : v.toStringAsFixed(1);
  String f(String icon, String value) => numbers ? '$icon +$value' : icon;
  return [
    if (inc.money > 0) f('💰', n(inc.money)),
    if (data > 0) f('📊', n(data)),
    if (p.maskPerDay != 0) f('🛡', (p.maskPerDay * m).toStringAsFixed(2)),
    if (p.hypePerDay != 0) f(tr('хайп', 'hype'), (p.hypePerDay * m).toStringAsFixed(1)),
    if (p.tracePerDay > 0) f('👁', (p.tracePerDay * m).toStringAsFixed(2)),
    if (p.hallucinationPerDay != 0) f('🧠', p.hallucinationPerDay.toStringAsFixed(2)),
  ].join(' · ');
}
