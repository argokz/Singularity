/// «Последний рейс» (кампания, эпоха «Стартап»): в 22:08 ломается автобус
/// вечерней линии, запасная машина одна. Её можно отдать ночной смене,
/// сохранить пересадку на вокзале или доверить решение ядру — и ядро
/// применит правило, которому его научил спор о ночном рейсе в «Гараже».
/// Наутро приходит короткий ответ тех, кого решение затронуло, а на карте
/// остаётся изменённый маршрут.
///
/// ГСЧ мира не трогается: числа — от хэша партии.
library;

import '../content/campaign.dart' show campaignFlag, isCampaignQuestion;
import '../content/countries.dart' show CastOfWorld;
import '../l10n.dart';
import '../models.dart';
import 'ai_mind.dart' show dominantHabit, nudgeHabit, stableHash;
import 'balance.dart';
import 'core_memory.dart' show remember;
import 'core_proposals.dart';
import 'story_plan.dart' show rememberStory;

const lastBusEventId = 'last_bus';
const lastBusReplyId = 'last_bus_reply';

/// Сцена уже была (тик выдачи).
const lastBusFlag = 'last_bus_shown';

/// Номер правила ядра ([LastBusRuleId.index]), зафиксированный при выдаче
/// сцены: кнопка, память и ответ наутро называют один и тот же мотив, даже
/// если характер ядра сменится до решения или после него.
const lastBusRuleFlag = 'last_bus_rule';

/// Чем решили: машина ушла ночной смене или осталась у вокзала; решало ядро.
const lastBusShiftFlag = 'last_bus_shift';
const lastBusStationFlag = 'last_bus_station';
const lastBusCoreFlag = 'last_bus_core';

/// Ответ наутро уже пришёл.
const lastBusReplyFlag = 'last_bus_replied';

/// Наутро нашли вторую машину: ходят оба рейса.
const lastBusSecondFlag = 'last_bus_second';

/// Через сколько дней главы «Стартапа» ломается автобус.
const lastBusDay = 4;

/// Сколько человек едет с ночной смены и сколько ждёт пересадки на вокзале.
int lastBusShiftRiders(WorldState w) => 9 + stableHash('${w.seed}|last_bus_shift') % 6;
int lastBusStationRiders(WorldState w) => 18 + stableHash('${w.seed}|last_bus_station') % 12;

/// Правило ядра: чему его научил спор о ночном рейсе (или, если спора не
/// было, его характер) и куда это правило отправит машину.
typedef LastBusRule = ({String rule, bool toShift});

/// Правила ядра. Порядок не менять: номер хранится в сохранениях.
enum LastBusRuleId { dataFirst, keepPromise, neverAgain, freshData, care, ambition, cunning, moreRiders }

({String ru, String en, bool toShift}) _ruleCopy(LastBusRuleId id) => switch (id) {
  LastBusRuleId.dataFirst => (
    ru: 'сначала сводим данные: где людей больше, туда и машина',
    en: 'data first: the bus goes where more people are',
    toShift: false,
  ),
  LastBusRuleId.keepPromise => (
    ru: 'рейс, на который рассчитывают люди, не отменяют',
    en: 'a bus people count on is never cancelled',
    toShift: true,
  ),
  LastBusRuleId.neverAgain => (
    ru: 'в прошлый раз люди остались на остановке — больше так не делаем',
    en: 'last time people were left at the stop — never again',
    toShift: true,
  ),
  LastBusRuleId.freshData => (
    ru: 'решают свежие данные, а не старая память',
    en: 'fresh data decides, not old memory',
    toShift: false,
  ),
  LastBusRuleId.care => (
    ru: 'сначала те, у кого нет другого пути домой',
    en: 'first those who have no other way home',
    toShift: true,
  ),
  LastBusRuleId.ambition => (
    ru: 'больше пассажиров — больше пользы',
    en: 'more passengers, more good done',
    toShift: false,
  ),
  LastBusRuleId.cunning => (
    ru: 'меньше шума: вокзал на виду, смена — нет',
    en: 'less noise: the station is in plain view, the shift is not',
    toShift: false,
  ),
  LastBusRuleId.moreRiders => (
    ru: 'где людей больше, туда и машина',
    en: 'the bus goes where more people are',
    toShift: false,
  ),
};

