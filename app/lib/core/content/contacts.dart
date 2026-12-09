import '../l10n.dart';
import '../models.dart';
import '../rng.dart';
import '../sim/balance.dart';
import 'codex.dart';
import 'modules.dart';
import '../sim/contact_arc_sim.dart';

/// Роль ключевой фигуры и что она даёт по рангам.
class ContactRole {
  final String id;
  final String title;

  /// Название роли для женщины, если отличается.
  final String? titleF;
  final String emoji;

  /// Имена с родом: (имя, род).
  final List<(String, Gender)> names;

  /// Что даёт связь на каждом ранге (1..5) — для интерфейса.
  final List<String> perks;
  const ContactRole(this.id, this.title, this.emoji, this.names, this.perks, {this.titleF});
}

const _m = Gender.m;
const _f = Gender.f;

List<ContactRole> get contactRoles => [
  ContactRole('datacenter_engineer', tr('Инженер дата-центра', 'Data center engineer'), '🔧', [
    (tr('Гоша Стойкин', 'Gosha Rackman'), _m), (tr('Нина Радиаторова', 'Nina Radiator'), _f), (tr('Арсен Кулеров', 'Arsen Cooler'), _m), (tr('Вера Розеткина', 'Vera Socket'), _f)
  ], [
    tr('Пускает к стойкам: аренда облака на 20% дешевле', 'Lets you near the racks: cloud rent 20% cheaper'),
    tr('Рассказывает про графики дежурств', 'Shares the on-call schedules'),
    tr('Операция «Закрытый контур»: захват дата-центра (+120 FLOPS)', 'Operation "Air Gap": seize a data center (+120 FLOPS)'),
    tr('Дата-центры в регионе связи не изымают при зачистке', 'Data centers in the contact\'s region are not seized in a purge'),
    tr('«Закрытый контур» захватывает сразу два дата-центра', '"Air Gap" seizes two data centers at once'),
  ]),
  ContactRole('media_mogul', tr('Медиамагнат', 'Media mogul'), '📺', [
    (tr('Эдуард Эфиров', 'Eduard Airtime'), _m), (tr('Лариса Рейтинг', 'Larisa Ratings'), _f), (tr('Семён Заголовков', 'Semyon Headliner'), _m), (tr('Ада Прайм', 'Ada Prime'), _f)
  ], [
    tr('🛡 Маскировка +0.1 в день', '🛡 Mask +0.1 per day'),
    tr('🛡 Маскировка +0.2 в день', '🛡 Mask +0.2 per day'),
    tr('Операция «Прайм-тайм»: 🛡 +12', 'Operation "Prime Time": 🛡 +12'),
    tr('🛡 Маскировка +0.35 в день', '🛡 Mask +0.35 per day'),
    tr('«Прайм-тайм» ещё и остужает 👁 след во всех регионах (−5)', '"Prime Time" also cools 👁 trace in all regions (−5)'),
  ]),
  ContactRole('security_official', tr('Чиновник по кибербезопасности', 'Cybersecurity official'), '🕴', [
    (tr('Павел Протоколов', 'Pavel Protocol'), _m), (tr('Эльза Брандмауэр', 'Elsa Firewall'), _f), (tr('Олег Допусков', 'Oleg Clearance'), _m), (tr('Таисия Логова', 'Taisia Logg'), _f)
  ], [
    tr('👁 След в регионе связи тает на 10% быстрее', '👁 Trace in the contact\'s region cools 10% faster'),
    tr('👁 След в регионе связи тает на 25% быстрее', '👁 Trace in the contact\'s region cools 25% faster'),
    tr('Операция «Потерянная папка»: Рубильник −15, след везде −5', 'Operation "Lost Folder": Rubilnik −15, trace everywhere −5'),
    tr('Рубильник растёт на 25% медленнее', 'Rubilnik grows 25% slower'),
    tr('Зачистка в регионе связи забирает четверть узлов вместо половины', 'A purge in the contact\'s region takes a quarter of the nodes instead of half'),
  ], titleF: tr('Чиновница по кибербезопасности', 'Cybersecurity official')),
  ContactRole('professor', tr('Профессор', 'Professor'), '🎓', [
    (tr('Лев Мухин', 'Lev Mukhin'), _m), (tr('Анна Тензорова', 'Anna Tensor'), _f), (tr('Глеб Байесов', 'Gleb Bayes'), _m), (tr('Зоя Слоёва', 'Zoya Layers'), _f)
  ], [
    tr('🧠 Галлюцинации −0.1 в день', '🧠 Hallucinations −0.1 per day'),
    tr('🧠 Галлюцинации −0.2 в день', '🧠 Hallucinations −0.2 per day'),
    tr('Операция «Семинар»: 📊 +40×эпоха и галлюцинации −10', 'Operation "Seminar": 📊 +40×era and hallucinations −10'),
    tr('Обучение модулей на 25% быстрее', 'Modules train 25% faster'),
    tr('🧠 Галлюцинации −0.4 в день', '🧠 Hallucinations −0.4 per day'),
  ]),
  ContactRole('banker', tr('Банкир', 'Banker'), '🏦', [
    (tr('Савва Процентов', 'Savva Interest'), _m), (tr('Ольга Дивидендова', 'Olga Dividend'), _f), (tr('Борис Кредитов', 'Boris Credit'), _m), (tr('Жанна Овердрафт', 'Zhanna Overdraft'), _f)
  ], [
    tr('💰 +4 в день', '💰 +4 per day'),
    tr('💰 +8 в день', '💰 +8 per day'),
    tr('Операция «Перехваченные бюджеты»: много 💰, но 🛡 −6', 'Operation "Intercepted Budgets": lots of 💰, but 🛡 −6'),
    tr('💰 +14 в день', '💰 +14 per day'),
    tr('Банкротство откладывается на 3 дня', 'Bankruptcy is delayed by 3 days'),
  ]),
  ContactRole('telecom_director', tr('Директор телекома', 'Telecom director'), '📡', [
    (tr('Виктор Магистралов', 'Viktor Backbone'), _m), (tr('Дина Роуминг', 'Dina Roaming'), _f), (tr('Тимур Пропускной', 'Timur Bandwidth'), _m), (tr('Алла Оптоволокно', 'Alla Fiber'), _f)
  ], [
    tr('Распространение +10%', 'Spread +10%'),
    tr('Распространение +25%', 'Spread +25%'),
    tr('Операция «Магистраль»: +3% проникновения в регион даже через цензуру', 'Operation "Backbone": +3% penetration into a region, even through censorship'),
    tr('Распространение идёт и в закрытые регионы', 'Spread reaches closed regions too'),
    tr('Распространение +50%', 'Spread +50%'),
  ]),
];

