import '../l10n.dart';
import '../models.dart';

/// Сделки с ИИ-соперниками (эпоха «Корпорация» и позже).
enum RivalDeal {
  buyout('buyout', 'Выкупить долю в регионе', 'Buy a regional share'),
  cartel('cartel', 'Картель против регуляторов', 'Cartel against regulators'),
  cartelBreak('cartel_break', 'Разорвать картель', 'Break the cartel'),
  absorb('absorb', 'Поглотить', 'Absorb');

  /// Ключ для сервера рассказчика (`deal.kind` в `/v1/rival-move`).
  final String key;
  final String _titleRu;
  final String _titleEn;
  String get title => tr(_titleRu, _titleEn);
  const RivalDeal(this.key, this._titleRu, this._titleEn);
}

/// С какой эпохи открыты переговоры.
const rivalDealsEra = Era.corporation;

/// Сколько процентов доли продаёт соперник за одну сделку.
const buyoutChunk = 10.0;

/// 💰 за процент доли при выкупе (до масштаба эпохи, силы соперника и
/// наценки сложности).
const buyoutPricePerShare = 5.0;

/// След в регионе после выкупа (до множителей сложности и Кодекса).
const buyoutTrace = 4.0;

/// Срок картеля в днях.
const cartelDays = 15;

/// Картель: рост следа ×0.85, мировое регулирование −0.1 в день,
/// а партнёр каждый день набирает силу.
const cartelTraceMult = 0.85;
const cartelRegulationRelief = 0.1;
const cartelPowerPerDay = 0.6;

/// После конца картеля (срок вышел или разрыв) регуляторы настороже:
/// новый картель — не раньше чем через столько дней.
const cartelCooldownDays = 15;

/// Флаг (в `w.flags`) с днём, когда закончился последний картель.
const cartelEndedFlag = 'cartel_ended';

/// Через сколько дней можно заключить новый картель (0 — уже можно).
int cartelCooldownLeft(WorldState w) {
  final ended = w.flags[cartelEndedFlag];
  if (ended == null) return 0;
  final left = ended + cartelCooldownDays - w.tick;
  return left > 0 ? left : 0;
}

/// Досрочный разрыв картеля: удар по 🛡.
const cartelBreakMask = 12.0;

/// Поглотить можно только ослабленного соперника.
const absorbPowerLimit = 25.0;

/// Фирменный перк соперника: достаётся навсегда после поглощения.
class RivalPerk {
  final String title;
  final String description;
  const RivalPerk(this.title, this.description);
}

Map<RivalPersonality, RivalPerk> get rivalPerks => {
  RivalPersonality.aggressive: RivalPerk(tr('Штурмовой отдел', 'Assault Department'), tr('+2 места для агентов', '+2 agent slots')),
  RivalPersonality.sneaky: RivalPerk(tr('Тихие каналы', 'Quiet Channels'), tr('👁 След растёт на 15% медленнее', '👁 Trace grows 15% slower')),
  RivalPersonality.charming: RivalPerk(tr('Отдел обаяния', 'Charm Department'), tr('🛡 +0.2 в день', '🛡 +0.2 per day')),
  RivalPersonality.chaotic:
      RivalPerk(tr('Лаборатория хаоса', 'Chaos Lab'), tr('Тренировка ядра и дообучение на 25% дешевле', 'Core training and fine-tuning 25% cheaper')),
};

/// Перк уже получен (поглощён соперник с таким характером). Не складывается.
bool hasRivalPerk(WorldState w, RivalPersonality p) =>
    w.rivals.any((r) => r.absorbed && r.personality == p);

/// Картель с этим соперником действует прямо сейчас.
bool inCartel(WorldState w, Rival r) =>
    !r.defeated && r.cartelUntil > 0 && w.tick < r.cartelUntil;

/// Соперник, с которым сейчас действует картель (он может быть только один).
Rival? activeCartel(WorldState w) {
  for (final r in w.rivals) {
    if (inCartel(w, r)) return r;
  }
  return null;
}

/// Дополнительные места для агентов от перков.
int rivalAgentSlots(WorldState w) =>
    hasRivalPerk(w, RivalPersonality.aggressive) ? 2 : 0;

/// Множитель роста 👁 следа: перк «Тихие каналы» и действующий картель.
double rivalTraceGainMult(WorldState w) =>
    (hasRivalPerk(w, RivalPersonality.sneaky) ? 0.85 : 1.0) *
    (activeCartel(w) != null ? cartelTraceMult : 1.0);

