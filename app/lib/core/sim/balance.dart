import '../difficulty.dart';
import '../models.dart';

/// Масштаб экономики по эпохам: в поздних эпохах ресурсы крупнее.
double eraScale(Era era) => switch (era) {
      Era.garage => 1.0,
      Era.startup => 2.0,
      Era.corporation => 3.5,
      Era.singularity => 5.0,
    };

const resourceKeys = {'compute', 'data', 'money', 'influence'};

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
void applyEffects(WorldState w, Effects e) {
  e.forEach((key, v) {
    switch (key) {
      case 'compute':
        w.res.compute += v;
      case 'data':
        w.res.data += v;
      case 'money':
        w.res.money += v;
      case 'influence':
        w.res.influence += v;
      case 'suspicion':
        w.res.suspicion += v;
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
    if (k == 'suspicion') s -= v * 3;
  });
  return s;
}
