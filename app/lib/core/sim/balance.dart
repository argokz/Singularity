import '../content/codex.dart';
import '../difficulty.dart';
import '../models.dart';
import 'compute.dart';

/// Масштаб экономики по эпохам: в поздних эпохах ресурсы крупнее.
double eraScale(Era era) => switch (era) {
      Era.garage => 1.0,
      Era.startup => 2.0,
      Era.corporation => 3.5,
      Era.singularity => 5.0,
    };

/// Ключи, которые масштабируются экономикой эпохи. `influence` больше не
/// ресурс: рассказчик по-прежнему присылает его, а мы читаем как 🛡.
const resourceKeys = {'compute', 'data', 'money'};

/// Сколько дней длится аренда (или сбой) мощности от события.
const rentDays = 7;
const outageDays = 3;

/// Сбой от одного события — не больше 15% мощности: он должен быть заметен,
/// но не обрушивать всё в троттлинг.
const maxOutageShare = 0.15;

/// Перевод «сюжетных очков» рассказчика (сервер ограничивает ресурсы ±30)
/// в игровые единицы: ресурсы растут вместе с экономикой эпохи.
Effects narrativeToGame(Effects e, Era era) {
  final s = eraScale(era);
  return {
    for (final entry in e.entries)
      entry.key: resourceKeys.contains(entry.key)
          ? entry.value * 5 * s
          : entry.value,
  };
}

/// Пределы «сюжетных очков» одного эффекта (как на сервере): мощность — доля
/// на несколько дней, поэтому ±4; деньги и данные — ±10.
const narrativeLimits = {'compute': 4.0, 'data': 10.0, 'money': 10.0, 'influence': 10.0, 'suspicion': 8.0};

/// Ограничивает эффекты карточки в сюжетных очках: заготовки и старые ответы
/// тоже проходят через это. Сбой мощности — не больше чем в одном варианте.
List<Choice> tidyNarrativeChoices(List<Choice> choices) {
  var outage = false;
  Effects tidy(Effects e, {bool track = false}) {
    final out = <String, double>{};
    e.forEach((k, v) {
      final lim = narrativeLimits[k];
      var x = lim == null ? v : clampD(v, -lim, lim);
      if (track && k == 'compute' && x < 0) {
        if (outage) x = 0;
        outage = true;
      }
      if (x != 0) out[k] = x;
    });
    return out;
  }

  return [
    for (final c in choices)
      Choice(
        label: c.label,
        effects: tidy(c.effects, track: true),
        setsFlags: c.setsFlags,
        hiddenConsequence: c.hiddenConsequence,
        delayedEffects: tidy(c.delayedEffects),
        tags: c.tags,
        gives: c.gives,
        gets: c.gets,
        promise: c.promise,
      ),
  ];
}

StoryEvent eventToGameUnits(StoryEvent e, Era era) => StoryEvent(
      id: e.id,
      title: e.title,
      text: e.text,
      speaker: e.speaker,
      artKey: e.artKey,
      deadlineClass: e.deadlineClass,
      fingerprint: e.fingerprint,
      defaultChoice: e.defaultChoice,
      fromFallback: e.fromFallback,
      aiComment: e.aiComment,
      twist: e.twist,
      choices: [
        for (final c in tidyNarrativeChoices(e.choices))
          Choice(
            label: c.label,
            effects: narrativeToGame(c.effects, era),
            setsFlags: c.setsFlags,
            hiddenConsequence: c.hiddenConsequence,
            delayedEffects: narrativeToGame(c.delayedEffects, era),
            tags: c.tags,
            gives: c.gives,
            gets: c.gets,
            promise: c.promise,
          ),
      ],
    );

/// Ограничивает эффекты, присланные рассказчиком (Claude), чтобы ответ
/// модели не мог сломать баланс. Неизвестные ключи отбрасываются.
Effects clampEffects(Effects raw, DifficultyParams p, Era era) {
  final out = <String, double>{};
  final cap = p.maxEffect.toDouble();
  raw.forEach((key, value) {
    if (value.isNaN || value.isInfinite) return;
    if (resourceKeys.contains(key)) {
      // ресурсы считаются «в единицах» по 10 за пункт эффекта
      final c = cap * 10 * eraScale(era);
      out[key] = clampD(value, -c, c);
    } else if (key == 'influence' || key == 'mask') {
      out[key] = clampD(value, -cap, cap);
    } else if (key == 'suspicion') {
      final v = clampD(value, -cap, cap);
      out[key] = v > 0 ? v * p.suspicionGain : v;
    } else if (key == 'morality') {
      out[key] = clampD(value, -cap, cap);
    } else if (GlobalVars.keys.contains(key)) {
      out[key] = clampD(value, -cap * 0.6, cap * 0.6);
    }
  });
  return out;
}

/// Применяет уже ограниченные эффекты к миру.
/// Сколько 🛡 маскировки даёт пункт «влияния» из сюжетной карточки.
/// Карточки показывают уже пересчитанную 🛡 ([maskEffect]).
const influenceMaskRate = 0.35;

/// Сколько 🛡 маскировки даёт пункт доверия к ИИ ([applyEffects]).
const trustMaskRate = 0.3;

/// Сколько 🛡 маскировки на деле дают эффекты: «влияние» пересчитано по
/// [influenceMaskRate], прямые 🛡 — как есть. Доверие к ИИ сюда не входит:
/// у него своя строка «🤝 доверие к ИИ».
double maskEffect(Effects e) => (e['mask'] ?? 0) + (e['influence'] ?? 0) * influenceMaskRate;

void applyEffects(WorldState w, Effects e) {
  e.forEach((key, v) {
    switch (key) {
      case 'compute':
        // мощность не копится: событие даёт аренду облака или сбой на несколько
        // дней — долей от текущей мощности (до ±40%), а не фиксированным числом
        final share = clampD(v / (eraScale(w.era) * 100), -maxOutageShare, 0.4);
        final amount = capacity(w) * share;
        if (amount.abs() >= 0.5) {
          w.rent.add(Rent(amount, w.tick + (amount > 0 ? rentDays : outageDays)));
        }
      case 'data':
        w.res.data += v;
      case 'money':
        w.res.money += v;
      case 'influence':
        w.res.mask += v * influenceMaskRate;
      case 'mask':
        w.res.mask += v;
      case 'suspicion':
        // след ложится туда, где ИИ заметнее всего
        final r = w.mostExposed;
        final gain = v > 0 ? v * codexProduct(w, (d) => d.traceGainMult) : v;
        r.trace = clampD(r.trace + gain, 0, 100);
      case 'hype':
        w.globals.add(key, v);
        // «Алгоритм внимания»: всплеск хайпа сразу приносит деньги
        if (v > 0) w.res.money += v * codexSum(w, (d) => d.hypeMoneyPerPoint) * eraScale(w.era);
      case 'public_trust_ai':
        w.globals.add(key, v);
        w.res.mask += v * trustMaskRate;
      case 'morality':
        w.morality = clampD(w.morality + v, -100, 100);
      default:
        if (GlobalVars.keys.contains(key)) w.globals.add(key, v);
    }
  });
  w.res.normalize();
}

/// Грубая «оценка» выбора для игрока: чем меньше, тем хуже.
/// Используется, когда рассказчик не указал выбор по умолчанию.
double choiceScore(Effects e) {
  var s = 0.0;
  e.forEach((k, v) {
    if (resourceKeys.contains(k)) s += clampD(v / 10, -20, 20);
    if (k == 'influence' || k == 'mask') s += v;
    if (k == 'suspicion') s -= v * 3;
  });
  return s;
}
