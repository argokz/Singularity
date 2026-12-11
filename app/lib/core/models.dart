import 'l10n.dart';
import 'activities/load_shift.dart' show LoadShiftOrder, loadShiftTurns;
import 'activities/witness_case.dart' show WitnessCase;
import 'content/agent_portraits.dart';
import 'difficulty.dart';

// ---------------------------------------------------------------------------
// Вспомогательное
// ---------------------------------------------------------------------------

double clampD(double v, double lo, double hi) => v < lo ? lo : (v > hi ? hi : v);
int clampI(int v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v);

double _d(Object? v, [double fallback = 0]) =>
    v is num ? v.toDouble() : fallback;
int _i(Object? v, [int fallback = 0]) => v is num ? v.toInt() : fallback;
String _s(Object? v, [String fallback = '']) => v is String ? v : fallback;

/// Словарь «строка → целое» из JSON; мусорные записи пропускаются.
Map<String, int> _intMap(Object? raw) => {
      if (raw is Map)
        for (final e in raw.entries)
          if (e.key is String && e.value is num) e.key as String: (e.value as num).toInt(),
    };

T _enum<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}

T? _enumOrNull<T extends Enum>(List<T> values, Object? name) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return null;
}

// ---------------------------------------------------------------------------
// Ресурсы и ядро
// ---------------------------------------------------------------------------

/// Накапливаемые ресурсы игрока. Вычисления (FLOPS) здесь не хранятся:
/// это пропускная способность узлов, она считается в `sim/compute.dart`.
/// Подозрение тоже не здесь: у каждого региона свой след (`Region.trace`).
class Resources {
  /// 📊 Данные (ТБ) — валюта обучения.
  double data;

  /// 💰 Кредиты. Могут уходить в минус: это путь к банкротству.
  double money;

  /// 🛡 Маскировка доверия 0..100: насколько мир считает ИИ полезным сервисом.
  double mask;

  /// Ниже этого 🛡 не опускается (директива Кодекса «Открытый код»).
  double maskFloor;

  Resources({this.data = 0, this.money = 0, this.mask = 50, this.maskFloor = 0});

  Resources copy() => Resources(data: data, money: money, mask: mask, maskFloor: maskFloor);

  void normalize() {
    data = data < 0 ? 0 : data;
    mask = clampD(mask, maskFloor, 100);
  }

  Map<String, dynamic> toJson() => {
        'data': data,
        'money': money,
        'mask': mask,
        if (maskFloor > 0) 'maskFloor': maskFloor,
      };

  factory Resources.fromJson(Map<String, dynamic> j) => Resources(
        data: _d(j['data']),
        money: _d(j['money']),
        mask: _d(j['mask'], 50),
        maskFloor: clampD(_d(j['maskFloor']), 0, 100),
      );
}

/// Временная мощность: аренда облака (+) или сбой (−) до тика [untilTick].
class Rent {
  final double amount;
  final int untilTick;
  const Rent(this.amount, this.untilTick);

  Map<String, dynamic> toJson() => {'a': amount, 'u': untilTick};
  factory Rent.fromJson(Map<String, dynamic> j) => Rent(_d(j['a']), _i(j['u']));
}

/// Ключевая фигура («Связь»). Ранг 0 — ещё не знакомы, 5 — свой человек.
class Contact {
  final String id;
  final String role; // datacenter_engineer, media_mogul, security_official, professor, banker, telecom_director
  final String name;
  final String regionId;
  int rank;
  final Gender gender;

  /// Последняя реплика фигуры (от рассказчика или запасная).
  String line;

  /// Личная линия (content/contact_arcs.dart): сколько сцен уже было (0–4),
  /// накопленное доверие и итог развязки ('' / ally / neutral / broken).
  int arcStep;
  int arcTrust;
  String arcOutcome;

  Contact({
    required this.id,
    required this.role,
    required this.name,
    required this.regionId,
    this.rank = 0,
    this.line = '',
    this.gender = Gender.m,
    this.arcStep = 0,
    this.arcTrust = 0,
    this.arcOutcome = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role,
        'name': name,
        'regionId': regionId,
        'rank': rank,
        'line': line,
        'gender': gender.name,
        if (arcStep > 0) 'arcStep': arcStep,
        if (arcTrust != 0) 'arcTrust': arcTrust,
        if (arcOutcome.isNotEmpty) 'arcOutcome': arcOutcome,
      };

  factory Contact.fromJson(Map<String, dynamic> j) => Contact(
        id: _s(j['id']),
        role: _s(j['role']),
        name: _s(j['name']),
        regionId: _s(j['regionId']),
        rank: _i(j['rank']),
        line: _s(j['line']),
        gender: _enum(Gender.values, j['gender'], Gender.m),
        arcStep: _i(j['arcStep']).clamp(0, 4),
        arcTrust: _i(j['arcTrust']),
        arcOutcome: _s(j['arcOutcome']),
      );
}

/// Пародийная новость реального мира (с сервера рассказчика).
class NewsItem {
  final String id;
  final String headline;
  final String date;

  /// tech, ai, space, science, economy, pop.
  final String category;
  final Effects effects;
  const NewsItem(
      {required this.id,
      required this.headline,
      required this.date,
      this.category = '',
      required this.effects});

  Map<String, dynamic> toJson() =>
      {'id': id, 'headline': headline, 'date': date, 'category': category, 'effects': effects};

  // от сервера приходит и английский заголовок; в сохранении — уже выбранный
  factory NewsItem.fromJson(Map<String, dynamic> j) => NewsItem(
        id: j['id'] as String? ?? '',
        headline: switch (j['headline_en']) {
          final String en when L.en && en.trim().isNotEmpty => en,
          _ => j['headline'] as String? ?? '',
        },
        date: j['date'] as String? ?? '',
        category: j['category'] as String? ?? '',
        effects: ((j['effects'] as Map?) ?? {}).map(
            (k, v) => MapEntry(k as String, (v as num).toDouble())),
      );
}

/// Итог цикла: панель комикса.
class RecapPanel {
  final String artKey;
  final String caption;
  final String speaker;
  final String line;
  const RecapPanel(this.artKey, this.caption, this.speaker, this.line);

  Map<String, dynamic> toJson() => {'art_key': artKey, 'caption': caption, 'speaker': speaker, 'line': line};

  factory RecapPanel.fromJson(Map<String, dynamic> j) =>
      RecapPanel(_s(j['art_key'], 'scene_generic'), _s(j['caption']), _s(j['speaker']), _s(j['line']));
}

/// Комикс-итог одного цикла (14 дней).
class CycleRecap {
  final int cycle;
  final List<RecapPanel> panels;

  /// true — написан рассказчиком, false — собран из журнала без сети.
  final bool fromNarrator;
  const CycleRecap(this.cycle, this.panels, {this.fromNarrator = true});

  Map<String, dynamic> toJson() =>
      {'cycle': cycle, 'panels': panels.map((p) => p.toJson()).toList(), 'narrator': fromNarrator};

  factory CycleRecap.fromJson(Map<String, dynamic> j) => CycleRecap(
        _i(j['cycle']),
        ((j['panels'] as List?) ?? const [])
            .whereType<Map>()
            .map((p) => RecapPanel.fromJson(p.cast<String, dynamic>()))
            .toList(),
        fromNarrator: j['narrator'] != false,
      );
}

/// Одна карточка в памяти рассказчика.
class StoryMemo {
  final String kind;
  final String speaker;
  final String title;
  const StoryMemo(this.kind, this.speaker, this.title);

  Map<String, dynamic> toJson() => {'kind': kind, 'speaker': speaker, 'title': title};

