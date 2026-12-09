import '../content/world_content.dart';
import '../l10n.dart';
import '../models.dart';
import '../rng.dart';
import 'actions.dart';
import 'ai_mind.dart';
import 'missions.dart';
import 'agent_dreams.dart';

/// Операция «Вызволение»: когда агента ловят на задании, в его регионе
/// на [rescueWindow] дней открывается спасательная миссия. Идти может только
/// хакер или дипломат. Успех возвращает пойманного ветераном, провал
/// поднимает 👁 след в регионе. Истёк срок — окно закрывается.

/// Сколько дней открыто окно для вызволения.
const rescueWindow = 10;

/// Кто умеет вызволять.
const rescueClasses = {AgentClass.hacker, AgentClass.diplomat};

/// Прибавка лояльности вызволенному агенту.
const rescueLoyaltyBonus = 25.0;

/// Отдельный поток случайностей для «Вызволения»: основной ГСЧ мира не
/// трогаем, чтобы прежние партии и бот баланса не поменялись.
const _rescueSalt = 0x5e5c0e;

/// Открывает окно вызволения для только что пойманного агента.
void openRescue(WorldState w, Agent captured, Region region) {
  w.rescues.removeWhere((r) => r.agentId == captured.id);
  w.rescues.add(Rescue(
    agentId: captured.id,
    regionId: region.id,
    untilTick: w.tick + rescueWindow,
  ));
}

Rescue? rescueFor(WorldState w, String agentId) {
  for (final r in w.rescues) {
    if (r.agentId == agentId) return r;
  }
  return null;
}

/// Открытые операции в регионе (для карты).
List<Rescue> rescuesIn(WorldState w, String regionId) =>
    w.rescues.where((r) => r.regionId == regionId).toList();

/// Сколько дней осталось у окна.
int rescueDaysLeft(WorldState w, Rescue r) => r.untilTick - w.tick;

/// Агент, который сейчас идёт вызволять [capturedId] (null — никто).
Agent? rescuerOf(WorldState w, String capturedId) {
  for (final a in w.agents) {
    if (a.status == AgentStatus.mission && a.mission?.rescueId == capturedId) return a;
  }
  return null;
}

/// Почему [rescuer] не может пойти за [capturedId] (null — может).
String? rescueBlocker(WorldState w, Agent rescuer, String capturedId) {
  if (!w.isAlive) return tr('Игра окончена', 'Game over');
  final r = rescueFor(w, capturedId);
  if (r == null || w.tick >= r.untilTick) return tr('Окно для вызволения закрыто', 'The rescue window is closed');
  if (rescuerOf(w, capturedId) != null) return tr('Вызволение уже идёт', 'A rescue is already under way');
  if (!rescueClasses.contains(rescuer.cls)) return tr('Вызволять умеют только хакер или дипломат', 'Only a hacker or a diplomat can do rescues');
  if (!rescuer.isIdle) return tr('Агент занят', 'Agent is busy');
  return null;
}

double rescueChance(WorldState w, Agent rescuer, Rescue r) {
  final region = w.region(r.regionId) ?? w.regions.first;
  return missionChance(w, rescuer, MissionType.rescue, region);
}

/// Отправить [rescuerId] вызволять пойманного [capturedId].
ActionResult startRescue(WorldState w, String rescuerId, String capturedId) {
  final a = w.agent(rescuerId);
  final target = w.agent(capturedId);
  if (a == null || target == null) return ActionResult.fail(tr('Нет цели', 'No target'));
  final blocker = rescueBlocker(w, a, capturedId);
  if (blocker != null) return ActionResult.fail(blocker);
  final r = rescueFor(w, capturedId)!;
  final region = w.region(r.regionId) ?? w.regions.first;
  final info = missionInfos[MissionType.rescue]!;
  a.status = AgentStatus.mission;
  a.mission = Mission(
    type: MissionType.rescue,
    regionId: region.id,
    startTick: w.tick,
    endTick: w.tick + info.duration,
    successChance: rescueChance(w, a, r),
    rescueId: target.id,
  );
  a.busyUntil = w.tick + info.duration;
  w.addLog(tr('${a.name}: операция «Вызволение» — за агентом ${target.name}, ${region.name}.', '${a.name}: operation "Rescue" is going after agent ${target.name}, ${region.name}.'));
  return const ActionResult.ok();
}

