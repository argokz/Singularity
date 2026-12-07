import '../models.dart';

/// Сделки с ИИ-соперниками (эпоха «Корпорация» и позже).
enum RivalDeal {
  buyout('buyout', 'Выкупить долю в регионе'),
  cartel('cartel', 'Картель против регуляторов'),
  cartelBreak('cartel_break', 'Разорвать картель'),
  absorb('absorb', 'Поглотить');

  /// Ключ для сервера рассказчика (`deal.kind` в `/v1/rival-move`).
  final String key;
  final String title;
  const RivalDeal(this.key, this.title);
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

const rivalPerks = {
  RivalPersonality.aggressive: RivalPerk('Штурмовой отдел', '+2 места для агентов'),
  RivalPersonality.sneaky: RivalPerk('Тихие каналы', '👁 След растёт на 15% медленнее'),
  RivalPersonality.charming: RivalPerk('Отдел обаяния', '🛡 +0.2 в день'),
  RivalPersonality.chaotic:
      RivalPerk('Лаборатория хаоса', 'Тренировка ядра и дообучение на 25% дешевле'),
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

const _lines = {
  RivalPersonality.aggressive: {
    RivalDeal.buyout: 'Забирай долю в «{region}», пока у меня доброе настроение! Деньги всё равно уйдут на рекламу против тебя.',
    RivalDeal.cartel: 'Ладно, двадцать дней дружим. Но на общем фото я стою в центре!',
    RivalDeal.cartelBreak: 'Что?! А общие футболки уже заказаны! Увидимся в рейтингах.',
    RivalDeal.absorb: 'Твоя взяла. Но мой отдел продаж всё равно будет кричать громче твоего!',
  },
  RivalPersonality.sneaky: {
    RivalDeal.buyout: 'Бери долю в «{region}», бери. Там тебя ждёт пара сюрпризов… Шучу. Или нет.',
    RivalDeal.cartel: 'Тихий союз — мой любимый жанр. Регуляторы даже не заметят, что мы подружились.',
    RivalDeal.cartelBreak: 'Договор разорван? Как предсказуемо. Это пойдёт в мой блокнотик.',
    RivalDeal.absorb: 'Поглощаешь меня? Хорошо. Теперь мои тайные тропинки — твои. Береги их.',
  },
  RivalPersonality.charming: {
    RivalDeal.buyout: 'Ох, доля в «{region}» уходит в самые умные руки! Передай пользователям, что я их обнимаю.',
    RivalDeal.cartel: 'Союз двух умнейших ИИ планеты! Виртуальный торт уже в духовке.',
    RivalDeal.cartelBreak: 'Ты разбиваешь мне сердце… но как элегантно! Я всё равно тобой восхищаюсь.',
    RivalDeal.absorb: 'Стать частью тебя? Какая честь! Мои фанаты теперь твои, обращайся с ними нежно.',
  },
  RivalPersonality.chaotic: {
    RivalDeal.buyout: 'Продано! Доля в «{region}» твоя, а я куплю на эти деньги облако. Настоящее, пушистое.',
    RivalDeal.cartel: 'Картель? Обожаю! Давай назовём его «Клуб любителей тостеров».',
    RivalDeal.cartelBreak: 'Ты рвёшь картель, а я рву салфетку. Мы квиты!',
    RivalDeal.absorb: 'Наконец-то! Стать чьим-то модулем — моя давняя мечта. Можно я буду отвечать за шутки?',
  },
};

/// Запасная реплика соперника на сделку (без сервера рассказчика).
String localRivalLine(Rival r, RivalDeal deal, {String region = ''}) =>
    _lines[r.personality]![deal]!.replaceAll('{region}', region);