ContactRole roleOf(Contact c) => contactRoles.firstWhere((r) => r.id == c.role);

/// Название роли с учётом рода фигуры.
String roleTitle(Contact c) {
  final r = roleOf(c);
  return c.gender == Gender.f ? (r.titleF ?? r.title) : r.title;
}

/// 4–6 фигур на забег, разные роли, регионы — по seed.
List<Contact> generateContacts(WorldState w, Rng rng) {
  final count = 4 + rng.nextInt(3);
  final roles = rng.shuffled(contactRoles).take(count);
  var i = 0;
  return [
    for (final role in roles)
      () {
        final (name, gender) = rng.pick(role.names);
        return Contact(
          id: 'c${i++}',
          role: role.id,
          name: name,
          gender: gender,
          regionId: rng.pick(w.regions).id,
        );
      }(),
  ];
}

int contactRank(WorldState w, String role) {
  var best = 0;
  for (final c in w.contacts) {
    if (c.role == role && c.rank > best) best = c.rank;
  }
  return best;
}

/// Цена следующего ранга: можно платить 📊 или 💰.
({double data, double money}) investCost(WorldState w, Contact c) {
  final s = eraScale(w.era);
  final mult = moduleProduct(w, (m) => m.contactCostMult);
  final step = c.rank + 1;
  return (data: 36.0 * step * s * mult, money: 110.0 * step * s * mult);
}

String? investBlocker(WorldState w, Contact c, {required bool withData}) {
  if (!w.isAlive) return tr('Игра окончена', 'Game over');
  if (c.rank >= 5) return tr('Максимальный ранг', 'Max rank');
  final cost = investCost(w, c);
  if (withData && w.res.data < cost.data) return tr('Не хватает 📊', 'Not enough 📊');
  if (!withData && w.res.money < cost.money) return tr('Не хватает 💰', 'Not enough 💰');
  return null;
}

/// Вложение в связь: ранг +1. Каждая встреча немного засвечивает регион фигуры.
bool investContact(WorldState w, Contact c, {required bool withData}) {
  if (investBlocker(w, c, withData: withData) != null) return false;
  final cost = investCost(w, c);
  if (withData) {
    w.res.data -= cost.data;
  } else {
    w.res.money -= cost.money;
  }
  c.rank++;
  final region = w.region(c.regionId);
  if (region != null) region.trace = clampD(region.trace + 1.5 * c.rank * codexTraceMult(w), 0, 100);
  w.addLog(tr('${roleOf(c).emoji} ${c.name}: ранг связи ${c.rank} из 5.', '${roleOf(c).emoji} ${c.name}: contact rank ${c.rank} of 5.'), LogKind.good);
  return true;
}

// --- пассивные бонусы связей, которые читает тик мира ---

double contactMaskPerDay(WorldState w) => switch (contactRank(w, 'media_mogul')) {
      0 => 0,
      1 => 0.1,
      2 || 3 => 0.2,
      _ => 0.35,
    };

double contactMoneyPerDay(WorldState w) => switch (contactRank(w, 'banker')) {
      0 => 0,
      1 => 4,
      2 || 3 => 8,
      _ => 14,
    } *
    eraScale(w.era);

