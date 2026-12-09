import '../l10n.dart';
import '../models.dart';

/// Подписи меток вариантов (для карточки и Кодекса).
Map<String, String> get choiceTagTitles => {
  'aggressive': tr('агрессия', 'aggression'),
  'deceptive': tr('обман', 'deceit'),
  'surveillance': tr('слежка', 'surveillance'),
  'data_grab': tr('захват данных', 'data grab'),
  'public': tr('шумиха', 'buzz'),
  'secret': tr('тайный ход', 'secret move'),
  'cautious': tr('отступление', 'retreat'),
  'generous': tr('щедрость', 'generosity'),
};

/// Метки варианта: присланные рассказчиком или выведенные из эффектов.
List<String> choiceTags(Choice c) => c.tags ?? inferChoiceTags(c.effects);

/// Детерминированно выводит метки поступка из эффектов варианта (в игровых
/// единицах). Ресурсы (💰 📊 ⚡) масштабируются эпохой, поэтому у них важен
/// только знак; след, мораль, маскировка и мировые параметры — без масштаба.
List<String> inferChoiceTags(Effects e) {
  double v(String k) => e[k] ?? 0;
  final suspicion = v('suspicion');
  final morality = v('morality');
  final trust = v('public_trust_ai');
  final hype = v('hype');
  final influence = v('influence');
  final mask = v('mask');
  final money = v('money');
  final data = v('data');
  final compute = v('compute');
  final spends = money < 0 || data < 0 || compute < 0;
  final grows = money > 0 ||
      data > 0 ||
      compute > 0 ||
      hype > 0 ||
      influence > 0 ||
      mask > 0 ||
      v('tech_level') > 0 ||
      v('market') > 0;

  // сжигает 🛡 или оставляет заметный 👁 след
  final aggressive = suspicion >= 5 || mask <= -3;
  final tags = <String>{
    if (aggressive) 'aggressive',
    if (morality <= -4 || (morality < 0 && trust < 0)) 'deceptive',
    // данные ценой доверия людей
    if (data > 0 && (trust < 0 || (suspicion >= 3 && morality < 0))) 'surveillance',
    if ((money > 0 || data > 0) && morality <= -2) 'data_grab',
    if (hype >= 2 || influence >= 7) 'public',
    // спрятаться и замести след — но не честно открыться людям
    if (suspicion <= -3 && hype <= 0 && trust <= 0 && morality <= 0) 'secret',
    // ничего не растёт, зато что-то отдаём или прячем след (и не напролом)
    if (!grows && !aggressive && (spends || suspicion < 0)) 'cautious',
    if ((morality >= 3 || trust >= 3) && spends) 'generous',
  };
  return cleanChoiceTags(tags);
}