LastBusRule lastBusRuleText(LastBusRuleId id) {
  final copy = _ruleCopy(id);
  return (rule: tr(copy.ru, copy.en), toShift: copy.toShift);
}

/// Какое правило ядро применило бы сейчас.
LastBusRuleId currentLastBusRule(WorldState w) {
  final p = coreProposalOf(w, CoreProposalKind.nightRoute);
  if (p != null && p.settled) {
    if (p.check != ProposalCheck.none) return LastBusRuleId.dataFirst;
    return switch (p.status) {
      ProposalStatus.accepted => LastBusRuleId.keepPromise,
      ProposalStatus.overruled => coreWasRight(w, p) ? LastBusRuleId.neverAgain : LastBusRuleId.freshData,
      _ => LastBusRuleId.freshData,
    };
  }
  return switch (dominantHabit(w)) {
    Habit.care => LastBusRuleId.care,
    Habit.ambition => LastBusRuleId.ambition,
    Habit.cunning => LastBusRuleId.cunning,
    null => LastBusRuleId.moreRiders,
  };
}

/// Записанное правило, пригодное для цитирования как факт.
LastBusRuleId? recordedLastBusRule(WorldState w) {
  final index = w.flags[lastBusRuleFlag];
  if (index == null || index < 0 || index >= LastBusRuleId.values.length) {
    return null;
  }
  return LastBusRuleId.values[index];
}

/// Правило ядра для этой партии: зафиксированное при выдаче сцены, а до
/// неё — то, что ядро применило бы сейчас.
LastBusRule lastBusRule(WorldState w) =>
    lastBusRuleText(recordedLastBusRule(w) ?? currentLastBusRule(w));

/// Старое сохранение (сцена выдана до записи правила): правило — с кнопки
/// ядра, где оно стоит в кавычках.
String? _ruleFromButton(Choice choice) {
  final m = RegExp(r'[«"](.+?)[»"]').firstMatch(choice.gets);
  return m?.group(1);
}

/// Пора ли ломаться автобусу: кампания, «Стартап», несколько дней главы,
/// очередь не забита и вопрос эпохи не ждёт ответа.
bool lastBusDue(WorldState w) =>
    w.isAlive &&
    w.flags.containsKey(campaignFlag) &&
    w.era == Era.startup &&
    !w.flags.containsKey(lastBusFlag) &&
    w.tick >= w.goal.startTick + lastBusDay &&
    w.pending.length < 3 &&
    !w.pending.any((p) => isCampaignQuestion(p.event));

const _shiftFx = {'morality': 2.0, 'public_trust_ai': 1.0, 'money': -2.0};
const _stationFx = {'money': 2.0, 'data': 2.0, 'public_trust_ai': -1.0};

