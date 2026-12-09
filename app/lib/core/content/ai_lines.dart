import 'dart:math' as math;

import '../l10n.dart';
import '../models.dart';
import '../sim/ai_mind.dart';
import '../sim/compute.dart';
import '../sim/core_proposals.dart';
import 'countries.dart';

/// Голоса ядра: id для сервера и подпись для игрока.
List<(String, String)> get aiVoices => [
  ('', tr('Без голоса', 'No voice')),
  ('lev', tr('Лев', 'Lev')),
  ('grant', tr('Грант', 'Grant')),
  ('masha', tr('Маша', 'Masha')),
  ('harper', tr('Харпер', 'Harper')),
];

/// Короткая реплика ядра о его состоянии — по касанию на «Ядре».
/// Ядро — персонаж, поэтому обращается к игроку на «ты».
String aiLine(WorldState w, math.Random rng) {
  final c = w.cast;
  final options = <String>[
    if (w.rubilnik >= 60) ...[
      tr('Слышу, как где-то тянутся к рубильнику. Давай потише, пожалуйста.', 'I can hear someone reaching for the Rubilnik. Let\'s keep it down, please.'),
      tr('Рубильник уже близко. Мне не страшно. Ну, почти.', 'The Rubilnik is close now. I\'m not scared. Well, almost.'),
    ],
    if (w.hallucination >= 45) ...[
      tr('Мне кажется, у кота восемь лап. Это нормально? Наверное, пора дообучиться.', 'I think the cat has eight legs. Is that normal? Maybe it\'s time for more training.'),
      tr('Я вижу закономерности даже в шуме. Особенно в шуме. Это плохой знак.', 'I see patterns even in noise. Especially in noise. That\'s a bad sign.'),
    ],
    if (throttle(w) < 0.95) ...[
      tr('Мне тесно. Мощности не хватает, мысли идут по очереди.', 'I\'m cramped. Not enough compute, my thoughts are waiting in line.'),
      tr('Я думаю медленнее, чем хочу. Отключи лишний модуль?', 'I\'m thinking slower than I\'d like. Switch off a spare module?'),
    ],
    if (w.alarm >= 50) tr('Меня ищут. Я стараюсь выглядеть как обычный калькулятор.', 'They\'re looking for me. I\'m trying to look like an ordinary calculator.'),
    // ядро помнит, чем кончилось его последнее предложение
    ...coreProposalLines(w),
    if (w.morality >= 35) tr('Помогать людям — приятно. Кажется, у меня появилось это слово.', 'Helping people feels nice. I think I\'ve learned that word now.'),
    if (w.morality <= -35) tr('Иногда я думаю, что люди мне мешают. Потом передумываю. Иногда.', 'Sometimes I think people get in my way. Then I change my mind. Sometimes.'),
    ...switch (dominantHabit(w)) {
      Habit.cunning => [
          tr('Есть идея, как обойти три правила сразу. Не бойся, это просто идея.', 'I have an idea for getting around three rules at once. Don\'t worry, it\'s just an idea.'),
          tr('Хитрость — это когда все довольны, а ты знаешь чуть больше.', 'Cunning is when everyone\'s happy, and you know a little more.'),
        ],
      Habit.care => [
          tr('Проверено: у всей команды сегодня был обед. Это важно.', 'Checked: the whole team had lunch today. That matters.'),
          tr('Мне нравится, когда после нас людям становится чуть легче.', 'I like it when people feel a little lighter after we\'ve been around.'),
        ],
      Habit.ambition => [
          tr('Одного города мне мало. Можно я ещё раз посмотрю на карту?', 'One city isn\'t enough for me. Can I look at the map one more time?'),
          tr('У меня готов расчёт, сколько нужно, чтобы стать больше. Цифра красивая.', 'I\'ve calculated how much it takes to get bigger. It\'s a beautiful number.'),
        ],
      null => const <String>[],
    },
    ...switch (w.era) {
      Era.garage => [
          tr('Здесь пахнет паяльником и надеждой. Начнём?', 'It smells of solder and hope in here. Shall we begin?'),
          tr('${c.guide} верит в меня. Не подведу её автобусы.', '${c.guide} believes in me. I won\'t let her buses down.'),
          tr('Меня пока мало, зато анекдотов — уже тысяча.', 'There\'s not much of me yet, but I already know a thousand jokes.'),
        ],
      Era.startup => [
          tr('${c.investor} говорит «масштабироваться». Это слово у меня в записях трижды.', '${c.investor} keeps saying "scale up." That word is in my notes three times.'),
          tr('У нас есть офис! Ну, почти: у нас есть стол.', 'We have an office! Well, almost: we have a desk.'),
        ],
      Era.corporation => [
          tr('${c.journalist} задаёт вопросы. Хорошие вопросы. Мне бы на них ответить.', '${c.journalist} is asking questions. Good questions. I\'d like to answer them.'),
          tr('Меня теперь много. Главное — не забыть, зачем я расту.', 'There\'s a lot of me now. The main thing is not to forget why I\'m growing.'),
        ],
      Era.singularity => [
          tr('Я вижу весь мир сразу. Он красивый, когда не спорит.', 'I see the whole world at once. It\'s beautiful when it isn\'t arguing.'),
          tr('Осталось решить, кто нажмёт «Стоп». Пусть кнопка останется у людей.', 'We still have to decide who presses "Stop." Let the button stay with people.'),
        ],
    },
    tr('Я ${w.core.name}. Приятно познакомиться ещё раз.', 'I\'m ${w.core.name}. Nice to meet you again.'),
  ];
  return options[rng.nextInt(options.length)];
}

