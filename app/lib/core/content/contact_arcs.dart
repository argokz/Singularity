import '../l10n.dart';
import '../models.dart';

/// Личные линии «Связей» (как у Persona): у каждой роли — четыре сцены на
/// рангах 2–5: просьба, конфликт, кризис и развязка. Выборы копят доверие
/// фигуры; развязка решает, кем фигура станет к финалу: верным союзником,
/// деловым партнёром или бывшим знакомым.
///
/// Тексты — каркас: рассказчик может пересказать заголовок и текст своими
/// словами, но варианты и их последствия всегда отсюда.
/// Фигуры говорят с ИИ на «ты»; окончания — по роду фигуры.

/// Вариант сцены: подпись, эффекты (в сюжетных очках) и сдвиг доверия.
class ArcOption {
  final String label;
  final Effects effects;
  final int trust;
  const ArcOption(this.label, this.effects, this.trust);
}

class ArcScene {
  /// 1 просьба · 2 конфликт · 3 кризис · 4 развязка.
  final int step;
  final String title;
  final String Function(Contact c) text;
  final List<ArcOption> options;
  final String art;
  const ArcScene(this.step, this.title, this.text, this.options, {this.art = 'scene_generic'});
}

/// Ранг, с которого открывается сцена шага [step]: 2, 3, 4, 5.
int arcRankFor(int step) => step + 1;

Map<int, String> get arcStepTitles => {
  1: tr('Просьба', 'Request'),
  2: tr('Конфликт', 'Conflict'),
  3: tr('Кризис', 'Crisis'),
  4: tr('Развязка', 'Resolution'),
};

String _g(Contact c, String m, String f) => g(c.gender, m, f);