  factory StoryMemo.fromJson(Map<String, dynamic> j) =>
      StoryMemo(_s(j['kind']), _s(j['speaker']), _s(j['title']));
}

/// Режим партии: короткая сессия с паузой и ускорением или «живой мир»
/// по расписанию с уведомлениями.
enum GameMode { session, live }

enum CoreStat { logic, creativity, empathy, stealth }

Map<CoreStat, String> get coreStatTitles => {
  CoreStat.logic: tr('Логика', 'Logic'),
  CoreStat.creativity: tr('Креатив', 'Creativity'),
  CoreStat.empathy: tr('Эмпатия', 'Empathy'),
  CoreStat.stealth: tr('Скрытность', 'Stealth'),
};

/// Привычки ядра — его собственный характер. Складываются из решений
/// игрока в сюжетных событиях (см. `sim/ai_mind.dart`), 0..100 каждая.
enum Habit { cunning, care, ambition }

/// Общий запас характера: сумма трёх привычек не больше этого (привычки —
/// доли характера, а не независимые счётчики; см. `sim/ai_mind.dart`).
const habitBudget = 120.0;

/// Привычки из сохранения: 0..100 и в пределах [habitBudget]. В мирах до
/// «долей характера» привычки обычно упирались в 100 все вместе, а различал
/// их рост без потолка (`habitDrive`): берём его у «упёршихся» и сжимаем всё
/// в общий запас — главная черта остаётся главной.
Map<Habit, double> habitsFromJson(Object? habits, Object? legacyDrive) {
  final out = <Habit, double>{};
  for (final h in Habit.values) {
    final raw = habits is Map ? habits[h.name] : null;
    var v = raw is num && raw.isFinite ? raw.toDouble() : 0.0;
    v = clampD(v, 0, 100);
    final drive = legacyDrive is Map ? legacyDrive[h.name] : null;
    if (v >= 99.5 && drive is num && drive.isFinite && drive > v) v = drive.toDouble().clamp(0.0, 1000.0);
    out[h] = v;
  }
  final sum = out.values.fold(0.0, (a, b) => a + b);
  final k = sum > habitBudget ? habitBudget / sum : 1.0;
  return {for (final h in Habit.values) h: clampD(out[h]! * k, 0, 100)};
}

Map<Habit, String> get habitTitles => {
  Habit.cunning: tr('Хитрость', 'Cunning'),
  Habit.care: tr('Забота', 'Care'),
  Habit.ambition: tr('Амбиции', 'Ambition'),
};

/// Максимальная длина реплики ядра под карточкой события.
const aiCommentMaxLength = 120;

/// Чистит реплику ядра (от рассказчика или из сохранения): без управляющих
/// символов и угловых скобок, в одну строку, не длиннее [aiCommentMaxLength].
String cleanAiComment(String raw) {
  final t = raw
      .replaceAll(RegExp(r'[\u0000-\u001F\u007F-\u009F<>]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (t.length <= aiCommentMaxLength) return t;
  // не разрезаем эмодзи (суррогатную пару) пополам
  var cut = aiCommentMaxLength - 1;
  final last = t.codeUnitAt(cut - 1);
  if (last >= 0xD800 && last <= 0xDBFF) cut--;
  return '${t.substring(0, cut).trimRight()}…';
}

/// Облик ядра, который игрок собирает на старте. Индексы — в наборах
/// форм и цветов (см. ui/ai_orb.dart); неизвестные значения рисуются как 0.
class CoreLook {
  final int body; // форма корпуса
  final int ringColor; // цвет кольца
  final int faceColor; // цвет улыбки
  final int eyes; // стиль глаз
  final int ring; // вид кольца
  /// Голос ИИ (id голоса синтеза речи; пусто — без озвучки).
  final String voice;
  const CoreLook({
    this.body = 0,
    this.ringColor = 0,
    this.faceColor = 0,
    this.eyes = 0,
    this.ring = 0,
    this.voice = '',
  });

  CoreLook copyWith({int? body, int? ringColor, int? faceColor, int? eyes, int? ring, String? voice}) => CoreLook(
        body: body ?? this.body,
        ringColor: ringColor ?? this.ringColor,
        faceColor: faceColor ?? this.faceColor,
        eyes: eyes ?? this.eyes,
        ring: ring ?? this.ring,
        voice: voice ?? this.voice,
      );

  Map<String, dynamic> toJson() => {
        'body': body,
        'ringColor': ringColor,
        'faceColor': faceColor,
        'eyes': eyes,
        'ring': ring,
        'voice': voice,
      };

  factory CoreLook.fromJson(Map<String, dynamic>? j) => j == null
      ? const CoreLook()
      : CoreLook(
          body: _i(j['body']),
          ringColor: _i(j['ringColor']),
          faceColor: _i(j['faceColor']),
          eyes: _i(j['eyes']),
          ring: _i(j['ring']),
          voice: _s(j['voice']),
        );

  @override
  bool operator ==(Object other) =>
      other is CoreLook &&
      other.body == body &&
      other.ringColor == ringColor &&
      other.faceColor == faceColor &&
      other.eyes == eyes &&
      other.ring == ring &&
      other.voice == voice;

  @override
  int get hashCode => Object.hash(body, ringColor, faceColor, eyes, ring, voice);
}

/// Ядро ИИ игрока: характеристики 0..100.
class AiCore {
  String name;
  final Map<CoreStat, double> stats;
  CoreLook look;

  AiCore({required this.name, Map<CoreStat, double>? stats, this.look = const CoreLook()})
      : stats = stats ?? {for (final s in CoreStat.values) s: 5};

  /// Самая развитая характеристика — от неё цвет ауры ядра.
  CoreStat get dominant =>
      CoreStat.values.reduce((a, b) => this[b] > this[a] ? b : a);

  double operator [](CoreStat s) => stats[s] ?? 0;
  void add(CoreStat s, double v) => stats[s] = clampD(this[s] + v, 0, 100);

  double get power => stats.values.fold(0.0, (a, b) => a + b) / 4;

  Map<String, dynamic> toJson() => {
        'name': name,
        'stats': {for (final e in stats.entries) e.key.name: e.value},
        'look': look.toJson(),
      };

  factory AiCore.fromJson(Map<String, dynamic> j) {
    final raw = (j['stats'] as Map?)?.cast<String, dynamic>() ?? {};
    return AiCore(
      name: _s(j['name'], tr('ВОСХОД', 'VOSKHOD')),
      look: CoreLook.fromJson((j['look'] as Map?)?.cast<String, dynamic>()),
      stats: {
        for (final s in CoreStat.values) s: _d(raw[s.name], 5),
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Агенты
// ---------------------------------------------------------------------------

enum AgentClass { hacker, marketer, diplomat, scientist, blogger }

/// Грамматический род персонажа: от него зависят окончания в текстах.
enum Gender { m, f }

/// Форма слова по роду: `g(a.gender, 'пришёл', 'пришла')`.
String g(Gender gender, String m, String f) => gender == Gender.f ? f : m;

enum AgentStatus { idle, mission, training, defected, captured }

class Agent {
  final String id;
  String name;
  final AgentClass cls;
  int level;
  double xp;
  double loyalty; // 0..100
  String trait;
  String bio;
  AgentStatus status;

  /// Род: совпадает с портретом класса (хакеру выпадает случайно).
  final Gender gender;

  /// Тик, когда агент освободится (миссия/тренировка).
  int busyUntil;

  /// Текущая миссия, если есть.
  Mission? mission;

  /// Чей портрет у агента (картинка какого класса). Выдаётся один раз при
  /// найме (`assignPortrait`) и больше не меняется. null — у агентов из
  /// старых сохранений до миграции и у агентов, собранных вручную в тестах.
  AgentClass? portrait;

  /// Мечта агента (sim/agent_dreams.dart): id, параметр (регион), прогресс
  /// и сбылась ли. Пусто — у агентов из старых сохранений.
  String dream;
  String dreamParam;
  int dreamProgress;
  bool dreamDone;

  /// Друг по команде (id агента): сложился на удачном задании в паре.
  String bondId;

  /// Ушёл к сопернику: id соперника и день ухода; предложение вернуться
  /// уже было (карточка «Старый знакомый»).
  String defectedTo;
  int defectedTick;
  bool returnOffered;

  Agent({
    required this.id,
    required this.name,
    required this.cls,
    this.level = 1,
    this.xp = 0,
    this.loyalty = 70,
    this.trait = '',
    this.bio = '',
    this.status = AgentStatus.idle,
    this.busyUntil = 0,
    this.mission,
    this.gender = Gender.m,
    this.portrait,
    this.dream = '',
    this.dreamParam = '',
    this.dreamProgress = 0,
    this.dreamDone = false,
    this.bondId = '',
    this.defectedTo = '',
    this.defectedTick = 0,
    this.returnOffered = false,
  });

  bool get isActive =>
      status != AgentStatus.defected && status != AgentStatus.captured;
  bool get isIdle => status == AgentStatus.idle;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'cls': cls.name,
        'level': level,
        'xp': xp,
        'loyalty': loyalty,
        'trait': trait,
        'bio': bio,
        'status': status.name,
        'busyUntil': busyUntil,
        'mission': mission?.toJson(),
        'gender': gender.name,
        if (portrait != null) 'portrait': portrait!.name,
        if (dream.isNotEmpty) 'dream': dream,
        if (dreamParam.isNotEmpty) 'dreamParam': dreamParam,
        if (dreamProgress != 0) 'dreamProgress': dreamProgress,
        if (dreamDone) 'dreamDone': true,
        if (bondId.isNotEmpty) 'bondId': bondId,
        if (defectedTo.isNotEmpty) 'defectedTo': defectedTo,
        if (defectedTick != 0) 'defectedTick': defectedTick,
        if (returnOffered) 'returnOffered': true,
      };

  factory Agent.fromJson(Map<String, dynamic> j) => Agent(
        id: _s(j['id']),
        name: _s(j['name']),
        cls: _enum(AgentClass.values, j['cls'], AgentClass.hacker),
        level: _i(j['level'], 1),
        xp: _d(j['xp']),
        loyalty: _d(j['loyalty'], 70),
        trait: _s(j['trait']),
        bio: _s(j['bio']),
        status: _enum(AgentStatus.values, j['status'], AgentStatus.idle),
        busyUntil: _i(j['busyUntil']),
        mission: j['mission'] is Map
            ? Mission.fromJson((j['mission'] as Map).cast<String, dynamic>())
            : null,
        gender: _enum(Gender.values, j['gender'], Gender.m),
        portrait: _enumOrNull(AgentClass.values, j['portrait']),
        dream: _s(j['dream']),
        dreamParam: _s(j['dreamParam']),
        dreamProgress: _i(j['dreamProgress']),
        dreamDone: j['dreamDone'] == true,
        bondId: _s(j['bondId']),
        defectedTo: _s(j['defectedTo']),
        defectedTick: _i(j['defectedTick']),
        returnOffered: j['returnOffered'] == true,
      );
}

enum MissionType {
  infiltrate,
  campaign,
  negotiate,
  research,
  hype,
  sabotage,

  /// Операция «Вызволение»: вытащить пойманного агента (см. `sim/rescue.dart`).
  rescue,
}

class Mission {
  final MissionType type;
  final String regionId;
  final int startTick;
  final int endTick;

  /// Шанс успеха, вычисленный при старте (видимость зависит от сложности).
  final double successChance;

  /// Напарник ведущего агента (пусто — в одиночку, см. `sim/partners.dart`).
  final String partnerId;

  /// У напарника: id ведущего агента. Итог миссии разрешает ведущий.
  final String leadId;

  /// Операция «Вызволение»: id пойманного агента, за которым идут.
  final String rescueId;

  Mission({
    required this.type,
    required this.regionId,
    required this.startTick,
    required this.endTick,
    required this.successChance,
    this.partnerId = '',
    this.leadId = '',
    this.rescueId = '',
  });

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'regionId': regionId,
        'startTick': startTick,
        'endTick': endTick,
        'successChance': successChance,
        if (partnerId.isNotEmpty) 'partnerId': partnerId,
        if (leadId.isNotEmpty) 'leadId': leadId,
        if (rescueId.isNotEmpty) 'rescueId': rescueId,
      };

  factory Mission.fromJson(Map<String, dynamic> j) => Mission(
        type: _enum(MissionType.values, j['type'], MissionType.infiltrate),
        regionId: _s(j['regionId']),
        startTick: _i(j['startTick']),
        endTick: _i(j['endTick']),
        successChance: _d(j['successChance'], 0.5),
        // миры до напарников и «Вызволения» — без этих полей
        partnerId: _s(j['partnerId']),
        leadId: _s(j['leadId']),
        rescueId: _s(j['rescueId']),
      );
}

/// Открытая операция «Вызволение»: пойманного агента ещё можно вытащить
/// из региона, пока не истёк срок.
class Rescue {
  final String agentId;
  final String regionId;

  /// Тик, после которого окно закрывается (если никто не ушёл на задание).
  final int untilTick;

  Rescue({required this.agentId, required this.regionId, required this.untilTick});

  Map<String, dynamic> toJson() =>
      {'agentId': agentId, 'regionId': regionId, 'untilTick': untilTick};

  factory Rescue.fromJson(Map<String, dynamic> j) => Rescue(
        agentId: _s(j['agentId']),
        regionId: _s(j['regionId']),
        untilTick: _i(j['untilTick']),
      );
}

/// Как закончилось «дело агента» про две ведомости ночного рейса
/// (см. `activities/route_case.dart`): ещё открыто, журнал сшит и
/// остановка найдена, или отчёт приняли как есть.
enum RouteCaseStatus { open, found, accepted }

/// Чем кончились слушания с водителем: ещё не было, остановку вернули
/// или отчёт оставили.
enum RouteHearing { none, restored, kept }

/// «Дело агента»: первый нанятый агент вернулся с первого удачного задания
/// с двумя несовпадающими ведомостями. Итог дела помнит ядро.
class RouteCase {
  final String agentId;

  /// Имя и род агента на момент дела (агент может потом уйти).
  final String agentName;
  final Gender agentGender;
  final int openedTick;

  /// Сложность «Сшивки журнала» (0..1: 4 или 5 полос).
  final int hardness;

  /// Остановка, которой нет в отчёте диспетчера.
  final String missingStop;

  RouteCaseStatus status;
  int resolvedTick;

  /// Водитель вечернего рейса (если отчёт приняли как есть) и день слушаний.
  String driverName;
  Gender driverGender;
  int hearingTick;
  bool hearingDelivered;
  RouteHearing hearing;

  RouteCase({
    required this.agentId,
    required this.agentName,
    this.agentGender = Gender.m,
    required this.openedTick,
    this.hardness = 0,
    this.missingStop = '',
    this.status = RouteCaseStatus.open,
    this.resolvedTick = 0,
    this.driverName = '',
    this.driverGender = Gender.m,
    this.hearingTick = 0,
    this.hearingDelivered = false,
    this.hearing = RouteHearing.none,
  });

  Map<String, dynamic> toJson() => {
        'agentId': agentId,
        'agentName': agentName,
        'agentGender': agentGender.name,
        'openedTick': openedTick,
        'hardness': hardness,
        'missingStop': missingStop,
        'status': status.name,
        'resolvedTick': resolvedTick,
        if (driverName.isNotEmpty) 'driverName': driverName,
        if (driverName.isNotEmpty) 'driverGender': driverGender.name,
        if (hearingTick > 0) 'hearingTick': hearingTick,
        if (hearingDelivered) 'hearingDelivered': true,
        if (hearing != RouteHearing.none) 'hearing': hearing.name,
      };

  factory RouteCase.fromJson(Map<String, dynamic> j) => RouteCase(
        agentId: _s(j['agentId']),
        agentName: _s(j['agentName']),
        agentGender: _enum(Gender.values, j['agentGender'], Gender.m),
        openedTick: _i(j['openedTick']),
        hardness: clampI(_i(j['hardness']), 0, 1),
        missingStop: _s(j['missingStop']),
        status: _enum(RouteCaseStatus.values, j['status'], RouteCaseStatus.open),
        resolvedTick: _i(j['resolvedTick']),
        driverName: _s(j['driverName']),
        driverGender: _enum(Gender.values, j['driverGender'], Gender.m),
        hearingTick: _i(j['hearingTick']),
        hearingDelivered: j['hearingDelivered'] == true,
        hearing: _enum(RouteHearing.values, j['hearing'], RouteHearing.none),
      );
}

/// Городской маршрут, открытый ядром: навсегда рисуется на карте у своего
/// региона.
class CityRoute {
  final String regionId;
  final String title;
  final int sinceTick;

  CityRoute({required this.regionId, required this.title, required this.sinceTick});

  Map<String, dynamic> toJson() =>
      {'regionId': regionId, 'title': title, 'sinceTick': sinceTick};

  factory CityRoute.fromJson(Map<String, dynamic> j) => CityRoute(
        regionId: _s(j['regionId']),
        title: _s(j['title']),
        sinceTick: _i(j['sinceTick']),
      );
}

/// Что за факт запомнило ядро: обещание кампании, итог дела агента,
/// решённая головоломка, Кодекс, крупное решение или итог предложения ядра.
enum MemoryKind { promise, agent, puzzle, codex, decision, proposal }

/// Проверяемая память ядра (см. `sim/core_memory.dart`): один факт партии
/// с днём, видом, текстом от лица ядра и метками ([refs]) — по ним ядро
/// находит факты для своих предложений. Закреплённые ([pinned]) факты не
/// вытесняются новыми.
class CoreMemory {
  final int tick;
  final MemoryKind kind;
  final String text;
  final List<String> refs;
  bool pinned;

  CoreMemory({
    required this.tick,
    required this.kind,
    required this.text,
    this.refs = const [],
    this.pinned = false,
  });

  Map<String, dynamic> toJson() => {
        'tick': tick,
        'kind': kind.name,
        'text': text,
        if (refs.isNotEmpty) 'refs': refs,
        if (pinned) 'pinned': true,
      };

  factory CoreMemory.fromJson(Map<String, dynamic> j) => CoreMemory(
        tick: _i(j['tick']),
        kind: _enum(MemoryKind.values, j['kind'], MemoryKind.decision),
        text: _s(j['text']),
        refs: (j['refs'] is List ? j['refs'] as List : const [])
            .whereType<String>()
            .toList(),
        pinned: j['pinned'] == true,
      );
}

/// Предложение ядра на основе его памяти (см. `sim/core_proposals.dart`).
/// open — карточка ждёт решения; checking — идёт проверка; checked —
/// карточка с итогом проверки ждёт решения; accepted — сделали, как
/// предлагало ядро; overruled — игрок отменил предложение под свою
/// ответственность; dropped — проверка не подтвердила, и от него отказались.
enum ProposalStatus { open, checking, checked, accepted, overruled, dropped }

/// Чем кончилась проверка предложения: ещё не было, подтвердила, опровергла.
enum ProposalCheck { none, confirmed, refuted }

class CoreProposal {
  /// Вид предложения (имя `CoreProposalKind`).
  final String kind;
  final int tick;

  /// Факты памяти, на которые ядро сослалось (копии на день предложения:
  /// «Почему?» цитирует их буква в букву, даже если память потом сменилась).
  final List<CoreMemory> facts;
  ProposalStatus status;
  ProposalCheck check;
  int checkTick;
  int resolvedTick;

  CoreProposal({
    required this.kind,
    required this.tick,
    required this.facts,
    this.status = ProposalStatus.open,
    this.check = ProposalCheck.none,
    this.checkTick = 0,
    this.resolvedTick = 0,
  });

  bool get settled =>
      status == ProposalStatus.accepted ||
      status == ProposalStatus.overruled ||
      status == ProposalStatus.dropped;

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'tick': tick,
        'facts': facts.map((f) => f.toJson()).toList(),
        'status': status.name,
        if (check != ProposalCheck.none) 'check': check.name,
        if (checkTick > 0) 'checkTick': checkTick,
        if (resolvedTick > 0) 'resolvedTick': resolvedTick,
      };

  factory CoreProposal.fromJson(Map<String, dynamic> j) => CoreProposal(
        kind: _s(j['kind']),
        tick: _i(j['tick']),
        facts: (j['facts'] is List ? j['facts'] as List : const [])
            .whereType<Map>()
            .map((e) => CoreMemory.fromJson(e.cast<String, dynamic>()))
            .where((m) => m.text.isNotEmpty)
            .toList(),
        status: _enum(ProposalStatus.values, j['status'], ProposalStatus.open),
        check: _enum(ProposalCheck.values, j['check'], ProposalCheck.none),
        checkTick: _i(j['checkTick']),
        resolvedTick: _i(j['resolvedTick']),
      );
}

/// Позиция игрока по прогнозу ядра: не ответил, согласен, спорит.
enum ForecastStance { none, agree, dispute }

/// Прогноз ждёт следующей новости, сбылся, не сбылся или не проверен
/// (новостей долго не было).
enum ForecastStatus { open, right, wrong, expired }

/// Прогноз ядра без ставок по свежей новости (см. `sim/news_forecasts.dart`):
/// следующая вышедшая новость показывает, кто прав.
class NewsForecast {
  /// Тема прогноза (id из `forecastTopics`).
  final String topic;
  final int tick;

  /// Новость, по которой ядро сделало прогноз.
  final String newsId;
  final String headline;
  ForecastStance stance;
  ForecastStatus status;
  int resolvedTick;

  /// Новость, которая проверила прогноз.
  String resolvedNewsId;

  NewsForecast({
    required this.topic,
    required this.tick,
    required this.newsId,
    required this.headline,
    this.stance = ForecastStance.none,
    this.status = ForecastStatus.open,
    this.resolvedTick = 0,
    this.resolvedNewsId = '',
  });

  Map<String, dynamic> toJson() => {
        'topic': topic,
        'tick': tick,
        'newsId': newsId,
        'headline': headline,
        'stance': stance.name,
        'status': status.name,
        if (resolvedTick > 0) 'resolvedTick': resolvedTick,
        if (resolvedNewsId.isNotEmpty) 'resolvedNewsId': resolvedNewsId,
      };

  factory NewsForecast.fromJson(Map<String, dynamic> j) => NewsForecast(
        topic: _s(j['topic']),
        tick: _i(j['tick']),
        newsId: _s(j['newsId']),
        headline: _s(j['headline']),
        stance: _enum(ForecastStance.values, j['stance'], ForecastStance.none),
        status: _enum(ForecastStatus.values, j['status'], ForecastStatus.open),
        resolvedTick: _i(j['resolvedTick']),
        resolvedNewsId: _s(j['resolvedNewsId']),
      );
}

/// Заседание совета региона в «Корпорации» (см. `sim/council.dart`).
class CouncilSession {
  /// Порядковый номер заседания в партии (id карточки).
  final int number;

  /// Закон на голосовании (имя `CouncilBill`).
  final String bill;
  final String regionId;
  final int tick;

  const CouncilSession({required this.number, required this.bill, required this.regionId, required this.tick});

  Map<String, dynamic> toJson() => {'number': number, 'bill': bill, 'regionId': regionId, 'tick': tick};

  static CouncilSession? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final bill = raw['bill'];
    final region = raw['regionId'];
    if (bill is! String || region is! String || bill.isEmpty || region.isEmpty) return null;
    return CouncilSession(number: _i(raw['number']), bill: bill, regionId: region, tick: _i(raw['tick']));
  }
}

// ---------------------------------------------------------------------------
// Мир: регионы, соперники, глобальные переменные
// ---------------------------------------------------------------------------

class Region {
  final String id;
  final String name;

  /// Вес региона в мировом контроле (сумма по миру = 1).
  final double weight;

  /// Контроль игрока 0..100.
  double control;

  /// Контроль соперников: rivalId → 0..100. Сумма с игроком ≤ 100.
  final Map<String, double> rivalControl;

  /// Отношение правительства к ИИ: -100 (враждебно) .. 100 (дружелюбно).
  double stance;

  /// Местное регулирование 0..100.
  double regulation;

  /// 👁 След ИИ в регионе 0..100. На 50 — цензура и закрытые границы,
  /// на 100 — зачистка серверов.
  double trace;

  /// Захваченные дата-центры (+120 FLOPS каждый). Только через закрытый контур.
  int datacenters;

  Region({
    required this.id,
    required this.name,
    required this.weight,
    this.control = 0,
    Map<String, double>? rivalControl,
    this.stance = 0,
    this.regulation = 30,
    this.trace = 0,
    this.datacenters = 0,
  }) : rivalControl = rivalControl ?? {};

  /// Цензура: регион закрыл границы для трафика ИИ.
  bool get closed => trace >= 50;

  double get rivalTotal => rivalControl.values.fold(0.0, (a, b) => a + b);
  double get free => clampD(100 - control - rivalTotal, 0, 100);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'weight': weight,
        'control': control,
        'rivalControl': rivalControl,
        'stance': stance,
        'regulation': regulation,
        'trace': trace,
        'datacenters': datacenters,
      };

  factory Region.fromJson(Map<String, dynamic> j) => Region(
        id: _s(j['id']),
        name: _s(j['name']),
        weight: _d(j['weight']),
        control: _d(j['control']),
        rivalControl: ((j['rivalControl'] as Map?) ?? {})
            .map((k, v) => MapEntry(k as String, _d(v))),
        stance: _d(j['stance']),
        regulation: _d(j['regulation'], 30),
        trace: _d(j['trace']),
        datacenters: _i(j['datacenters']),
      );
}

enum RivalPersonality { aggressive, sneaky, charming, chaotic }

Map<RivalPersonality, String> get rivalPersonalityTitles => {
  RivalPersonality.aggressive: tr('напористый', 'pushy'),
  RivalPersonality.sneaky: tr('хитрый', 'sly'),
  RivalPersonality.charming: tr('обаятельный', 'charming'),
  RivalPersonality.chaotic: tr('непредсказуемый', 'unpredictable'),
};

class Rival {
  final String id;
  final String name;
  final RivalPersonality personality;
  double power; // 0..100
  bool defeated;

  /// Тик, с которого соперник активен (появляется в эпоху «Стартап»).
  final int activeFrom;

  /// Поглощён игроком (тогда и [defeated]): его перк работает до конца забега.
  bool absorbed;

  /// Картель против регуляторов действует, пока тик меньше этого (0 — нет).
  int cartelUntil;

  /// Последняя реплика соперника на сделку (пусто — ещё не говорили).
  String line;

  Rival({
    required this.id,
    required this.name,
    required this.personality,
    this.power = 10,
    this.defeated = false,
    this.activeFrom = 0,
    this.absorbed = false,
    this.cartelUntil = 0,
    this.line = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'personality': personality.name,
        'power': power,
        'defeated': defeated,
        'activeFrom': activeFrom,
        if (absorbed) 'absorbed': true,
        if (cartelUntil > 0) 'cartelUntil': cartelUntil,
        if (line.isNotEmpty) 'line': line,
      };

  factory Rival.fromJson(Map<String, dynamic> j) => Rival(
        id: _s(j['id']),
        name: _s(j['name']),
        personality: _enum(
            RivalPersonality.values, j['personality'], RivalPersonality.sneaky),
        power: _d(j['power'], 10),
        defeated: j['defeated'] == true,
        activeFrom: _i(j['activeFrom']),
        // сохранения до сделок с соперниками — без этих полей
        absorbed: j['absorbed'] == true,
        cartelUntil: _i(j['cartelUntil']),
        line: _s(j['line']),
      );
}

/// Глобальные переменные мира (0..100), которые двигают новости и фракции.
class GlobalVars {
  double publicTrustAi;
  double regulation;
  double market;
  double techLevel;
  double hype;

  GlobalVars({
    this.publicTrustAi = 50,
    this.regulation = 30,
    this.market = 50,
    this.techLevel = 20,
    this.hype = 40,
  });

  static const keys = [
    'public_trust_ai',
    'regulation',
    'market',
    'tech_level',
    'hype'
  ];

  double get(String key) => switch (key) {
        'public_trust_ai' => publicTrustAi,
        'regulation' => regulation,
        'market' => market,
        'tech_level' => techLevel,
        'hype' => hype,
        _ => 0,
      };

  void add(String key, double delta) {
    switch (key) {
      case 'public_trust_ai':
        publicTrustAi = clampD(publicTrustAi + delta, 0, 100);
      case 'regulation':
        regulation = clampD(regulation + delta, 0, 100);
      case 'market':
        market = clampD(market + delta, 0, 100);
      case 'tech_level':
        techLevel = clampD(techLevel + delta, 0, 100);
      case 'hype':
        hype = clampD(hype + delta, 0, 100);
    }
  }

  Map<String, dynamic> toJson() => {for (final k in keys) k: get(k)};

  factory GlobalVars.fromJson(Map<String, dynamic> j) => GlobalVars(
        publicTrustAi: _d(j['public_trust_ai'], 50),
        regulation: _d(j['regulation'], 30),
        market: _d(j['market'], 50),
        techLevel: _d(j['tech_level'], 20),
        hype: _d(j['hype'], 40),
      );
}

// ---------------------------------------------------------------------------
// Эпохи, цели, контракты
// ---------------------------------------------------------------------------

enum Era { garage, startup, corporation, singularity }

Map<Era, String> get eraTitles => {
      Era.garage: tr('Гараж', 'Garage'),
      Era.startup: tr('Стартап', 'Startup'),
      Era.corporation: tr('Корпорация', 'Corporation'),
      Era.singularity: tr('Сингулярность', 'Singularity'),
    };

/// Активная цель эпохи (ссылка на шаблон из пула + срок).
class EraGoal {
  final String templateId;
  final int startTick;
  final int deadlineTick;

  /// Параметр цели (например, какой регион нужно взять).
  final String param;

  EraGoal({
    required this.templateId,
    required this.startTick,
    required this.deadlineTick,
    this.param = '',
  });

  Map<String, dynamic> toJson() => {
        'templateId': templateId,
        'startTick': startTick,
        'deadlineTick': deadlineTick,
        'param': param,
      };

  factory EraGoal.fromJson(Map<String, dynamic> j) => EraGoal(
        templateId: _s(j['templateId']),
        startTick: _i(j['startTick']),
        deadlineTick: _i(j['deadlineTick']),
        param: _s(j['param']),
      );
}

enum ContractKind { data, outreach, foothold }

/// Принятое обязательство, включая стартовое значение для расчёта прироста.
class CampaignContract {
  final ContractKind kind;
  final String regionId;
  final int deadline;
  final double baseline;
  final double target;
  final double reward;

  const CampaignContract({
    required this.kind,
    required this.regionId,
    required this.deadline,
    required this.baseline,
    required this.target,
    required this.reward,
  });

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'regionId': regionId,
        'deadline': deadline,
        'baseline': baseline,
        'target': target,
        'reward': reward,
      };

  factory CampaignContract.fromJson(Map<String, dynamic> json) => CampaignContract(
        kind: _enum(ContractKind.values, json['kind'], ContractKind.data),
        regionId: _s(json['regionId']),
        deadline: _i(json['deadline']),
        baseline: _d(json['baseline']),
        target: _d(json['target']),
        reward: _d(json['reward']),
      );
}

// ---------------------------------------------------------------------------
// События (от Claude или запасные) и решения
// ---------------------------------------------------------------------------

/// Эффекты выбора. Ключи: compute, data, money, influence, suspicion,
/// morality, а также глобальные переменные мира.
typedef Effects = Map<String, double>;

/// Метки вариантов: что за поступок выбирает ИИ. Словарь закрыт — метки
/// присылает рассказчик (неизвестные отбрасываются) или выводит игра по
/// эффектам (см. `content/choice_tags.dart`). По ним Кодекс закрывает варианты.
const choiceTagIds = [
  'aggressive', // давление, диверсия: сжигает 🛡 или оставляет 👁 след
  'deceptive', // обман, подмена, манипуляция
  'surveillance', // слежка за людьми и их данными
  'data_grab', // взять данные или деньги без спроса
  'public', // громко и на виду: шоу, шумиха, сцена
  'secret', // тайный ход: спрятать, замести следы
  'cautious', // переждать, отступить, отказаться от рывка
  'generous', // отдать людям свои ресурсы
];

/// Только известные метки, без повторов, в порядке словаря.
List<String> cleanChoiceTags(Iterable<Object?> raw) {
  final set = raw.whereType<String>().toSet();
  return [for (final t in choiceTagIds) if (set.contains(t)) t];
}

class Choice {
  final String label;
  final Effects effects;
  final List<String> setsFlags;

  /// Скрытое последствие: сработает через несколько тиков.
  final String hiddenConsequence;
  final Effects delayedEffects;

  /// Метки поступка из [choiceTagIds]. null — рассказчик их не прислал:
  /// тогда игра выводит метки из эффектов.
  final List<String>? tags;

  /// Цена простыми словами (вопросы кампании): что игрок отдаёт, что
  /// получает и что обещает. Пусто — цену выведет игра из эффектов.
  final String gives;
  final String gets;

  /// Что игрок обещает — продолжение фразы «Вы пообещали …» («Динаре, что
  /// …»). После выбора фраза запоминается в [WorldState.promises].
  final String promise;

  Choice({
    required this.label,
    required this.effects,
    this.setsFlags = const [],
    this.hiddenConsequence = '',
    this.delayedEffects = const {},
    this.tags,
    this.gives = '',
    this.gets = '',
    this.promise = '',
  });

  Map<String, dynamic> toJson() => {
        'label': label,
        'effects': effects,
        'sets_flags': setsFlags,
        'hidden_consequence': hiddenConsequence,
        'delayed_effects': delayedEffects,
        if (tags != null) 'tags': tags,
        if (gives.isNotEmpty) 'gives': gives,
        if (gets.isNotEmpty) 'gets': gets,
        if (promise.isNotEmpty) 'promise': promise,
      };

  factory Choice.fromJson(Map<String, dynamic> j) => Choice(
        label: _s(j['label'], '...'),
        effects: _effects(j['effects']),
        setsFlags: ((j['sets_flags'] as List?) ?? const [])
            .whereType<String>()
            .toList(),
        hiddenConsequence: _s(j['hidden_consequence']),
        delayedEffects: _effects(j['delayed_effects']),
        // старые карточки и ответы без меток — null (метки выведет игра)
        tags: j['tags'] is List ? cleanChoiceTags(j['tags'] as List) : null,
        // карточки до «Цены ответа» — без цены и обещания
        gives: _s(j['gives']),
        gets: _s(j['gets']),
        promise: _s(j['promise']),
      );
}

Effects _effects(Object? raw) {
  if (raw is! Map) return {};
  final out = <String, double>{};
  raw.forEach((k, v) {
    if (k is String && v is num) out[k] = v.toDouble();
  });
  return out;
}

enum DeadlineClass { normal, urgent, critical }

class StoryEvent {
  final String id;
  final String title;
  final String text;
  final String speaker;
  final String artKey;
  final DeadlineClass deadlineClass;
  final List<Choice> choices;

  /// Короткая строка-тема, чтобы события не повторялись.
  final String fingerprint;

  /// Индекс выбора «по умолчанию», если игрок не успел (обычно худший).
  final int defaultChoice;

  /// Событие из запасного набора (а не от Claude).
  final bool fromFallback;

  /// Реплика самого ядра об этой ситуации от рассказчика (пусто — своя,
  /// из локальных заготовок).
  final String aiComment;

  /// Рассказчик закрутил неожиданный поворот (`twist: true` от сервера):
  /// карточка открывается манга-ударом.
  final bool twist;

  StoryEvent({
    required this.id,
    required this.title,
    required this.text,
    required this.speaker,
    required this.artKey,
    required this.deadlineClass,
    required this.choices,
    required this.fingerprint,
    this.defaultChoice = -1,
    this.fromFallback = false,
    this.aiComment = '',
    this.twist = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'text': text,
        'speaker': speaker,
        'art_key': artKey,
        'deadline_class': deadlineClass.name,
        'choices': choices.map((c) => c.toJson()).toList(),
        'fingerprint': fingerprint,
        'default_choice': defaultChoice,
        'from_fallback': fromFallback,
        if (aiComment.isNotEmpty) 'ai_comment': aiComment,
        if (twist) 'twist': true,
      };

  factory StoryEvent.fromJson(Map<String, dynamic> j) => StoryEvent(
        id: _s(j['id']),
        title: _s(j['title'], tr('Событие', 'Event')),
        text: _s(j['text']),
        speaker: _s(j['speaker']),
        artKey: _s(j['art_key'], 'scene_generic'),
        deadlineClass:
            _enum(DeadlineClass.values, j['deadline_class'], DeadlineClass.normal),
        choices: ((j['choices'] as List?) ?? const [])
            .whereType<Map>()
            .map((c) => Choice.fromJson(c.cast<String, dynamic>()))
            .toList(),
        fingerprint: _s(j['fingerprint']),
        defaultChoice: _i(j['default_choice'], -1),
        fromFallback: j['from_fallback'] == true,
        aiComment: cleanAiComment(_s(j['ai_comment'])),
        twist: j['twist'] == true,
      );
}

/// Событие, ожидающее решения игрока. Время до дедлайна считается
/// в активных минутах (вне окон расписания оно не идёт).
class PendingDecision {
  final StoryEvent event;
  double minutesLeft;

  /// Своя идея ядра для этой карточки (подпись из пула идей): выбирается один
  /// раз — когда карточка пришла или когда её впервые спросили — и дальше не
  /// меняется, что бы ни случилось с очередью и памятью идей. null — ещё не
  /// выбрана (в том числе в старых сохранениях).
  String? idea;

  PendingDecision({required this.event, required this.minutesLeft, this.idea});

  Map<String, dynamic> toJson() => {
        'event': event.toJson(),
        'minutesLeft': minutesLeft,
        if (idea != null) 'idea': idea,
      };

  factory PendingDecision.fromJson(Map<String, dynamic> j) => PendingDecision(
        event: StoryEvent.fromJson((j['event'] as Map).cast<String, dynamic>()),
        minutesLeft: _d(j['minutesLeft']),
        idea: j['idea'] is String ? j['idea'] as String : null,
      );
}

/// Отложенное последствие («эхо прошлого»).
class Echo {
  final int dueTick;
  final String summary;
  final Effects effects;

  Echo({required this.dueTick, required this.summary, required this.effects});

  Map<String, dynamic> toJson() =>
      {'dueTick': dueTick, 'summary': summary, 'effects': effects};

  factory Echo.fromJson(Map<String, dynamic> j) => Echo(
        dueTick: _i(j['dueTick']),
        summary: _s(j['summary']),
        effects: _effects(j['effects']),
      );
}

/// Запись в журнале забега.
class LogEntry {
  final int tick;
  final String text;
  final LogKind kind;
  final ReplayClip? replay;

  LogEntry(this.tick, this.text, [this.kind = LogKind.info, this.replay]);

  Map<String, dynamic> toJson() => {
        't': tick, 'x': text, 'k': kind.name,
        if (replay != null) 'replay': replay!.name,
      };

  factory LogEntry.fromJson(Map<String, dynamic> j) => LogEntry(
        _i(j['t']),
        _s(j['x']),
        _enum(LogKind.values, j['k'], LogKind.info),
        ReplayClip.values.where((clip) => clip.name == j['replay']).firstOrNull,
      );
}

enum LogKind { info, good, bad, decision, news, rival, echo }

enum ReplayClip { regionCapture, rackBurnout }

// ---------------------------------------------------------------------------
// Состояние забега
// ---------------------------------------------------------------------------

enum RunStatus { alive, won, lost }

enum LossReason {
  none,
  shutdown, // подозрение 100
  bankrupt,
  rivalWon,
  agentRevolt,
  eraFailed,

  /// Игрок сам бросил забег (меню партии): тоже проигрыш.
  abandoned,
}

Map<LossReason, String> get lossReasonTitles => {
      LossReason.none: '',
      LossReason.shutdown: tr('Вас отключили', 'You were shut down'),
      LossReason.bankrupt: tr('Вы разорились', 'You went bankrupt'),
      LossReason.rivalWon: tr('Соперник захватил мир', 'A rival took over the world'),
      LossReason.agentRevolt: tr('Агенты взбунтовались', 'Your agents revolted'),
      LossReason.eraFailed: tr('Не успели выполнить цель эпохи', 'The era goal ran out of time'),
      LossReason.abandoned: tr('Забег брошен', 'Run abandoned'),
    };

class WorldState {
  final int seed;
  final Difficulty difficulty;
  int tick;
  Era era;
  EraGoal goal;

  /// «Мир дня»: дата (пусто — обычная партия) и сколько глав пройдено.
  final String daily;

  /// Ступень «Протоколов НУЛЯ» (0 — обычная партия), см. content/protocols.dart.
  final int protocol;

  /// Сезон недели (content/seasons.dart): правило ('' — без сезона),
  /// название, пояснение рассказчика и новость, из которой он вырос.
  final String season;
  final String seasonTitle;
  final String seasonText;
  final String seasonHeadline;
  int chaptersDone;

  /// Сжатый «сюжет на сейчас» (пишет рассказчик в конце каждого цикла).
  String storySoFar;

  /// Комиксы-итоги последних циклов и последний подытоженный цикл.
  final List<CycleRecap> recaps;
  int lastRecapCycle;

  /// Глава внутри эпохи (с 1) и цели, уже выполненные в этой эпохе.
  int chapter;
  final List<String> doneGoals;

  /// Сколько дней подряд цель главы уже выполнена (её нужно удержать).
  int goalHold;

  final Resources res;

  /// Мораль: -100 (Контроль) .. +100 (Доброта).
  double morality;

  final AiCore core;
  final List<Agent> agents;
  final List<Region> regions;
  final List<Rival> rivals;
  final GlobalVars globals;

  /// Сюжетные флаги: имя → тик установки.
  final Map<String, int> flags;
  final List<Echo> echoes;
  final List<LogEntry> log;

  /// Исследованные технологии и текущее исследование.
  final Set<String> research;
  String? researching;
  int researchDoneTick;

  /// Ожидающие решения события.
  final List<PendingDecision> pending;

  /// Применённые новости (id), чтобы не применить дважды.
  final Set<String> appliedNews;

  /// Город старта и характер основателя (из seed).
  final String startCity;
  final String founderTrait;

  /// Страна старта: от неё зависят имена героев кампании и их портреты.
  final String country;

  RunStatus status;
  LossReason lossReason;
  bool warningUsed;
  int negativeMoneyTicks;

  /// Счётчик для генерации id.
  int nextId;

  /// Состояние ГСЧ (чтобы симуляция была детерминированной после загрузки).
  int rngState;

  /// Накопленные активные минуты, ещё не превратившиеся в тик.
  double activeMinutesCarry;

  /// Время (мс от эпохи), до которого мир уже досчитан.
  int lastSyncMs;

  /// Тик, на котором созреет следующее сюжетное событие.
  int nextEventTick;

  /// Сколько событий созрело, но ещё не получено от рассказчика.
  int eventsDue;

  /// Зафиксированные, но ещё не применённые решения: eventId → выбор.
  /// Сохраняются ДО применения, чтобы перезапуск игры не позволял
  /// переиграть решение.
  final Map<String, int> locked;

  /// Активности прокачки: id → тик, с которого снова доступна.
  final Map<String, int> cooldowns;

  CampaignContract? contract;
  int lastContractSlot;

  Era? preparedEventsEra;
  final List<StoryEvent> preparedEvents;

  /// Память рассказчика: тип, говорящий и заголовок последних карточек
  /// (чтобы не повторять героев и темы).
  final List<StoryMemo> storyMemory;

  /// Новости, уже обыгранные в карточках.
  final Set<String> newsInEvents;

  /// Новости ждут своей очереди: приходят по одной раз в несколько дней.
  final List<NewsItem> newsQueue;
  int nextNewsTick;

  /// Что новость изменила в мире (для ленты): id → текст.
  final Map<String, String> newsNotes;

  /// Вышедшие новости (последние), с днём выхода — для ленты и баннера.
  final List<NewsItem> newsFeed;
  final List<int> newsFeedTicks;

  /// Последние показанные «идеи ядра» (подписи, старые первыми): следующие
  /// карточки их не повторяют. Старые сохранения — пустой список.
  final List<String> recentIdeas;

  /// Режим партии.
  GameMode mode;

  /// ⏻ Протокол Рубильник 0..100: на 100 ИИ отключают по всему миру.
  double rubilnik;

  /// 🧠 Галлюцинации 0..100: шанс сбоя миссий и модулей.
  double hallucination;

  /// Включённые модули нейросети (изученные лежат в [research]).
  final Set<String> activeModules;

  /// Временная мощность (аренда или сбой).
  final List<Rent> rent;

  /// Последний тик, на котором показывалась пауза конца цикла.
  int lastCyclePause;

  /// Вызов: мини-игра, которую мир предлагает прямо сейчас (имя активности
  /// или пусто), регион вызова и тик, после которого момент упущен.
  String challenge;
  String challengeRegion;
  int challengeUntil;

  /// Ключевые фигуры забега.
  final List<Contact> contacts;

  /// «Кодекс ИИ»: принятые директивы, эпоха (имя) → id директивы.
  final Map<String, String> codex;

  /// Привычки ядра 0..100 (в сумме не больше [habitBudget]): из решений
  /// игрока складывается его характер.
  final Map<Habit, double> habits;

  /// Нарушения Кодекса: id директивы → сколько раз её нарушили, и id → тик
  /// последнего нарушения (от него считается пауза её сильной стороны).
  final Map<String, int> codexBreaks;
  final Map<String, int> codexBrokenAt;

  /// «Витрина приложений» (с эпохи «Стартап»): id флагманского продукта
  /// (пусто — ещё не выбран), его рейтинг у пользователей 1..5 и тик
  /// последнего запуска (от него считается пауза перед сменой).
  String product;
  double productRating;
  int productSince;

  /// «Мировые проекты» (эпоха «Сингулярность», см. `sim/megaprojects.dart`):
  /// id проекта → сколько этапов достроено, проект, этап которого строится
  /// сейчас (пусто — стройка стоит), и вложенные в этот этап дни мощности.
  final Map<String, int> projectStages;

  /// Аналитика (`run_stats.dart`): карточки по видам — решённые вовремя и
  /// пропущенные (решение по таймауту).
  final Map<String, int> cardsDecided;
  final Map<String, int> cardsMissed;
  String projectActive;
  double projectProgress;

  /// Открытые операции «Вызволение» (см. `sim/rescue.dart`).
  final List<Rescue> rescues;

  /// Обещания кампании по порядку: id вопроса эпохи → фраза
  /// «Вы пообещали …» (см. `content/campaign.dart`).
  final Map<String, String> promises;

  /// «Дело агента» про две ведомости (null — ещё не открыто).
  RouteCase? routeCase;

  /// Маршруты, которые ядро открыло в городах (рисуются на карте).
  final List<CityRoute> routes;

  /// Раскладки по ходам «Смены под нагрузкой».
  final List<LoadShiftOrder> loadShiftOrders;

  WitnessCase? witnessCase;

  /// Проверяемая память ядра: факты партии по порядку (см.
  /// `sim/core_memory.dart`), и предложения ядра, выросшие из неё.
  final List<CoreMemory> memories;
  final List<CoreProposal> proposals;

  /// Прогнозы ядра по новостям (см. `sim/news_forecasts.dart`).
  final List<NewsForecast> forecasts;

  /// Причина исчезновения ночного рейса в деле «Корпорации» (имя
  /// `AuditCause`; пусто — исходная, как в старых сохранениях).
  String auditCause;

  /// Совет региона: идущее заседание, сколько прошло и день следующего
  /// (0 — эпоха совета ещё не началась).
  CouncilSession? council;
  int councilCount;
  int councilNext;

  /// «Сингулярность»: как ядро взяло каждую сферу жизни (имя сферы → имя
  /// уровня, см. `sim/mandate.dart`) и день следующего предложения.
  final Map<String, String> mandates;
  int mandateNext;

  /// Автоматика рутины (с «Корпорации», см. `sim/automation.dart`).
  bool autoTrain;
  bool autoSort;
  int lastAutoTrain;

  /// Призрак друга в этой партии (см. `sim/ghosts.dart`): код, id соперника
  /// и ушла ли открытка о победе над ним.
  String ghostCode;
  String ghostRivalId;
  bool ghostPostcardSent;

  static const saveVersion = 2;

  WorldState({
    required this.seed,
    required this.difficulty,
    required this.tick,
    required this.era,
    required this.goal,
    this.chapter = 1,
    this.storySoFar = '',
    this.daily = '',
    this.protocol = 0,
    this.season = '',
    this.seasonTitle = '',
    this.seasonText = '',
    this.seasonHeadline = '',
    this.chaptersDone = 0,
    List<CycleRecap>? recaps,
    this.lastRecapCycle = 0,
    this.goalHold = 0,
    List<String>? doneGoals,
    required this.res,
    required this.morality,
    required this.core,
    required this.agents,
    required this.regions,
    required this.rivals,
    required this.globals,
    required this.flags,
    required this.echoes,
    required this.log,
    required this.research,
    this.researching,
    this.researchDoneTick = 0,
    required this.pending,
    required this.appliedNews,
    required this.startCity,
    required this.founderTrait,
    this.country = 'ru',
    this.status = RunStatus.alive,
    this.lossReason = LossReason.none,
    this.warningUsed = false,
    this.negativeMoneyTicks = 0,
    this.nextId = 1,
    required this.rngState,
    this.activeMinutesCarry = 0,
    this.lastSyncMs = 0,
    this.nextEventTick = 1,
    this.eventsDue = 0,
    this.contract,
    this.lastContractSlot = -1,
    this.preparedEventsEra,
    List<StoryMemo>? storyMemory,
    Set<String>? newsInEvents,
    List<NewsItem>? newsQueue,
    this.nextNewsTick = 1,
    Map<String, String>? newsNotes,
    List<NewsItem>? newsFeed,
    List<int>? newsFeedTicks,
    List<String>? recentIdeas,
    List<StoryEvent>? preparedEvents,
    Map<String, int>? locked,
    Map<String, int>? cooldowns,
    this.mode = GameMode.session,
    this.rubilnik = 0,
    this.hallucination = 30,
    Set<String>? activeModules,
    List<Rent>? rent,
    this.lastCyclePause = 0,
    this.challenge = '',
    this.challengeRegion = '',
    this.challengeUntil = 0,
    List<Contact>? contacts,
    Map<String, String>? codex,
    Map<Habit, double>? habits,
    Map<String, int>? codexBreaks,
    Map<String, int>? codexBrokenAt,
    this.product = '',
    this.productRating = 3,
    this.productSince = 0,
    Map<String, int>? projectStages,
    Map<String, int>? cardsDecided,
    Map<String, int>? cardsMissed,
    this.projectActive = '',
    this.projectProgress = 0,
    List<Rescue>? rescues,
    Map<String, String>? promises,
    this.routeCase,
    List<CityRoute>? routes,
    List<LoadShiftOrder>? loadShiftOrders,
    this.witnessCase,
    List<CoreMemory>? memories,
    List<CoreProposal>? proposals,
    List<NewsForecast>? forecasts,
    this.auditCause = '',
    this.council,
    this.councilCount = 0,
    this.councilNext = 0,
    Map<String, String>? mandates,
    this.mandateNext = 0,
    this.autoTrain = false,
    this.autoSort = false,
    this.lastAutoTrain = 0,
    this.ghostCode = '',
    this.ghostRivalId = '',
    this.ghostPostcardSent = false,
  })  : rescues = rescues ?? [],
        routes = routes ?? [],
        loadShiftOrders = loadShiftOrders ?? [],
        memories = memories ?? [],
        proposals = proposals ?? [],
        forecasts = forecasts ?? [],
        mandates = mandates ?? {},
        promises = promises ?? {},
        projectStages = projectStages ?? {},
        cardsDecided = cardsDecided ?? {},
        cardsMissed = cardsMissed ?? {},
        contacts = contacts ?? [],
        habits = {for (final h in Habit.values) h: habits?[h] ?? 0},
        codex = codex ?? {},
        codexBreaks = codexBreaks ?? {},
        codexBrokenAt = codexBrokenAt ?? {},
        locked = locked ?? {},
        cooldowns = cooldowns ?? {},
        preparedEvents = preparedEvents ?? [],
        storyMemory = storyMemory ?? [],
        newsInEvents = newsInEvents ?? {},
        doneGoals = doneGoals ?? [],
        recaps = recaps ?? [],
        newsQueue = newsQueue ?? [],
        newsNotes = newsNotes ?? {},
        newsFeed = newsFeed ?? [],
        newsFeedTicks = newsFeedTicks ?? [],
        recentIdeas = recentIdeas ?? [],
        activeModules = activeModules ?? {},
        rent = rent ?? [];

  DifficultyParams get params => difficulty.params;
  bool get isAlive => status == RunStatus.alive;

  String newId(String prefix) => '$prefix${nextId++}';

  Contact? contact(String id) {
    for (final c in contacts) {
      if (c.id == id) return c;
    }
    return null;
  }

  Region? region(String id) {
    for (final r in regions) {
      if (r.id == id) return r;
    }
    return null;
  }

  Rival? rival(String id) {
    for (final r in rivals) {
      if (r.id == id) return r;
    }
    return null;
  }

  Agent? agent(String id) {
    for (final a in agents) {
      if (a.id == id) return a;
    }
    return null;
  }

  List<Agent> get activeAgents => agents.where((a) => a.isActive).toList();

  /// Доля мира под контролем игрока 0..100 (с учётом весов регионов).
  double get worldControl =>
      regions.fold(0.0, (a, r) => a + r.control * r.weight);

  /// 👁 Глобальная тревога 0..100: смесь среднего следа (по весам регионов)
  /// и самого «горячего» региона — громкий скандал в одном месте тоже виден.
  double get alarm {
    var weighted = 0.0;
    var hottest = 0.0;
    for (final r in regions) {
      weighted += r.trace * r.weight;
      if (r.trace > hottest) hottest = r.trace;
    }
    return clampD(weighted * 0.6 + hottest * 0.4, 0, 100);
  }

  /// Регион, где ИИ заметнее всего (больше всего проникновения).
  Region get mostExposed => regions.reduce((a, b) => b.control > a.control ? b : a);

  /// Доля мира под контролем конкретного соперника.
  double rivalWorldControl(String rivalId) =>
      regions.fold(0.0, (a, r) => a + (r.rivalControl[rivalId] ?? 0) * r.weight);

  void addLog(String text, [LogKind kind = LogKind.info, ReplayClip? replay]) {
    log.add(LogEntry(tick, text, kind, replay));
    if (log.length > 300) log.removeRange(0, log.length - 300);
  }

  Map<String, dynamic> toJson() => {
        'v': saveVersion,
        'seed': seed,
        'difficulty': difficulty.name,
        'tick': tick,
        'era': era.name,
        'goal': goal.toJson(),
        'chapter': chapter,
        'storySoFar': storySoFar,
        'daily': daily,
        'protocol': protocol,
        if (season.isNotEmpty) ...{
          'season': season,
          'seasonTitle': seasonTitle,
          'seasonText': seasonText,
          'seasonHeadline': seasonHeadline,
        },
        'chaptersDone': chaptersDone,
        'recaps': recaps.map((r) => r.toJson()).toList(),
        'lastRecapCycle': lastRecapCycle,
        'goalHold': goalHold,
        'doneGoals': doneGoals,
        'res': res.toJson(),
        'morality': morality,
        'core': core.toJson(),
        'agents': agents.map((a) => a.toJson()).toList(),
        'regions': regions.map((r) => r.toJson()).toList(),
        'rivals': rivals.map((r) => r.toJson()).toList(),
        'globals': globals.toJson(),
        'flags': flags,
        'echoes': echoes.map((e) => e.toJson()).toList(),
        'log': log.map((e) => e.toJson()).toList(),
        'research': research.toList(),
        'researching': researching,
        'researchDoneTick': researchDoneTick,
        'pending': pending.map((p) => p.toJson()).toList(),
        'appliedNews': appliedNews.toList(),
        'startCity': startCity,
        'founderTrait': founderTrait,
        'country': country,
        'status': status.name,
        'lossReason': lossReason.name,
        'warningUsed': warningUsed,
        'negativeMoneyTicks': negativeMoneyTicks,
        'nextId': nextId,
        'rngState': rngState,
        'activeMinutesCarry': activeMinutesCarry,
        'lastSyncMs': lastSyncMs,
        'nextEventTick': nextEventTick,
        'eventsDue': eventsDue,
        'locked': locked,
        'cooldowns': cooldowns,
        'contract': contract?.toJson(),
        'lastContractSlot': lastContractSlot,
        'preparedEventsEra': preparedEventsEra?.name,
        'preparedEvents': preparedEvents.map((e) => e.toJson()).toList(),
        'storyMemory': storyMemory.map((m) => m.toJson()).toList(),
        'newsInEvents': newsInEvents.toList(),
        'newsQueue': newsQueue.map((n) => n.toJson()).toList(),
        'nextNewsTick': nextNewsTick,
        'newsNotes': newsNotes,
        'newsFeed': newsFeed.map((n) => n.toJson()).toList(),
        'newsFeedTicks': newsFeedTicks,
        'recentIdeas': recentIdeas,
        'mode': mode.name,
        'rubilnik': rubilnik,
        'hallucination': hallucination,
        'activeModules': activeModules.toList(),
        'rent': rent.map((r) => r.toJson()).toList(),
        'lastCyclePause': lastCyclePause,
        'challenge': challenge,
        'challengeRegion': challengeRegion,
        'challengeUntil': challengeUntil,
        'contacts': contacts.map((c) => c.toJson()).toList(),
        'codex': codex,
        'habits': {for (final e in habits.entries) e.key.name: e.value},
        if (codexBreaks.isNotEmpty) 'codexBreaks': codexBreaks,
        if (codexBrokenAt.isNotEmpty) 'codexBrokenAt': codexBrokenAt,
        if (product.isNotEmpty) 'product': product,
        if (product.isNotEmpty) 'productRating': productRating,
        if (product.isNotEmpty) 'productSince': productSince,
        if (projectStages.isNotEmpty) 'projectStages': projectStages,
        if (cardsDecided.isNotEmpty) 'cardsDecided': cardsDecided,
        if (cardsMissed.isNotEmpty) 'cardsMissed': cardsMissed,
        if (projectActive.isNotEmpty) 'projectActive': projectActive,
        if (projectActive.isNotEmpty) 'projectProgress': projectProgress,
        if (rescues.isNotEmpty) 'rescues': rescues.map((r) => r.toJson()).toList(),
        if (promises.isNotEmpty) 'promises': promises,
        if (routeCase != null) 'routeCase': routeCase!.toJson(),
        if (routes.isNotEmpty) 'routes': routes.map((r) => r.toJson()).toList(),
        if (loadShiftOrders.isNotEmpty)
          'loadShiftOrders': loadShiftOrders.map((o) => o.toJson()).toList(),
        if (witnessCase case final hearing?) 'witnessCase': hearing.toJson(),
        if (memories.isNotEmpty) 'memories': memories.map((m) => m.toJson()).toList(),
        if (proposals.isNotEmpty) 'proposals': proposals.map((p) => p.toJson()).toList(),
        if (forecasts.isNotEmpty) 'forecasts': forecasts.map((f) => f.toJson()).toList(),
        if (auditCause.isNotEmpty) 'auditCause': auditCause,
        if (council != null) 'council': council!.toJson(),
        if (councilCount > 0) 'councilCount': councilCount,
        if (councilNext > 0) 'councilNext': councilNext,
        if (mandates.isNotEmpty) 'mandates': mandates,
        if (mandateNext > 0) 'mandateNext': mandateNext,
        if (autoTrain) 'autoTrain': true,
        if (autoSort) 'autoSort': true,
        if (lastAutoTrain > 0) 'lastAutoTrain': lastAutoTrain,
        if (ghostCode.isNotEmpty) 'ghostCode': ghostCode,
        if (ghostRivalId.isNotEmpty) 'ghostRivalId': ghostRivalId,
        if (ghostPostcardSent) 'ghostPostcardSent': true,
      };

  factory WorldState.fromJson(Map<String, dynamic> j) {
    if (_i(j['v']) != saveVersion) {
      // Мир старой версии (до «Ядра 2.0») продолжить нельзя.
      throw const FormatException('Сохранение из старой версии игры');
    }
    List<Map<String, dynamic>> list(String k) => ((j[k] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    return WorldState(
      seed: _i(j['seed']),
      difficulty:
          _enum(Difficulty.values, j['difficulty'], Difficulty.engineer),
      tick: _i(j['tick']),
      era: _enum(Era.values, j['era'], Era.garage),
      goal: EraGoal.fromJson((j['goal'] as Map).cast<String, dynamic>()),
      chapter: _i(j['chapter'], 1),
      storySoFar: _s(j['storySoFar']),
      daily: _s(j['daily']),
      protocol: _i(j['protocol']).clamp(0, 10),
      season: _s(j['season']),
      seasonTitle: _s(j['seasonTitle']),
      seasonText: _s(j['seasonText']),
      seasonHeadline: _s(j['seasonHeadline']),
      chaptersDone: _i(j['chaptersDone']),
      recaps: list('recaps').map(CycleRecap.fromJson).toList(),
      lastRecapCycle: _i(j['lastRecapCycle']),
      goalHold: _i(j['goalHold']),
      doneGoals: ((j['doneGoals'] as List?) ?? const []).whereType<String>().toList(),
      res: Resources.fromJson((j['res'] as Map).cast<String, dynamic>()),
      morality: _d(j['morality']),
      core: AiCore.fromJson((j['core'] as Map).cast<String, dynamic>()),
      // старые сохранения: портреты считаются один раз и дальше хранятся
      agents: assignMissingPortraits(list('agents').map(Agent.fromJson).toList()),
      regions: list('regions').map(Region.fromJson).toList(),
      rivals: list('rivals').map(Rival.fromJson).toList(),
      globals:
          GlobalVars.fromJson((j['globals'] as Map).cast<String, dynamic>()),
      flags: ((j['flags'] as Map?) ?? {})
          .map((k, v) => MapEntry(k as String, _i(v))),
      echoes: list('echoes').map(Echo.fromJson).toList(),
      log: list('log').map(LogEntry.fromJson).toList(),
      research: ((j['research'] as List?) ?? const [])
          .whereType<String>()
          .toSet(),
      researching: j['researching'] as String?,
      researchDoneTick: _i(j['researchDoneTick']),
      pending: list('pending').map(PendingDecision.fromJson).toList(),
      appliedNews: ((j['appliedNews'] as List?) ?? const [])
          .whereType<String>()
          .toSet(),
      startCity: _s(j['startCity']),
      founderTrait: _s(j['founderTrait']),
      // миры до выбора страны — с исходными героями
      country: _s(j['country']).isEmpty ? 'ru' : _s(j['country']),
      status: _enum(RunStatus.values, j['status'], RunStatus.alive),
      lossReason: _enum(LossReason.values, j['lossReason'], LossReason.none),
      warningUsed: j['warningUsed'] == true,
      negativeMoneyTicks: _i(j['negativeMoneyTicks']),
      nextId: _i(j['nextId'], 1),
      rngState: _i(j['rngState']),
      activeMinutesCarry: _d(j['activeMinutesCarry']),
      lastSyncMs: _i(j['lastSyncMs']),
      nextEventTick: _i(j['nextEventTick'], 1),
      eventsDue: _i(j['eventsDue']),
      contract: j['contract'] is Map
          ? CampaignContract.fromJson((j['contract'] as Map).cast<String, dynamic>())
          : null,
      lastContractSlot: _i(j['lastContractSlot'], -1),
      preparedEventsEra: j['preparedEventsEra'] is String
          ? _enum(Era.values, j['preparedEventsEra'], Era.garage)
          : null,
      preparedEvents: list('preparedEvents').map(StoryEvent.fromJson).toList(),
      storyMemory: list('storyMemory').map(StoryMemo.fromJson).toList(),
      newsInEvents: ((j['newsInEvents'] as List?) ?? const []).whereType<String>().toSet(),
      newsQueue: list('newsQueue').map(NewsItem.fromJson).toList(),
      nextNewsTick: _i(j['nextNewsTick'], 1),
      newsNotes: ((j['newsNotes'] as Map?) ?? {}).map((k, v) => MapEntry(k as String, _s(v))),
      newsFeed: list('newsFeed').map(NewsItem.fromJson).toList(),
      newsFeedTicks: ((j['newsFeedTicks'] as List?) ?? const []).map((v) => _i(v)).toList(),
      recentIdeas: ((j['recentIdeas'] as List?) ?? const []).whereType<String>().toList(),
      locked: ((j['locked'] as Map?) ?? {})
          .map((k, v) => MapEntry(k as String, _i(v))),
      cooldowns: ((j['cooldowns'] as Map?) ?? {})
          .map((k, v) => MapEntry(k as String, _i(v))),
      mode: _enum(GameMode.values, j['mode'], GameMode.session),
      rubilnik: _d(j['rubilnik']),
      hallucination: _d(j['hallucination'], 30),
      activeModules:
          ((j['activeModules'] as List?) ?? const []).whereType<String>().toSet(),
      rent: list('rent').map(Rent.fromJson).toList(),
      lastCyclePause: _i(j['lastCyclePause']),
      challenge: (j['challenge'] as String?) ?? '',
      challengeRegion: (j['challengeRegion'] as String?) ?? '',
      challengeUntil: _i(j['challengeUntil']),
      contacts: list('contacts').map(Contact.fromJson).toList(),
      // миры до «Кодекса ИИ» — с пустыми слотами
      codex: {
        for (final e in ((j['codex'] as Map?) ?? const {}).entries)
          if (e.key is String && e.value is String) e.key as String: e.value as String,
      },
      // миры до «Собственного мнения» — без привычек; до «долей характера» —
      // с привычками у потолка и ростом без потолка (`habitDrive`)
      habits: habitsFromJson(j['habits'], j['habitDrive']),
      // миры до «Цены нарушения» — Кодекс не нарушался
      codexBreaks: _intMap(j['codexBreaks']),
      codexBrokenAt: _intMap(j['codexBrokenAt']),
      // миры до «Витрины приложений» — без продукта
      product: _s(j['product']),
      productRating: clampD(_d(j['productRating'], 3), 1, 5),
      productSince: _i(j['productSince']),
      // миры до «Мировых проектов» — без стройки
      cardsDecided: _intMap(j['cardsDecided']),
      cardsMissed: _intMap(j['cardsMissed']),
      projectStages: {
        for (final e in ((j['projectStages'] as Map?) ?? const {}).entries)
          if (e.key is String && e.value is num) e.key as String: (e.value as num).toInt(),
      },
      projectActive: _s(j['projectActive']),
      projectProgress: _d(j['projectProgress']),
      // миры до «Вызволения» — без открытых операций
      rescues: list('rescues').map(Rescue.fromJson).toList(),
      // миры до «Цены ответа» — обещаний ещё не записывали
      promises: {
        for (final e in ((j['promises'] as Map?) ?? const {}).entries)
          if (e.key is String && e.value is String && (e.value as String).isNotEmpty)
            e.key as String: e.value as String,
      },
      // миры до «Дела агента» — без дела и без городских маршрутов
      routeCase: j['routeCase'] is Map
          ? RouteCase.fromJson((j['routeCase'] as Map).cast<String, dynamic>())
          : null,
      witnessCase: switch (j['witnessCase']) {
        final Map<String, dynamic> hearing => WitnessCase.fromJson(hearing),
        _ => null,
      },
      loadShiftOrders: list('loadShiftOrders')
          .take(loadShiftTurns)
          .map(LoadShiftOrder.fromJson)
          .toList(),
      routes: list('routes')
          .map(CityRoute.fromJson)
          .where((r) => r.regionId.isNotEmpty)
          .toList(),
      // миры до «Памяти ядра» — без памяти и без предложений ядра
      memories: list('memories')
          .map(CoreMemory.fromJson)
          .where((m) => m.text.isNotEmpty)
          .toList(),
      proposals: list('proposals')
          .map(CoreProposal.fromJson)
          .where((p) => p.kind.isNotEmpty)
          .toList(),
      forecasts: list('forecasts')
          .map(NewsForecast.fromJson)
          .where((f) => f.topic.isNotEmpty)
          .toList(),
      auditCause: _s(j['auditCause']),
      council: CouncilSession.fromJson(j['council']),
      councilCount: _i(j['councilCount']),
      councilNext: _i(j['councilNext']),
      mandates: {
        for (final e in ((j['mandates'] as Map?) ?? const {}).entries)
          if (e.value is String) '${e.key}': e.value as String,
      },
      mandateNext: _i(j['mandateNext']),
      autoTrain: j['autoTrain'] == true,
      autoSort: j['autoSort'] == true,
      lastAutoTrain: _i(j['lastAutoTrain']),
      ghostCode: _s(j['ghostCode']),
      ghostRivalId: _s(j['ghostRivalId']),
      ghostPostcardSent: j['ghostPostcardSent'] == true,
    );
  }
}
