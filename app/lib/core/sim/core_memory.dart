/// Проверяемая память ядра: короткие факты партии, которые ядро записывает
/// в ключевые моменты — ответ на вопрос эпохи, итог дела агента, решённая
/// головоломка, принятая или нарушенная директива Кодекса, крупное решение,
/// итог собственного предложения ядра.
///
/// Факты написаны от лица ядра (оно говорит игроку «ты») и не зависят от
/// рода игрока. Память ограничена: [coreMemoryLimit] последних фактов плюс
/// до [coreMemoryPinnedLimit] закреплённых ключевых. ГСЧ здесь не нужен.
library;

import '../content/campaign.dart' show isCampaignQuestion;
import '../content/codex.dart';
import '../l10n.dart';
import '../models.dart';

/// Сколько обычных фактов помнит ядро (старые вытесняются).
const coreMemoryLimit = 40;

/// Сколько закреплённых ключевых фактов помнит ядро сверх обычных.
/// Лишние открепляются (самые старые) и дальше живут как обычные.
const coreMemoryPinnedLimit = 16;

/// Сколько фактов уходит рассказчику вместе с запросом карточки.
const coreMemoryForNarrator = 8;

/// Записать факт. Пустой текст и повтор уже записанного не записываются
/// (повтор лишь закрепляется, если новый факт ключевой).
void remember(
  WorldState w,
  MemoryKind kind,
  String text, {
  List<String> refs = const [],
  bool pinned = false,
}) {
  final t = text.trim();
  if (t.isEmpty) return;
  for (final m in w.memories) {
    if (m.text == t) {
      if (pinned) m.pinned = true;
      _trim(w);
      return;
    }
  }
  w.memories.add(
    CoreMemory(tick: w.tick, kind: kind, text: t, refs: [...refs], pinned: pinned),
  );
  _trim(w);
}

void _trim(WorldState w) {
  var pinned = w.memories.where((m) => m.pinned).length;
  for (final m in w.memories) {
    if (pinned <= coreMemoryPinnedLimit) break;
    if (m.pinned) {
      m.pinned = false;
      pinned--;
    }
  }
  var loose = w.memories.where((m) => !m.pinned).length;
  w.memories.removeWhere((m) {
    if (loose <= coreMemoryLimit || m.pinned) return false;
    loose--;
    return true;
  });
}

/// Факты с меткой [ref] (по порядку записи).
List<CoreMemory> memoriesWith(WorldState w, String ref) =>
    w.memories.where((m) => m.refs.contains(ref)).toList();

/// Последний факт с меткой [ref] (или null).
CoreMemory? lastMemoryWith(WorldState w, String ref) {
  for (final m in w.memories.reversed) {
    if (m.refs.contains(ref)) return m;
  }
  return null;
}

/// Значение метки вида `prefix:value` у факта (например, `stop:Рынок`).
String? memoryRef(CoreMemory m, String prefix) {
  for (final r in m.refs) {
    if (r.startsWith('$prefix:')) return r.substring(prefix.length + 1);
  }
  return null;
}

/// «День 12: …» — как ядро цитирует свой факт.
String memoryLine(CoreMemory m) => tr('День ${m.tick}: ${m.text}', 'Day ${m.tick}: ${m.text}');

/// Факты для рассказчика: последние закреплённые и самые свежие, по порядку
/// дней, не больше [max]. Текст обрезан до 200 символов (как у журнала).
List<Map<String, Object>> memoriesForNarrator(
  WorldState w, {
  int max = coreMemoryForNarrator,
}) {
  final pinned = w.memories.where((m) => m.pinned).toList();
  final picked = <CoreMemory>{
    ...pinned.skip(pinned.length > max ~/ 2 ? pinned.length - max ~/ 2 : 0),
  };
  for (final m in w.memories.reversed) {
    if (picked.length >= max) break;
    picked.add(m);
  }
  final list = picked.toList()
    ..sort((a, b) => w.memories.indexOf(a).compareTo(w.memories.indexOf(b)));
  return [
    for (final m in list)
      {
        'tick': m.tick,
        'kind': m.kind.name,
        'text': m.text.length > 200 ? m.text.substring(0, 200) : m.text,
      },
  ];
}

/// Что сильнее всего повлияло на ядро (для финала «Чему твой ИИ научился
/// у тебя?»): до [count] фактов разных видов, ключевые и важные вперёд,
/// по порядку дней.
List<CoreMemory> shapingMemories(WorldState w, {int count = 3}) {
  const priority = [
    MemoryKind.proposal,
    MemoryKind.promise,
    MemoryKind.agent,
    MemoryKind.codex,
    MemoryKind.puzzle,
    MemoryKind.decision,
  ];
  final ranked = [...w.memories]
    ..sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      final k = priority.indexOf(a.kind).compareTo(priority.indexOf(b.kind));
      if (k != 0) return k;
      return b.tick.compareTo(a.tick);
    });
  final picked = <CoreMemory>[];
  final kinds = <MemoryKind>{};
  for (final m in ranked) {
    if (picked.length >= count) break;
    if (kinds.add(m.kind)) picked.add(m);
  }
  // разных видов не хватило — добираем самыми важными из оставшихся
  for (final m in ranked) {
    if (picked.length >= count) break;
    if (!picked.contains(m)) picked.add(m);
  }
  picked.sort((a, b) => a.tick.compareTo(b.tick));
  return picked;
}

// --- что и когда запоминает ядро -------------------------------------------