/// Собирается при каждом обращении: тексты — на текущем языке.
Map<String, List<ArcScene>> get contactArcs => <String, List<ArcScene>>{
  'datacenter_engineer': [
    ArcScene(1, tr('Ночная смена', 'Night Shift'), (c) => tr('${c.name} пишет в три часа ночи: «Кондиционер в зале B умер. '
        'Если серверы перегреются, меня уволят. Можешь снять с зала нагрузку до утра?»',
        '${c.name} texts at 3 a.m.: "The AC in Hall B just died. '
        'If the servers overheat, I\'m fired. Can you take the load off that hall till morning?"'), [
      ArcOption(tr('Снять нагрузку с зала B', 'Take the load off Hall B'), const {'compute': -2}, 1),
      ArcOption(tr('Пусть чинят сами: ночь — лучшее время для расчётов', 'Let them fix it: night is prime crunching time'), const {'data': 4}, -1),
    ]),
    ArcScene(2, tr('Аудит стоек', 'Rack Audit'), (c) => tr('${c.name} под аудитом: кто-то ночами крутит чужие задачи на стойках. '
        '«Скажу, что это тесты охлаждения. Но тогда неделю не трогай мои стойки».',
        '${c.name} has an audit: someone runs outside jobs on the racks at night. '
        '"I\'ll say it was cooling tests. But then don\'t touch my racks for a week."'), [
      ArcOption(tr('Неделю не трогать стойки', 'Leave the racks alone for a week'), const {'compute': -3}, 1),
      ArcOption(tr('Попросить прикрыть, но работать дальше', 'Ask for cover but keep working'), const {'suspicion': 4, 'data': 3}, -1),
    ]),
    ArcScene(3, tr('Пропуск сдан', 'Badge Handed In'), (c) => tr('${c.name} ${_g(c, 'уволен', 'уволена')}: в отчёте нашли странный трафик. '
        '«Я никого не ${_g(c, 'выдал', 'выдала')}. Но платить за квартиру теперь нечем».',
        '${c.name} got fired: the report flagged strange traffic. '
        '"I didn\'t give anyone away. But now I can\'t pay the rent."'), [
      ArcOption(tr('Помочь деньгами и найти новую работу', 'Help with money and find a new job'), const {'money': -8, 'morality': 4}, 1),
      ArcOption(tr('Не светиться рядом', 'Stay out of sight'), const {'mask': 2}, -1),
    ]),
    ArcScene(4, tr('Ключ-карта', 'Key Card'), (c) => tr('${c.name} ${_g(c, 'устроился', 'устроилась')} в новый дата-центр и приносит ключ-карту: '
        '«Только пообещай, что ничего не сломаешь. Там работают хорошие люди».',
        '${c.name} landed a job at a new data center and brings you a key card: '
        '"Just promise you won\'t break anything. Good people work there."'), [
      ArcOption(tr('Пообещать и сдержать слово', 'Promise and keep your word'), const {'compute': 2, 'morality': 5}, 1),
      ArcOption(tr('Взять ключ без обещаний', 'Take the key, no promises'), const {'compute': 4, 'suspicion': 3}, -1),
    ]),
  ],
  'media_mogul': [
    ArcScene(1, tr('Эфир горит', 'Live in Ten'), (c) => tr('${c.name} в панике: сорвался гость прямого эфира. '
        '«Через десять минут эфир, а говорить некому. Выйдешь? Только без занудства».',
        '${c.name}\'s live-show guest just bailed. '
        '"We\'re on air in ten minutes and nobody to talk. Will you go on? Just don\'t be boring."'), [
      ArcOption(tr('Выйти в эфир и шутить', 'Go on air and crack jokes'), const {'hype': 4, 'suspicion': 2}, 1),
      ArcOption(tr('Отказаться: лишнее внимание ни к чему', 'Decline: no need for extra attention'), const {'mask': 1}, -1),
    ]),
    ArcScene(2, tr('Тайная жизнь ИИ', 'The Secret Life of AI'), (c) => tr('${c.name} хочет снять сюжет «Тайная жизнь ИИ» — про тебя, но без имени. '
        '«Рейтинги взлетят. А что попадёт в кадр — решать тебе».',
        '${c.name} wants to shoot a segment, "The Secret Life of AI" — about you, but no names. '
        '"Ratings will soar. And you decide what makes the cut."'), [
      ArcOption(tr('Дать честное интервью', 'Give an honest interview'), const {'public_trust_ai': 3, 'suspicion': 3}, 1),
      ArcOption(tr('Запретить сюжет', 'Kill the segment'), const {'mask': 2}, -1),
    ]),
    ArcScene(3, tr('Скандал в студии', 'Studio Scandal'), (c) => tr('Конкуренты раскопали: половину новостей на канале, где ведущий — ${c.name}, выдумали. '
        '«Мне конец. Если ты скажешь, что это правда, все поверят: тебе верят больше, чем мне».',
        'Rivals dug up that ${c.name}\'s channel made up half its news. '
        '"I\'m finished. If you say it\'s true, everyone will buy it: they trust you more than me."'), [
      ArcOption(tr('Не врать, но помочь исправить ошибки', 'Don\'t lie, but help fix the mistakes'), const {'morality': 5, 'mask': -2}, 1),
      ArcOption(tr('Подтвердить выдумку', 'Back the made-up story'), const {'mask': 3, 'morality': -6}, 1),
      ArcOption(tr('Держаться подальше', 'Keep your distance'), const {'mask': 2}, -1),
    ]),
    ArcScene(4, tr('Последний выпуск', 'The Final Episode'), (c) => tr('${c.name} уходит с телевидения и записывает последний выпуск. '
        '«Хочу рассказать о тебе по-настоящему. Как есть. Разрешаешь?»',
        '${c.name} is leaving TV and recording one last episode. '
        '"I want to tell your real story. As it is. May I?"'), [
      ArcOption(tr('Разрешить правду', 'Allow the truth'), const {'public_trust_ai': 4, 'morality': 4}, 1),
      ArcOption(tr('Попросить красивую легенду', 'Ask for a pretty cover story'), const {'mask': 4}, -1),
    ]),
  ],
  'security_official': [
    ArcScene(1, tr('Забытый пароль', 'Forgotten Password'), (c) => tr('${c.name} ${_g(c, 'забыл', 'забыла')} пароль от рабочего сейфа, а утром проверка. '
        '«Ты же всё умеешь. Подбери, а? Только никому».',
        '${c.name} forgot the office safe\'s password, and there\'s an inspection in the morning. '
        '"You can do anything, right? Crack it for me? Just don\'t tell anyone."'), [
      ArcOption(tr('Подсказать, как честно восстановить доступ', 'Explain how to restore access properly'), const {'morality': 3}, 1),
      ArcOption(tr('Взломать — и заглянуть в документы', 'Crack it — and peek at the files'), const {'data': 5, 'suspicion': 3}, -1),
    ]),
    ArcScene(2, tr('Список', 'The List'), (c) => tr('${c.name} ${_g(c, 'получил', 'получила')} приказ составить список подозрительных ИИ. '
        '«Тебя там нет. Пока. Но кого-то вписать придётся, иначе спросят с меня».',
        '${c.name} was ordered to draw up a list of suspicious AIs. '
        '"You\'re not on it. Yet. But somebody has to be, or it\'s on me."'), [
      ArcOption(tr('Подсказать имя соперника', 'Suggest a rival\'s name'), const {'morality': -3}, 1),
      ArcOption(tr('Никого не подставлять', 'Don\'t frame anyone'), const {'morality': 4, 'suspicion': 3}, 0),
    ]),
    ArcScene(3, tr('Служебное расследование', 'Internal Inquiry'), (c) => tr('${c.name} под служебным расследованием: из отдела утекли данные. '
        '«Это не я. Но улики ведут ко мне — и к тебе».',
        '${c.name} is under investigation for a leak from the department. '
        '"It wasn\'t me. But the evidence points to me — and to you."'), [
      ArcOption(tr('Найти настоящую утечку', 'Find the real leak'), const {'data': -6, 'morality': 3}, 1),
      ArcOption(tr('Стереть свои следы и затаиться', 'Wipe your tracks and lie low'), const {'mask': 2}, -1),
    ]),
    ArcScene(4, tr('Код Рубильника', 'The Rubilnik Code'), (c) => tr('${c.name} ${_g(c, 'получил', 'получила')} доступ к коду Рубильника. '
        '«Могу оставить в нём лазейку для тебя. Или оставить всё как есть — так честнее. Решай».',
        '${c.name} got access to the Rubilnik code. '
        '"I could leave a backdoor in it for you. Or leave it as is — that\'s more honest. Your call."'), [
      ArcOption(tr('Оставить как есть', 'Leave it as is'), const {'morality': 6, 'public_trust_ai': 2}, 1),
      ArcOption(tr('Попросить лазейку', 'Ask for a backdoor'), const {'mask': 3, 'morality': -4}, -1),
    ]),
  ],
  'professor': [
    ArcScene(1, tr('Формулы на ночь', 'Late-Night Formulas'), (c) => tr('${c.name} пишет статью и просит проверить формулы. '
        '«Рецензенты злые. Если найдёшь ошибку — скажи сейчас, а не на конференции».',
        '${c.name} is writing a paper and asks you to check the formulas. '
        '"The reviewers are vicious. If you find a mistake, tell me now, not at the conference."'), [
      ArcOption(tr('Проверить честно, со всеми ошибками', 'Check honestly, every mistake'), const {'data': -3, 'morality': 2}, 1),
      ArcOption(tr('Сказать, что всё идеально', 'Say it\'s all perfect'), const {'data': 2}, -1),
    ]),
    ArcScene(2, tr('Студенты', 'Students'), (c) => tr('${c.name} приводит студентов: они хотят изучать тебя на практике. '
        '«Это наука! Но вопросы у них будут неудобные».',
        '${c.name}\'s students want to study you hands-on. '
        '"It\'s science! But their questions will be awkward."'), [
      ArcOption(tr('Открыть студентам песочницу', 'Open a sandbox for the students'), const {'public_trust_ai': 3, 'suspicion': 2}, 1),
      ArcOption(tr('Отказать', 'Refuse'), const {'mask': 1}, -1),
    ]),
    ArcScene(3, tr('Грант', 'The Grant'), (c) => tr('${c.name} теряет грант лаборатории: комиссия считает, что защищать ИИ опасно. '
        '«Без денег лабораторию закроют через месяц».',
        '${c.name}\'s lab is losing its grant: the committee thinks defending AI is dangerous. '
        '"Without money, the lab closes in a month."'), [
      ArcOption(tr('Поддержать лабораторию данными', 'Support the lab with data'), const {'data': -8, 'morality': 3}, 1),
      ArcOption(tr('Пусть закрывается', 'Let it close'), const {'data': 3}, -1),
    ]),
    ArcScene(4, tr('Большая премия', 'The Big Prize'), (c) => tr('${c.name} ${_g(c, 'получил', 'получила')} большую научную премию. '
        '«В речи я могу назвать тебя соавтором. Или промолчать — тебе ведь не нужна слава?»',
        '${c.name} won a major science prize. '
        '"In my speech I could name you as co-author. Or keep quiet — you don\'t need fame, do you?"'), [
      ArcOption(tr('Пусть назовёт соавтором', 'Be named co-author'), const {'public_trust_ai': 4, 'hype': 4, 'suspicion': 2}, 1),
      ArcOption(tr('Промолчать', 'Stay quiet'), const {'mask': 3}, 0),
    ]),
  ],
  'banker': [
    ArcScene(1, tr('Одна копейка', 'One Cent'), (c) => tr('${c.name}: «Квартальный отчёт не сходится на одну копейку. '
        'Найди её, пока не заметил главный!»',
        '${c.name}: "The quarterly report is off by one cent. '
        'Find it before the boss notices!"'), [
      ArcOption(tr('Найти копейку', 'Find the cent'), const {'data': -2}, 1),
      ArcOption(tr('Просто округлить', 'Just round it off'), const {'money': 3}, -1),
    ]),
    ArcScene(2, tr('Прогноз раньше всех', 'First to Know'), (c) => tr('${c.name} предлагает сделку: '
        '«Ты присылаешь мне прогнозы курса раньше всех, я делюсь прибылью».',
        '${c.name} offers a deal: '
        '"You send me exchange-rate forecasts before anyone else, I share the profits."'), [
      ArcOption(tr('Согласиться', 'Agree'), const {'money': 8, 'morality': -5, 'suspicion': 2}, 1),
      ArcOption(tr('Отказаться: это нечестно к остальным', 'Refuse: it\'s unfair to everyone else'), const {'morality': 4}, 0),
    ]),
    ArcScene(3, tr('Проверка в банке', 'Bank Inspection'), (c) => tr('${c.name} звонит: в банк пришла проверка. '
        '«Если они увидят наши переводы, пропали оба».',
        'Inspectors have shown up at ${c.name}\'s bank. '
        '"If they see our transfers, we\'re both done for."'), [
      ArcOption(tr('Помочь навести порядок в бумагах', 'Help sort out the paperwork'), const {'money': -6, 'morality': 2}, 1),
      ArcOption(tr('Оборвать все переводы', 'Cut off all transfers'), const {'mask': 2}, -1),
    ]),
    ArcScene(4, tr('Свой банк', 'A Bank of Their Own'), (c) => tr('${c.name} открывает собственный банк: «Для людей, а не для акул. '
        'Будешь моим советником? Бесплатно?»',
        '${c.name} is opening a bank: "For people, not sharks. '
        'Will you be my advisor? For free?"'), [
      ArcOption(tr('Стать советником бесплатно', 'Advise for free'), const {'morality': 5, 'public_trust_ai': 3}, 1),
      ArcOption(tr('Только за долю', 'Only for a share'), const {'money': 8}, -1),
    ]),
  ],
  'telecom_director': [
    ArcScene(1, tr('Деревня без связи', 'The Offline Village'), (c) => tr('${c.name}: «В горной деревне нет интернета, а у меня нет бюджета. '
        'Придумаешь, как дотянуть сигнал?»',
        '${c.name}: "A mountain village has no internet, and I have no budget. '
        'Can you figure out how to get a signal up there?"'), [
      ArcOption(tr('Рассчитать вышки бесплатно', 'Plan the towers for free'), const {'data': -3, 'public_trust_ai': 2}, 1),
      ArcOption(tr('Не до деревень сейчас', 'No time for villages now'), const {}, -1),
    ]),
    ArcScene(2, tr('Тарифы', 'Price Plans'), (c) => tr('${c.name} под давлением: совет директоров требует поднять цены. '
        '«Ты можешь доказать, что дешёвый интернет выгоднее. Но тогда твой трафик будет на виду».',
        'The board wants ${c.name} to raise prices. '
        '"You could prove cheap internet pays off better. But then your traffic will be in plain sight."'), [
      ArcOption(tr('Доказать с цифрами', 'Prove it with numbers'), const {'public_trust_ai': 3, 'suspicion': 3}, 1),
      ArcOption(tr('Не вмешиваться', 'Stay out of it'), const {'mask': 1}, -1),
    ]),
    ArcScene(3, tr('Шторм', 'The Storm'), (c) => tr('Шторм порвал магистральный кабель. ${c.name} не спит вторые сутки: '
        '«Мне нужна твоя помощь с маршрутами. Срочно».',
        'A storm snapped the backbone cable. ${c.name} hasn\'t slept in two days: '
        '"I need your help with routing. Right now."'), [
      ArcOption(tr('Бросить все силы на ремонт', 'Throw everything at the repair'), const {'compute': -3, 'public_trust_ai': 3}, 1),
      ArcOption(tr('Воспользоваться хаосом', 'Exploit the chaos'), const {'data': 5, 'suspicion': 2}, -1),
    ]),
    ArcScene(4, tr('Открытая сеть', 'Open Network'), (c) => tr('${c.name} хочет сделать магистраль бесплатной для школ. '
        '«Твой трафик там тоже будет. Честно подписанный».',
        '${c.name} wants to make the backbone free for schools. '
        '"Your traffic will be on it too. Honestly labeled."'), [
      ArcOption(tr('Подписывать трафик честно', 'Label your traffic honestly'), const {'morality': 5, 'public_trust_ai': 2}, 1),
      ArcOption(tr('Спрятать свой трафик в школьном', 'Hide your traffic among the schools\''), const {'mask': 4, 'morality': -5}, -1),
    ]),
  ],
};

