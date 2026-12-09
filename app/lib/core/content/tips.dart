import '../l10n.dart';
import '../models.dart';
import '../sim/actions.dart' show hireCost;
import '../sim/compute.dart' show isThrottling;

/// Обучение первой главой: подсказка приходит в тот момент, когда
/// ситуация впервые случилась (троттлинг, след, Рубильник), а не одной
/// плашкой на старте. Каждая показывается один раз на профиль; опытный
/// игрок (с [tipRunsLimit] сыгранных партий) их не видит.
class Tip {
  final String id;
  final String Function(WorldState w) text;

  /// Куда ведёт «Показать»: 0 «Ядро», 1 «Агенты», 2 «Карта», 3 «Лента»;
  /// null — кнопки нет.
  final int? tab;
  final bool Function(WorldState w) when;
  const Tip(this.id, this.text, this.when, {this.tab});
}

/// После стольких партий подсказки больше не нужны.
const tipRunsLimit = 3;

/// Вкладки, куда ведут подсказки.
const tipTabCore = 0, tipTabAgents = 1, tipTabMap = 2, tipTabFeed = 3;

/// Порядок — приоритет: срочное (Рубильник, троттлинг) раньше советов.
final tips = <Tip>[
  Tip(
    'rubilnik',
    (w) => tr('⏻ Рубильник проснулся: на 100% ИИ отключат по всему миру. Он спадает, когда общая тревога 👁 опускается, а с 30% открывается мини-игра «Протокол отмены».',
        '⏻ Rubilnik has woken up: at 100% the AI is shut down worldwide. It falls back when global 👁 alarm drops, and from 30% the "Override Protocol" mini-game opens.'),
    (w) => w.rubilnik >= 5,
    tab: tipTabCore,
  ),
  Tip(
    'throttle',
    (w) => tr('⚡ ТРОТТЛИНГ: модулям и агентам не хватает мощности, всё работает медленнее. Выключите модуль на «Ядре» или захватите регионы с устройствами.',
        '⚡ THROTTLING: modules and agents lack compute, everything runs slower. Turn off a module on "Core" or take regions with devices.'),
    isThrottling,
    tab: tipTabCore,
  ),
  Tip(
    'debt',
    (w) => tr('💰 Вы в долгу: пока деньги ниже нуля, верность агентов тает, а слишком долгий долг кончает партию банкротством. Помогут модуль, который приносит кредиты, и выгодные решения в карточках.',
        '💰 You are in debt: while money is below zero your agents\' loyalty melts, and debt that lasts too long ends the run in bankruptcy. A module that earns credits and well-paid card choices will help.'),
    (w) => w.res.money < 0,
    tab: tipTabCore,
  ),
  Tip(
    'trace',
    (w) {
      final r = _hottest(w);
      return tr('👁 След в регионе «${r.name}» — ${r.trace.round()}%. На 50% там цензура: границы закрыты, данных вдвое меньше. След остывает сам, а каждое задание там его поднимает.',
          '👁 Trace in ${r.name} is ${r.trace.round()}%. At 50% it censors: borders close, half the data. Trace cools on its own, and every mission there raises it.');
    },
    (w) => w.regions.any((r) => r.trace >= 30 && !r.closed),
    tab: tipTabMap,
  ),
  Tip(
    'hallucination',
    (w) => tr('🧠 Модель начинает бредить: задания и модули чаще сбоят. Дообучение на «Ядре» снижает галлюцинации за 📊.',
        '🧠 The model is starting to rave: missions and modules fail more often. Fine-tuning on "Core" lowers hallucinations for 📊.'),
    (w) => w.hallucination >= 50,
    tab: tipTabCore,
  ),
  Tip(
    'time',
    (w) => tr('⏱ Время идёт само: ▶ запускает дни, 1x–3x — скорость. Карточка события ставит игру на паузу, пока вы решаете.',
        '⏱ Time runs on its own: ▶ starts the days, 1x–3x sets the speed. An event card pauses the game while you decide.'),
    (w) => w.mode == GameMode.session && w.tick < 2,
  ),
  Tip(
    'hire',
    (w) => tr('🕵 Агенты выполняют задания в регионах — так растёт ваша доля мира. Наймите первого на вкладке «Агенты».',
        '🕵 Agents run missions in regions — that is how your share of the world grows. Hire your first one on the "Agents" tab.'),
    (w) => w.tick >= 3 && w.agents.isEmpty && w.res.money >= hireCost(w, AgentClass.hacker).money,
    tab: tipTabAgents,
  ),
  Tip(
    'idle_agent',
    (w) {
      final a = w.agents.firstWhere((a) => a.isIdle);
      return tr('🗺 ${a.name} без дела. Коснитесь региона на «Карте» и отправьте на задание: удача растит долю, провал — след.',
          '🗺 ${a.name} is idle. Tap a region on the "Map" and send them on a mission: success grows your share, failure leaves trace.');
    },
    (w) => w.agents.any((a) => a.isIdle) && w.agents.every((a) => a.mission == null),
    tab: tipTabMap,
  ),
  Tip(
    'module_ready',
    (w) => tr('🧩 Модуль обучен, но выключен. Включите его на «Ядре»: он заработает, но займёт ⚡ мощность.',
        '🧩 A module is trained but switched off. Turn it on at "Core": it starts working but takes ⚡ compute.'),
    (w) => w.research.any((id) => !w.activeModules.contains(id)),
    tab: tipTabCore,
  ),
  Tip(
    'news',
    (w) => tr('📰 В ленте новости реального мира в пародии: они двигают законы, рынок и доверие к ИИ. Крупная новость приходит сценой с выбором.',
        '📰 The feed has parodies of real-world news: they move laws, markets and trust in AI. Big news arrives as a scene with a choice.'),
    (w) => w.newsFeed.isNotEmpty,
    tab: tipTabFeed,
  ),
];

Region _hottest(WorldState w) => w.regions.reduce((a, b) => b.trace > a.trace ? b : a);

/// Подсказка, которую стоит показать сейчас (null — нечего).
Tip? currentTip(WorldState w, Set<String> seen) {
  for (final t in tips) {
    if (!seen.contains(t.id) && t.when(w)) return t;
  }
  return null;
}