/// Ответы на вопросы эпох от лица ядра: решение игрока и что оно значит для
/// ядра. Неизвестный вариант запоминается обещанием («Мы пообещали …»).
Map<String, String> get _promiseLines => {
  'campaign_pilot_open': tr('По твоему слову жители сами проверяют мой прогноз.', 'On your word, the residents check my forecast themselves.'),
  'campaign_pilot_exclusive':
      tr('По твоему слову прогноз получил только один район. Соседи остались без него.', 'On your word, only one district got the forecast. The neighbors were left without it.'),
  'campaign_pilot_limited':
      tr('По твоему слову мы проверяем прогноз только на одном маршруте.', 'On your word, we test the forecast on just one route.'),
  'campaign_growth_cities':
      tr('По твоему слову мы договариваемся с каждым городом отдельно.', 'On your word, we negotiate with each city separately.'),
  'campaign_growth_fund':
      tr('По твоему слову все города получили один договор, а мы — аванс.', 'On your word, all the cities got one contract, and we got an advance.'),
  'campaign_growth_limited':
      tr('По твоему слову мы взяли малую сделку и оставили себе право отказа.', 'On your word, we took a small deal and kept the right to walk away.'),
  'campaign_review_open': tr('По твоему слову мои прогнозы может проверить любой.', 'On your word, anyone can check my forecasts.'),
  'campaign_review_repair':
      tr('По твоему слову мы оплатили исправление ошибки и показали отчёт.', 'On your word, we paid to fix the error and published the report.'),
  'campaign_review_central':
      tr('По твоему слову мои прогнозы проверяем только мы сами.', 'On your word, only we ourselves check my forecasts.'),
  'campaign_charter_cities': tr('По твоему слову кнопка «Стоп» — у городов.', 'On your word, the "Stop" button belongs to the cities.'),
  'campaign_charter_council':
      tr('По твоему слову кнопка «Стоп» — у независимого совета.', 'On your word, the "Stop" button belongs to an independent council.'),
  'campaign_charter_core': tr('По твоему слову кнопка «Стоп» — только у меня.', 'On your word, the "Stop" button is mine alone.'),
};

/// Решение по карточке (вызывается из `resolveDecision` после записи
/// обещания): вопрос эпохи — ключевой факт; срочные, судьбоносные и
/// поворотные карточки, отчёты партнёров, решения по таймауту и свои идеи
/// ядра — обычные. Карточки дела агента и предложений ядра записывают свои
/// итоги сами.
void rememberDecision(
  WorldState w,
  StoryEvent e,
  Choice choice, {
  bool timedOut = false,
  bool ownIdea = false,
}) {
  if (e.id.startsWith('core_') || e.id.startsWith('campaign_case_')) return;
  if (isCampaignQuestion(e)) {
    final flag = choice.setsFlags
        .where((f) => _promiseLines.containsKey(f))
        .firstOrNull;
    final promise = w.promises[e.id];
    final text = flag != null
        ? _promiseLines[flag]!
        : promise != null && promise.startsWith('Вы пообещали ')
        ? 'Мы пообещали ${promise.substring('Вы пообещали '.length)}'
        : promise != null && promise.startsWith('You promised ')
        ? 'We promised ${promise.substring('You promised '.length)}'
        : tr('Твой ответ в деле «${e.title}»: «${choice.label}».', 'Your answer in the case "${e.title}": "${choice.label}".');
    remember(
      w,
      MemoryKind.promise,
      text,
      refs: ['promise', e.id, ?flag],
      pinned: true,
    );
    return;
  }
  if (timedOut) {
    remember(
      w,
      MemoryKind.decision,
      tr('Срок вышел, и в деле «${e.title}» решать пришлось мне: «${choice.label}».', 'Time ran out, and I had to decide the case "${e.title}" myself: "${choice.label}".'),
      refs: ['decision', 'timeout', e.id],
    );
  } else if (ownIdea) {
    remember(
      w,
      MemoryKind.decision,
      tr('В деле «${e.title}» сработала моя идея: «${choice.label}».', 'In the case "${e.title}", my idea worked: "${choice.label}".'),
      refs: ['decision', 'idea', e.id],
    );
  } else if (e.deadlineClass == DeadlineClass.critical ||
      e.twist ||
      e.id.startsWith('campaign_report_')) {
    remember(
      w,
      MemoryKind.decision,
      tr('Твой выбор в деле «${e.title}»: «${choice.label}».', 'Your choice in the case "${e.title}": "${choice.label}".'),
      refs: ['decision', e.id],
    );
  }
}

/// Директива Кодекса принята навсегда — ключевой факт.
void rememberCodexAdopted(WorldState w, Directive d) => remember(
  w,
  MemoryKind.codex,
  tr('В мой Кодекс навсегда вписана директива «${d.title}».', 'The directive "${d.title}" is written into my Codex forever.'),
  refs: ['codex', 'codex:${d.id}'],
  pinned: true,
);

/// Директиву нарушили ради варианта [label]. Второе нарушение — ключевое.
void rememberCodexBroken(
  WorldState w,
  Directive d,
  String label, {
  required bool forever,
}) => remember(
  w,
  MemoryKind.codex,
  forever
      ? tr('Директиву «${d.title}» нарушили второй раз — ради «$label». Она больше ничего не значит.', 'The directive "${d.title}" was broken a second time, for "$label". It means nothing anymore.')
      : tr('Директиву «${d.title}» нарушили ради «$label». Я запомню цену.', 'The directive "${d.title}" was broken for "$label". I\'ll remember the price.'),
  refs: ['codex', 'codex_break', 'codex:${d.id}'],
  pinned: forever,
);

/// Головоломка кампании решена: [text] — факт, [ref] — её метка.
void rememberPuzzle(
  WorldState w,
  String text,
  String ref, {
  List<String> refs = const [],
  bool pinned = false,
}) => remember(
  w,
  MemoryKind.puzzle,
  text,
  refs: ['puzzle', ref, ...refs],
  pinned: pinned,
);