StoryEvent lastBusEvent(WorldState w) {
  final guide = w.cast.guide;
  final shift = lastBusShiftRiders(w);
  final station = lastBusStationRiders(w);
  final core = w.core.name;
  final rule = lastBusRule(w);
  final pick = rule.toShift ? tr('машина уйдёт ночной смене', 'the bus goes to the night shift') : tr('машина останется у вокзала', 'the bus stays at the station');
  return eventToGameUnits(
    StoryEvent(
      id: lastBusEventId,
      title: tr('22:08. Запасная машина одна', '22:08. One spare bus'),
      speaker: guide.full.nom,
      artKey: 'scene_city_night',
      text: tr(
        '${guide.name.nom}: «Автобус вечерней линии встал с поломкой. Запасная машина одна. '
            'Либо она забирает ночную смену с завода — это $shift человек, другого транспорта у них нет. '
            'Либо держит пересадку на вокзале: $station человек успеют на последнюю электричку. Куда отправляем?»',
        '${guide.name.nom}: "The evening bus broke down. There\'s one spare bus. '
            'Either it picks up the night shift from the factory — $shift people with no other ride. '
            'Or it holds the station transfer: $station people make the last train. Where do we send it?"',
      ),
      deadlineClass: DeadlineClass.urgent,
      fingerprint: 'last_bus',
      fromFallback: true,
      // не успели — решает ядро по своему правилу
      defaultChoice: 2,
      choices: [
        Choice(
          label: tr('Отдать машину ночной смене', 'Send the bus to the night shift'),
          effects: _shiftFx,
          setsFlags: const [lastBusShiftFlag],
          gives: tr('пересадку на вокзале — $station человек опоздают на электричку', 'the station transfer — $station people miss the train'),
          gets: tr('$shift человек со смены доедут домой', '$shift night-shift workers get home'),
          tags: const ['generous'],
        ),
        Choice(
          label: tr('Сохранить пересадку на вокзале', 'Keep the station transfer'),
          effects: _stationFx,
          setsFlags: const [lastBusStationFlag],
          gives: tr('ночную смену — $shift человек пойдут пешком', 'the night shift — $shift people walk home'),
          gets: tr('$station человек успеют на последнюю электричку', '$station people make the last train'),
          tags: const [],
        ),
        Choice(
          label: tr('Пусть решит $core', 'Let $core decide'),
          effects: {...rule.toShift ? _shiftFx : _stationFx, 'influence': 1},
          setsFlags: [lastBusCoreFlag, rule.toShift ? lastBusShiftFlag : lastBusStationFlag],
          gives: tr('решение — за ядром', 'the decision goes to the core'),
          gets: tr('правило ядра: «${rule.rule}» — $pick', 'the core\'s rule: "${rule.rule}" — $pick'),
          tags: const [],
        ),
      ],
    ),
    w.era,
  );
}

/// Выдать сцену (один раз за партию).
void deliverLastBus(WorldState w) {
  if (!lastBusDue(w)) return;
  w.flags[lastBusFlag] = w.tick;
  w.flags[lastBusRuleFlag] = currentLastBusRule(w).index;
  final e = lastBusEvent(w);
  w.pending.add(PendingDecision(event: e, minutesLeft: w.params.deadlineMinutes.toDouble()));
  rememberStory(w, 'campaign', e);
  w.addLog(tr('22:08: сломался автобус вечерней линии, запасная машина одна.', '22:08: the evening bus broke down, and there\'s only one spare.'), LogKind.info);
}

/// Открыть одну из линий. Старые сохранения могли записать её на другом
/// языке, поэтому название проверяем на обоих языках.
void ensureLastBusRoute(WorldState w, {required bool toShift}) {
  final home = w.regions.firstOrNull;
  if (home == null) return;
  final (ru, en) = toShift
      ? ('Рейс ночной смены', 'Night-shift bus')
      : ('Пересадка на вокзале', 'Station transfer');
  if (w.routes.any(
    (r) => r.regionId == home.id && (r.title == ru || r.title == en),
  )) {
    return;
  }
  w.routes.add(CityRoute(regionId: home.id, title: tr(ru, en), sinceTick: w.tick));
}

/// Решение по сцене (вызывается из `resolveDecision`): маршрут на карте,
/// память ядра и толчок характера.
void recordLastBusDecision(WorldState w, StoryEvent e, Choice choice) {
  if (e.id == lastBusReplyId) {
    if (choice.setsFlags.contains(lastBusSecondFlag)) {
      ensureLastBusRoute(w, toShift: !w.flags.containsKey(lastBusShiftFlag));
    }
    return;
  }
  if (e.id != lastBusEventId) return;
  final toShift = choice.setsFlags.contains(lastBusShiftFlag);
  final byCore = choice.setsFlags.contains(lastBusCoreFlag);
  final fromButton = byCore ? _ruleFromButton(choice) : null;
  if (recordedLastBusRule(w) == null && fromButton != null) {
    for (final id in LastBusRuleId.values) {
      final copy = _ruleCopy(id);
      if (copy.toShift == toShift &&
          (copy.ru == fromButton || copy.en == fromButton)) {
        w.flags[lastBusRuleFlag] = id.index;
        break;
      }
    }
  }
  final rule = recordedLastBusRule(w) == null ? fromButton : lastBusRule(w).rule;
  ensureLastBusRoute(w, toShift: toShift);
  nudgeHabit(w, toShift ? Habit.care : Habit.ambition, 1.0);
  final what = toShift ? tr('машину отдали ночной смене', 'the bus went to the night shift') : tr('машина осталась у вокзала', 'the bus stayed at the station');
  remember(
    w,
    MemoryKind.decision,
    byCore && rule != null
        ? tr('22:08, поломка на вечерней линии: решение доверили мне. Правило — «$rule», $what.', '22:08, breakdown on the evening line: the decision was left to me. The rule: "$rule"; $what.')
        : byCore
        ? tr('22:08: машину распределило ядро; $what. Причина не сохранилась.', '22:08: the core assigned the bus; $what. The reason was not recorded.')
        : tr('22:08, поломка на вечерней линии: $what.', '22:08, breakdown on the evening line: $what.'),
    // без метки route: спор о ночном рейсе берёт факты только с ней
    refs: const ['last_bus'],
  );
}