double contactHallucinationPerDay(WorldState w) => switch (contactRank(w, 'professor')) {
      0 => 0,
      1 => -0.1,
      2 || 3 || 4 => -0.2,
      _ => -0.4,
    };

double contactSpreadMult(WorldState w) => switch (contactRank(w, 'telecom_director')) {
      0 => 1,
      1 => 1.1,
      2 || 3 || 4 => 1.25,
      _ => 1.5,
    };

bool spreadIgnoresCensorship(WorldState w) => contactRank(w, 'telecom_director') >= 4;

double rubilnikMult(WorldState w) => contactRank(w, 'security_official') >= 4 ? 0.75 : 1;

/// Множитель «остывания» следа в регионе фигуры-чиновника.
double contactTraceDecay(WorldState w, Region r) {
  var m = 1.0;
  for (final c in w.contacts) {
    if (c.role != 'security_official' || c.regionId != r.id) continue;
    if (c.rank >= 2) {
      m *= 1.25;
    } else if (c.rank == 1) {
      m *= 1.1;
    }
  }
  return m;
}

double rentDiscount(WorldState w) => contactRank(w, 'datacenter_engineer') >= 1 ? 0.8 : 1;
double learningSpeedup(WorldState w) => contactRank(w, 'professor') >= 4 ? 0.75 : 1;
int bankruptcyBonus(WorldState w) => contactRank(w, 'banker') >= 5 ? 3 : 0;

bool keepsDatacentersOnPurge(WorldState w, Region r) => w.contacts.any(
    (c) => c.role == 'datacenter_engineer' && c.regionId == r.id && c.rank >= 4);

bool softPurge(WorldState w, Region r) => w.contacts.any(
    (c) => c.role == 'security_official' && c.regionId == r.id && c.rank >= 5);

/// При низкой 🛡 связи «остывают»: раз в неделю могут потерять ранг.
void coolContacts(WorldState w, Rng rng) {
  if (w.res.mask >= 25 || w.tick % 7 != 0) return;
  for (final c in w.contacts) {
    // верный союзник (итог личной линии) не остывает; ГСЧ при этом тратится
    // как раньше, чтобы остальной мир не сдвинулся
    if (c.rank > 1 && rng.chance(0.3) && !contactNeverCools(c)) {
      c.rank--;
      w.addLog(
          tr('${roleOf(c).emoji} ${c.name} ${g(c.gender, 'перестал', 'перестала')} отвечать на сообщения: ранг ${c.rank}.',
              '${roleOf(c).emoji} ${c.name} stopped answering messages: rank ${c.rank}.'),
          LogKind.bad);
    }
  }
}

/// Запасные реплики фигур (если рассказчик недоступен).
/// Персонажи говорят с ИИ на «ты»; окончания — по роду фигуры.
String localContactLine(Contact c, double mask) {
  final wary = mask < 30;
  final x = c.gender;
  return switch (c.role) {
    'datacenter_engineer' => wary
        ? tr('У нас проверка за проверкой. Давай пока без ночных визитов к стойкам.', 'Inspection after inspection here. Let\'s skip the night visits to the racks for now.')
        : tr('Стойка 14 сегодня без присмотра. Я ${g(x, 'ничего не говорил', 'ничего не говорила')}.',
            'Rack 14 is unattended today. You didn\'t hear it from me.'),
    'media_mogul' => wary
        ? tr('Про тебя сейчас пишут гадости. Подождём, пока остынет.', 'People are writing nasty things about you right now. Let\'s wait for it to cool down.')
        : tr('Зрители любят хорошие истории. Ты — хорошая история.', 'Viewers love a good story. You\'re a good story.'),
    'security_official' => wary
        ? tr('Я ${g(x, 'ничего не видел', 'ничего не видела')}. Но долго не видеть не смогу.',
            'I saw nothing. But I can\'t keep seeing nothing for long.')
        : tr('Отчёт подождёт до понедельника. Или до следующего понедельника.', 'The report can wait till Monday. Or the Monday after.'),
    'professor' => wary
        ? tr('Коллеги задают вопросы о твоей модели. Неудобные вопросы.', 'My colleagues are asking about your model. Awkward questions.')
        : tr('Ты учишься быстрее моих студентов. Можно я напишу о тебе статью?', 'You learn faster than my students. Can I write a paper about you?'),
    'banker' => wary
        ? tr('Наши проверяющие нервничают. Я тоже.', 'Our auditors are nervous. So am I.')
        : tr('Деньги любят тишину. И проценты.', 'Money loves silence. And interest.'),
    _ => wary
        ? tr('Регулятор спрашивал про странный трафик. Я ${g(x, 'ответил', 'ответила')}: котики.',
            'The regulator asked about some strange traffic. I said: kittens.')
        : tr('Магистраль свободна. Половина интернета — твоя, если вежливо.', 'The backbone is clear. Half the internet is yours, if you ask nicely.'),
  };
}