/// Итог операции «Вызволение» (зовётся из [resolveMission]).
void resolveRescue(WorldState w, Agent a, Rng rng) {
  final m = a.mission!;
  final info = missionInfos[MissionType.rescue]!;
  final region = w.region(m.regionId) ?? w.regions.first;
  final target = w.agent(m.rescueId);
  a.mission = null;
  a.status = AgentStatus.idle;

  if (target == null || target.status != AgentStatus.captured) {
    w.rescues.removeWhere((r) => r.agentId == m.rescueId);
    w.addLog(tr('${a.name} ${g(a.gender, 'вернулся', 'вернулась')}: вызволять уже некого.',
        '${a.name} is back: there is no one left to rescue.'));
    return;
  }

  final glitch = rng.chance(w.hallucination / 400);
  if (!glitch && rng.chance(m.successChance)) {
    target.status = AgentStatus.idle;
    target.mission = null;
    target.busyUntil = w.tick;
    target.loyalty = clampD(target.loyalty + rescueLoyaltyBonus, 0, 100);
    final promoted = Rng(w.seed ^ _rescueSalt ^ w.tick).chance(0.5);
    if (promoted) target.level++;
    final veteran = tr('Ветеран: ${g(target.gender, 'вызволен', 'вызволена')} из региона «${region.name}».',
        'Veteran: rescued from "${region.name}".');
    if (!target.bio.contains(veteran)) {
      target.bio = target.bio.isEmpty ? veteran : '${target.bio}\n$veteran';
    }
    w.rescues.removeWhere((r) => r.agentId == target.id);
    bondOnRescued(w, target);
    region.trace = clampD(region.trace + info.suspicionOnSuccess * missionTraceMult(w, a), 0, 100);
    grantMissionXp(w, a);
    learnFromMission(w, MissionType.rescue);
    w.addLog(
        tr(
            'Операция «Вызволение» удалась: ${target.name} снова в строю — ветеран, '
                '❤ +${rescueLoyaltyBonus.round()}${promoted ? ', уровень ${target.level}' : ''}.',
            'Operation "Rescue" succeeded: ${target.name} is back in action as a veteran, '
                '❤ +${rescueLoyaltyBonus.round()}${promoted ? ', level ${target.level}' : ''}.'),
        LogKind.good);
  } else {
    region.trace = clampD(region.trace + info.suspicionOnFail * missionTraceMult(w, a), 0, 100);
    a.loyalty = clampD(a.loyalty - 3, 0, 100);
    if (glitch) {
      w.res.mask -= 2;
      w.addLog(tr('${a.name}: модель сгаллюцинировала посреди операции.', '${a.name}: the model hallucinated mid-operation.'), LogKind.bad);
    }
    final r = rescueFor(w, target.id);
    final left = r == null ? 0 : rescueDaysLeft(w, r);
    if (left <= 0) w.rescues.removeWhere((x) => x.agentId == target.id);
    w.addLog(
        tr(
            'Операция «Вызволение» сорвалась: 👁 след в регионе «${region.name}» растёт. '
                '${left > 0 ? 'Попробовать снова можно ещё $left дн.' : '${target.name} остаётся в плену.'}',
            'Operation "Rescue" failed: 👁 trace in "${region.name}" is growing. '
                '${left > 0 ? 'You can try again for $left more d.' : '${target.name} remains captive.'}'),
        LogKind.bad);
  }
  w.res.normalize();
}

/// Закрывает окна, срок которых вышел. Окно, за которым уже кто-то ушёл,
/// ждёт итога миссии.
void expireRescues(WorldState w) {
  w.rescues.removeWhere((r) {
    final target = w.agent(r.agentId);
    if (target == null || target.status != AgentStatus.captured) return true;
    if (w.tick < r.untilTick) return false;
    if (rescuerOf(w, r.agentId) != null) return false;
    w.addLog(
        tr(
            'Окно для вызволения закрылось: ${target.name} '
                '${g(target.gender, 'остался', 'осталась')} в регионе «${w.region(r.regionId)?.name ?? r.regionId}».',
            'The rescue window has closed: ${target.name} stays in '
                '"${w.region(r.regionId)?.name ?? r.regionId}".'),
        LogKind.bad);
    return true;
  });
}