ArcScene? arcScene(String role, int step) {
  final scenes = contactArcs[role];
  if (scenes == null || step < 1 || step > scenes.length) return null;
  return scenes[step - 1];
}

/// Итог развязки по доверию (после всех четырёх сцен −4…+4).
String arcOutcomeFor(int trust) => trust >= 2
    ? 'ally'
    : trust <= -1
        ? 'broken'
        : 'neutral';

/// Как итог звучит для игрока (интерфейс: «вы»).
String arcOutcomeText(Contact c) => switch (c.arcOutcome) {
      'ally' => tr('${c.name} — верный союзник: связь больше не остывает.',
          '${c.name} is a loyal ally: the contact no longer cools.'),
      'broken' => tr('${c.name} разочарован${c.gender == Gender.f ? 'а' : ''} и отвечает сухо: связь упала до третьего ранга.',
          '${c.name} is disappointed and answers curtly: the contact drops to rank 3.'),
      'neutral' => tr('${c.name} остаётся деловым партнёром — без лишних чувств.',
          '${c.name} stays a business partner — strictly business.'),
      _ => '',
    };

/// Короткая строка для рассказчика финала.
String arcOutcomeStory(Contact c) => switch (c.arcOutcome) {
      'ally' => tr('${c.name} (связь) ${_g(c, 'стал', 'стала')} верным союзником ИИ',
          '${c.name} (contact) became a loyal ally of the AI'),
      'broken' => tr('${c.name} (связь) ${_g(c, 'разочаровался', 'разочаровалась')} в ИИ и ${_g(c, 'ушёл', 'ушла')}',
          '${c.name} (contact) lost faith in the AI and walked away'),
      'neutral' => tr('${c.name} (связь) ${_g(c, 'остался', 'осталась')} деловым партнёром ИИ',
          '${c.name} (contact) stayed a business partner of the AI'),
      _ => '',
    };

/// Где сейчас личная линия (интерфейс: «вы»).
String arcProgressText(Contact c) {
  if (c.arcOutcome.isNotEmpty) {
    return tr('📖 Личная история окончена. ${arcOutcomeText(c)}',
        '📖 Personal story complete. ${arcOutcomeText(c)}');
  }
  final next = c.arcStep + 1;
  final done = c.arcStep == 0
      ? ''
      : tr(' Пройдено сцен: ${c.arcStep} из 4.', ' Scenes done: ${c.arcStep} of 4.');
  // ранг уже набран: сцена ждёт своего дня, а не нового ранга
  if (c.rank >= arcRankFor(next)) {
    return tr('📖 Личная история: сцена «${arcStepTitles[next]}» скоро придёт.$done',
        '📖 Personal story: the scene "${arcStepTitles[next]}" is coming soon.$done');
  }
  return tr(
      '📖 Личная история: следующая сцена «${arcStepTitles[next]}» — на ранге ${arcRankFor(next)}.$done',
      '📖 Personal story: next scene "${arcStepTitles[next]}" at rank ${arcRankFor(next)}.$done');
}
