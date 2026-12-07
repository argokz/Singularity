import '../models.dart';

/// Портреты агентов: по одной картинке на класс (assets/art/agents).
String agentPortraitAsset(AgentClass portrait) => 'assets/art/agents/${portrait.name}.webp';

/// Род, который читается на портрете класса (null — подходит любому).
const agentPortraitGender = <AgentClass, Gender?>{
  AgentClass.hacker: null,
  AgentClass.marketer: Gender.f,
  AgentClass.diplomat: Gender.m,
  AgentClass.scientist: Gender.f,
  AgentClass.blogger: Gender.f,
};

bool _fits(AgentClass portrait, Gender gender) {
  final pg = agentPortraitGender[portrait];
  return pg == null || pg == gender;
}

/// Чьи лица уже заняты: агенты партии, кроме перешедших к сопернику (их лицо
/// можно отдать новичку). Пойманные считаются — их ещё можно вызволить.
bool _holdsFace(Agent a) => a.status != AgentStatus.defected;

/// Портрет для нового агента [a] рядом с уже нанятыми [others].
///
/// Свой класс, если его лицо свободно; иначе свободный портрет подходящего
/// рода (по порядку классов). Если свободных нет — самый редкий среди
/// подходящих, при равенстве свой класс, потом порядок классов. Ни случайности,
/// ни зависимости от будущих наймов: одинаковый список даёт одинаковый ответ.
AgentClass pickPortrait(Agent a, Iterable<Agent> others) {
  final count = <AgentClass, int>{};
  for (final o in others) {
    if (identical(o, a) || o.id == a.id || !_holdsFace(o)) continue;
    final p = o.portrait ?? o.cls;
    count[p] = (count[p] ?? 0) + 1;
  }
  final fitting = [a.cls, ...AgentClass.values.where((c) => c != a.cls && _fits(c, a.gender))];
  var best = fitting.first;
  for (final c in fitting) {
    if ((count[c] ?? 0) < (count[best] ?? 0)) best = c;
  }
  return best;
}

/// Выдаёт портрет агенту [a], которого добавляют к партии [others]. Уже
/// выданный портрет не трогает: лицо агента не меняется никогда.
AgentClass assignPortrait(Agent a, Iterable<Agent> others) =>
    a.portrait ??= pickPortrait(a, others);

/// Миграция старых сохранений: агентам без портрета он выдаётся один раз.
///
/// Если портретов нет ни у кого (сохранение до этого поля), лица считаются
/// прежним правилом ([agentPortraits]) — игрок видит те же лица, что и раньше.
/// Если часть уже с портретами, остальные получают его по очереди, как при
/// найме. Возвращает тот же список.
List<Agent> assignMissingPortraits(List<Agent> agents) {
  if (agents.every((a) => a.portrait == null)) {
    final legacy = agentPortraits(agents);
    for (final a in agents) {
      a.portrait = legacy[a.id] ?? a.cls;
    }
    return agents;
  }
  for (final a in agents) {
    if (a.portrait == null) assignPortrait(a, agents.where((o) => o.portrait != null));
  }
  return agents;
}

/// Прежнее правило: портреты по списку агентов целиком (порядок найма).
///
/// Портрет своего класса получает первый нанятый агент этого класса. Второму
/// агенту того же класса достаётся свободный портрет подходящего рода. Если
/// свободных нет, остаётся портрет класса. Нужно только для миграции старых
/// сохранений: новый найм могло перекроить чужое лицо, поэтому теперь портрет
/// хранится в агенте ([Agent.portrait]).
Map<String, AgentClass> agentPortraits(List<Agent> agents) {
  final out = <String, AgentClass>{};
  final used = <AgentClass>{};
  for (final a in agents) {
    if (used.add(a.cls)) out[a.id] = a.cls;
  }
  for (final a in agents) {
    if (out.containsKey(a.id)) continue;
    final free = AgentClass.values.where((c) => !used.contains(c) && _fits(c, a.gender)).firstOrNull;
    if (free != null) used.add(free);
    out[a.id] = free ?? a.cls;
  }
  return out;
}

/// Портрет конкретного агента среди агентов партии [w]: хранимый, а у агента
/// без него (собран вручную) — по прежнему правилу.
AgentClass agentPortraitOf(WorldState w, Agent a) => a.portrait ?? agentPortraits(w.agents)[a.id] ?? a.cls;