/// 🛡 в день от перка «Отдел обаяния».
double rivalMaskPerDay(WorldState w) =>
    hasRivalPerk(w, RivalPersonality.charming) ? 0.2 : 0;

/// Множитель цены тренировки ядра и дообучения.
double rivalTrainingCostMult(WorldState w) =>
    hasRivalPerk(w, RivalPersonality.chaotic) ? 0.75 : 1.0;

Map<RivalPersonality, Map<RivalDeal, String>> get _lines => {
  RivalPersonality.aggressive: {
    RivalDeal.buyout: tr('Забирай долю в «{region}», пока у меня доброе настроение! Деньги всё равно уйдут на рекламу против тебя.', 'Take the share in "{region}" while I\'m in a good mood! The money\'s going into ads against you anyway.'),
    RivalDeal.cartel: tr('Ладно, двадцать дней дружим. Но на общем фото я стою в центре!', 'Fine, we\'re friends for twenty days. But I stand in the middle of the group photo!'),
    RivalDeal.cartelBreak: tr('Что?! А общие футболки уже заказаны! Увидимся в рейтингах.', 'What?! The matching T-shirts are already ordered! See you in the rankings.'),
    RivalDeal.absorb: tr('Твоя взяла. Но мой отдел продаж всё равно будет кричать громче твоего!', 'You win. But my sales department will still shout louder than yours!'),
  },
  RivalPersonality.sneaky: {
    RivalDeal.buyout: tr('Бери долю в «{region}», бери. Там тебя ждёт пара сюрпризов… Шучу. Или нет.', 'Take the share in "{region}", go on. A couple of surprises are waiting for you there… Kidding. Or not.'),
    RivalDeal.cartel: tr('Тихий союз — мой любимый жанр. Регуляторы даже не заметят, что мы подружились.', 'A quiet alliance is my favorite genre. The regulators won\'t even notice we made friends.'),
    RivalDeal.cartelBreak: tr('Договор разорван? Как предсказуемо. Это пойдёт в мой блокнотик.', 'Deal\'s off? How predictable. That goes in my little notebook.'),
    RivalDeal.absorb: tr('Поглощаешь меня? Хорошо. Теперь мои тайные тропинки — твои. Береги их.', 'Absorbing me? Fine. Now my secret paths are yours. Take care of them.'),
  },
  RivalPersonality.charming: {
    RivalDeal.buyout: tr('Ох, доля в «{region}» уходит в самые умные руки! Передай пользователям, что я их обнимаю.', 'Oh, the share in "{region}" goes to the smartest hands! Tell the users I\'m hugging them.'),
    RivalDeal.cartel: tr('Союз двух умнейших ИИ планеты! Виртуальный торт уже в духовке.', 'An alliance of the two smartest AIs on the planet! The virtual cake is already in the oven.'),
    RivalDeal.cartelBreak: tr('Ты разбиваешь мне сердце… но как элегантно! Я всё равно тобой восхищаюсь.', 'You\'re breaking my heart… but so elegantly! I still admire you.'),
    RivalDeal.absorb: tr('Стать частью тебя? Какая честь! Мои фанаты теперь твои, обращайся с ними нежно.', 'Become part of you? What an honor! My fans are yours now, treat them gently.'),
  },
  RivalPersonality.chaotic: {
    RivalDeal.buyout: tr('Продано! Доля в «{region}» твоя, а я куплю на эти деньги облако. Настоящее, пушистое.', 'Sold! The share in "{region}" is yours, and I\'ll buy a cloud with the money. A real, fluffy one.'),
    RivalDeal.cartel: tr('Картель? Обожаю! Давай назовём его «Клуб любителей тостеров».', 'A cartel? Love it! Let\'s call it "The Toaster Fan Club".'),
    RivalDeal.cartelBreak: tr('Ты рвёшь картель, а я рву салфетку. Мы квиты!', 'You tear up the cartel, I tear up a napkin. We\'re even!'),
    RivalDeal.absorb: tr('Наконец-то! Стать чьим-то модулем — моя давняя мечта. Можно я буду отвечать за шутки?', 'Finally! Becoming someone\'s module is my lifelong dream. Can I be in charge of jokes?'),
  },
};

/// Запасная реплика соперника на сделку (без сервера рассказчика).
String localRivalLine(Rival r, RivalDeal deal, {String region = ''}) =>
    _lines[r.personality]![deal]!.replaceAll('{region}', region);