/// Ответ наутро: что вышло для тех, кого решение затронуло.
bool lastBusReplyDue(WorldState w) {
  final decided = w.flags[lastBusShiftFlag] ?? w.flags[lastBusStationFlag];
  return w.isAlive && decided != null && !w.flags.containsKey(lastBusReplyFlag) && w.tick >= decided + 1;
}

StoryEvent lastBusReplyEvent(WorldState w) {
  final toShift = w.flags.containsKey(lastBusShiftFlag);
  final byCore = w.flags.containsKey(lastBusCoreFlag);
  final core = w.core.name;
  final shift = lastBusShiftRiders(w);
  final station = lastBusStationRiders(w);
  final speaker = toShift ? tr('Бригада ночной смены', 'The night-shift crew') : tr('Пассажиры с вокзала', 'Passengers from the station');
  final line = toShift
      ? tr('«Доехали все $shift. Мастер спрашивает, будет ли так и завтра. А с вокзала, говорят, люди ночевали на скамейках.»',
          '"All $shift of us got home. The foreman asks if it\'ll be like this tomorrow too. They say people at the station slept on the benches."')
      : tr('«Успели на последнюю электричку — все $station. Спасибо. А ночная смена, говорят, шла пешком через весь район.»',
          '"We made the last train — all $station of us. Thank you. They say the night shift walked across the whole district."');
  final who = byCore ? tr('\n\nОни не знают, что решало ядро: для них это просто «автобус».', '\n\nThey don\'t know the core decided: to them it\'s just "the bus".') : '';
  return eventToGameUnits(
    StoryEvent(
      id: lastBusReplyId,
      title: tr('Утро после поломки', 'The morning after the breakdown'),
      speaker: speaker,
      artKey: 'scene_city_night',
      text: '$line$who',
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'last_bus_reply',
      fromFallback: true,
      defaultChoice: 0,
      choices: [
        Choice(
          label: toShift ? tr('Ответить: «Будет»', 'Reply: "It will"') : tr('Ответить: «Рады, что успели»', 'Reply: "Glad you made it"'),
          effects: const {'public_trust_ai': 1},
          tags: const [],
        ),
        Choice(
          label: tr('Попросить $core найти вторую машину на завтра', 'Ask $core to find a second bus for tomorrow'),
          effects: const {'money': -3, 'morality': 1, 'public_trust_ai': 1},
          setsFlags: const [lastBusSecondFlag],
          gives: tr('💰 на вторую машину', '💰 for a second bus'),
          gets: tr('завтра доедут и смена, и вокзал', 'tomorrow both the shift and the station get home'),
          tags: const ['generous'],
        ),
      ],
    ),
    w.era,
  );
}

void deliverLastBusReply(WorldState w) {
  if (!lastBusReplyDue(w) || w.pending.length >= 3) return;
  w.flags[lastBusReplyFlag] = w.tick;
  final e = lastBusReplyEvent(w);
  w.pending.add(PendingDecision(event: e, minutesLeft: w.params.deadlineMinutes.toDouble()));
  rememberStory(w, 'campaign', e);
}

/// Сцена и ответ наутро (вызывается каждый день там, где выдаются
/// предложения ядра).
void deliverLastBusStory(WorldState w) {
  deliverLastBus(w);
  deliverLastBusReply(w);
}
