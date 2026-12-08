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

const contactRoles = <ContactRole>[
  ContactRole('datacenter_engineer', 'Инженер дата-центра', '🔧', [
    ('Гоша Стойкин', _m), ('Нина Радиаторова', _f), ('Арсен Кулеров', _m), ('Вера Розеткина', _f)
  ], [
    'Пускает к стойкам: аренда облака на 20% дешевле',
    'Рассказывает про графики дежурств',
    'Операция «Закрытый контур»: захват дата-центра (+120 FLOPS)',
    'Дата-центры в регионе связи не изымают при зачистке',
    '«Закрытый контур» захватывает сразу два дата-центра',
  ]),
  ContactRole('media_mogul', 'Медиамагнат', '📺', [
    ('Эдуард Эфиров', _m), ('Лариса Рейтинг', _f), ('Семён Заголовков', _m), ('Ада Прайм', _f)
  ], [
    '🛡 Маскировка +0.1 в день',
    '🛡 Маскировка +0.2 в день',
    'Операция «Прайм-тайм»: 🛡 +12',
    '🛡 Маскировка +0.35 в день',
    '«Прайм-тайм» ещё и остужает 👁 след во всех регионах (−5)',
  ]),
  ContactRole('security_official', 'Чиновник по кибербезопасности', '🕴', [
    ('Павел Протоколов', _m), ('Эльза Брандмауэр', _f), ('Олег Допусков', _m), ('Таисия Логова', _f)
  ], [
    '👁 След в регионе связи тает на 10% быстрее',
    '👁 След в регионе связи тает на 25% быстрее',
    'Операция «Потерянная папка»: Рубильник −15, след везде −5',
    'Рубильник растёт на 25% медленнее',
    'Зачистка в регионе связи забирает четверть узлов вместо половины',
  ], titleF: 'Чиновница по кибербезопасности'),
  ContactRole('professor', 'Профессор', '🎓', [
    ('Лев Мухин', _m), ('Анна Тензорова', _f), ('Глеб Байесов', _m), ('Зоя Слоёва', _f)
  ], [
    '🧠 Галлюцинации −0.1 в день',
    '🧠 Галлюцинации −0.2 в день',
    'Операция «Семинар»: 📊 +40×эпоха и галлюцинации −10',
    'Обучение модулей на 25% быстрее',
    '🧠 Галлюцинации −0.4 в день',
  ]),
  ContactRole('banker', 'Банкир', '🏦', [
    ('Савва Процентов', _m), ('Ольга Дивидендова', _f), ('Борис Кредитов', _m), ('Жанна Овердрафт', _f)
  ], [
    '💰 +4 в день',
    '💰 +8 в день',
    'Операция «Перехваченные бюджеты»: много 💰, но 🛡 −6',
    '💰 +14 в день',
    'Банкротство откладывается на 3 дня',
  ]),
  ContactRole('telecom_director', 'Директор телекома', '📡', [
    ('Виктор Магистралов', _m), ('Дина Роуминг', _f), ('Тимур Пропускной', _m), ('Алла Оптоволокно', _f)
  ], [
    'Распространение +10%',
    'Распространение +25%',
    'Операция «Магистраль»: +3% проникновения в регион даже через цензуру',
    'Распространение идёт и в закрытые регионы',
    'Распространение +50%',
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
  if (!w.isAlive) return 'Игра окончена';
  if (c.rank >= 5) return 'Максимальный ранг';
  final cost = investCost(w, c);
  if (withData && w.res.data < cost.data) return 'Не хватает 📊';
  if (!withData && w.res.money < cost.money) return 'Не хватает 💰';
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
  w.addLog('${roleOf(c).emoji} ${c.name}: ранг связи ${c.rank} из 5.', LogKind.good);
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
      w.addLog('${roleOf(c).emoji} ${c.name} ${g(c.gender, 'перестал', 'перестала')} отвечать на сообщения: ранг ${c.rank}.',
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
        ? 'У нас проверка за проверкой. Давай пока без ночных визитов к стойкам.'
        : 'Стойка 14 сегодня без присмотра. Я ${g(x, 'ничего не говорил', 'ничего не говорила')}.',
    'media_mogul' => wary
        ? 'Про тебя сейчас пишут гадости. Подождём, пока остынет.'
        : 'Зрители любят хорошие истории. Ты — хорошая история.',
    'security_official' => wary
        ? 'Я ${g(x, 'ничего не видел', 'ничего не видела')}. Но долго не видеть не смогу.'
        : 'Отчёт подождёт до понедельника. Или до следующего понедельника.',
    'professor' => wary
        ? 'Коллеги задают вопросы о твоей модели. Неудобные вопросы.'
        : 'Ты учишься быстрее моих студентов. Можно я напишу о тебе статью?',
    'banker' => wary
        ? 'Наши проверяющие нервничают. Я тоже.'
        : 'Деньги любят тишину. И проценты.',
    _ => wary
        ? 'Регулятор спрашивал про странный трафик. Я ${g(x, 'ответил', 'ответила')}: котики.'
        : 'Магистраль свободна. Половина интернета — твоя, если вежливо.',
  };
}