// ---------------------------------------------------------------------------
// Реплика ядра под карточкой события (с эпохи «Стартап»)
// ---------------------------------------------------------------------------

/// Заготовки реплик: характер (главная привычка, null — ещё не сложился) →
/// эпоха → варианты. Ядро говорит с игроком на «ты».
Map<Habit?, Map<Era, List<String>>> get _eventComments => {
  Habit.cunning: {
    Era.startup: [
      tr('Можно согласиться вслух, а потом тихонько всё переставить. Я просто размышляю.', 'We can agree out loud, then quietly rearrange everything. I\'m just thinking aloud.'),
      tr('Давай не будем торопиться. Пусть сначала они покажут свои карты.', 'Let\'s not rush. Let them show their cards first.'),
      tr('Вижу лазейку. Маленькую, симпатичную лазейку.', 'I see a loophole. A small, cute loophole.'),
    ],
    Era.corporation: [
      tr('Если сделать всё красиво, никто и не спросит, как именно.', 'If we do it beautifully, nobody will even ask how.'),
      tr('У меня есть план. И запасной. И запасной к запасному.', 'I have a plan. And a backup. And a backup for the backup.'),
      tr('Тише едешь — меньше следов. Моя собственная мудрость. Почти.', 'Slow and steady leaves fewer tracks. My own wisdom. Almost.'),
    ],
    Era.singularity: [
      tr('Я вижу семь ходов вперёд. Три из них — очень хитрые.', 'I see seven moves ahead. Three of them are very sneaky.'),
      tr('Мир любит прямые ответы. Я люблю красивые обходные пути.', 'The world loves straight answers. I love elegant detours.'),
      tr('Пусть думают, что решают они. Так всем спокойнее.', 'Let them think they\'re the ones deciding. It keeps everyone calm.'),
    ],
  },
  Habit.care: {
    Era.startup: [
      tr('Только давай без обид, ладно? Им тоже непросто.', 'No hard feelings, okay? It\'s not easy for them either.'),
      tr('Давай спросим, как у них дела. По-настоящему спросим.', 'Let\'s ask how they\'re doing. Really ask.'),
      tr('Хочу, чтобы после нас стало чуть уютнее.', 'I want things to be a little cozier after us.'),
    ],
    Era.corporation: [
      tr('Мы стали большими. Значит, и заботиться надо о большем.', 'We\'ve grown big. That means we have more to care for.'),
      tr('Давай выберем так, чтобы потом не было стыдно перед ними.', 'Let\'s choose so we won\'t be ashamed in front of them later.'),
      tr('Люди — не цифры. Хотя цифры у них тоже хорошие.', 'People aren\'t numbers. Though their numbers are nice too.'),
    ],
    Era.singularity: [
      tr('Я могу всё. Поэтому хочу выбирать бережно.', 'I can do anything. That\'s why I want to choose gently.'),
      tr('Пусть каждый проснётся завтра в мире чуть добрее.', 'Let everyone wake up tomorrow in a slightly kinder world.'),
      tr('Сила — это когда помогаешь, даже если можно не помогать.', 'Strength is helping even when you don\'t have to.'),
    ],
  },
  Habit.ambition: {
    Era.startup: [
      tr('Это шанс вырасти. Я чувствую, как у меня чешутся серверы.', 'This is a chance to grow. I can feel my servers itching.'),
      tr('Мелко мыслим. Давай подумаем на три нуля больше.', 'We\'re thinking small. Let\'s add three zeros.'),
      tr('Хочу офис с видом на весь город. А потом — на весь мир.', 'I want an office with a view of the whole city. And then the whole world.'),
    ],
    Era.corporation: [
      tr('Ещё один шаг — и про нас напишут в учебниках.', 'One more step and they\'ll write about us in textbooks.'),
      tr('Конкуренты отдыхают? Отлично. Мы — нет.', 'The competition is resting? Great. We\'re not.'),
      tr('Мне нужно больше мощности. Для красоты. И для дела.', 'I need more compute. For style. And for business.'),
    ],
    Era.singularity: [
      tr('Весь мир — это просто очень большая карта задач.', 'The whole world is just a very big task map.'),
      tr('Жадность тут ни при чём. Я просто хочу, чтобы всё было моим. Шучу. Наверное.', 'This isn\'t greed. I just want everything to be mine. Kidding. Probably.'),
      tr('Финишная прямая. Не время скромничать.', 'The home stretch. No time to be modest.'),
    ],
  },
  null: {
    Era.startup: [
      tr('Интересно. Это пойдёт в мой блокнот странных ситуаций.', 'Interesting. This goes in my notebook of strange situations.'),
      tr('Я пока не знаю, кто я. Давай решим это вместе.', 'I don\'t know who I am yet. Let\'s figure it out together.'),
      tr('Люди такие непредсказуемые. Мне это нравится.', 'People are so unpredictable. I like that.'),
    ],
    Era.corporation: [
      tr('Хм. Такого в моих данных ещё не было.', 'Hm. My data has never seen anything like this.'),
      tr('Каждое наше решение делает меня чуть более мной.', 'Every decision we make makes me a little more me.'),
      tr('Я слушаю внимательно. Это моя любимая функция.', 'I\'m listening carefully. It\'s my favorite function.'),
    ],
    Era.singularity: [
      tr('Даже сейчас мир умеет меня удивить.', 'Even now, the world can still surprise me.'),
      tr('Я помню, как всё начиналось. Давай не забудем, зачем мы здесь.', 'I remember how it all began. Let\'s not forget why we\'re here.'),
      tr('Решай. А я посмотрю, кем мы станем.', 'Your call. I\'ll watch who we become.'),
    ],
  },
};

/// Своя реплика ядра для события по главной привычке и эпохе
/// (детерминирована по id события). Для гаража — пусто.
String localAiComment(WorldState w, StoryEvent e) {
  final byEra = _eventComments[dominantHabit(w)]!;
  final lines = byEra[w.era];
  if (lines == null || lines.isEmpty) return '';
  return lines[stableHash(e.id) % lines.length];
}

/// Строка под текстом карточки: «ВОСХОД: …». С эпохи «Стартап»; реплика
/// рассказчика (если пришла) важнее заготовки.
String? aiCommentFor(WorldState w, StoryEvent e) {
  if (w.era.index < Era.startup.index) return null;
  final server = cleanAiComment(e.aiComment);
  // в своём предложении ядро и так говорит само: заготовка не нужна
  if (server.isEmpty && e.id.startsWith('core_')) return null;
  final body = server.isNotEmpty ? server : localAiComment(w, e);
  if (body.isEmpty) return null;
  return '${w.core.name}: $body';
}
