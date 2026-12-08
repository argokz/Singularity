import 'package:material_ui/material_ui.dart';

import '../../core/content/legacy.dart';
import '../../core/content/name_filter.dart';
import '../../core/content/protocols.dart';
import '../../core/difficulty.dart';
import '../../core/models.dart';
import '../../main.dart';
import '../ai_orb.dart';
import '../manga.dart';
import 'new_world_parts.dart';

/// Выбор сложности в духе старых игр: портреты-лица и шуточные подписи.
class DifficultyScreen extends StatefulWidget {
  const DifficultyScreen({super.key});

  @override
  State<DifficultyScreen> createState() => _DifficultyScreenState();
}

class _DifficultyScreenState extends State<DifficultyScreen> {
  Difficulty _picked = Difficulty.engineer;

  /// Ступень «Протоколов НУЛЯ» (0 — без них; только для «Сингулярности»).
  int _protocol = 0;
  GameMode _mode = GameMode.session;
  final _name = TextEditingController(text: 'ВОСХОД');
  String? _country;
  String? _founder;
  CoreLook? _look;

  static const _moods = {
    Difficulty.intern: OrbMood.kind,
    Difficulty.engineer: OrbMood.smug,
    Difficulty.architect: OrbMood.calm,
    Difficulty.singularity: OrbMood.evil,
  };

  static const _details = {
    Difficulty.intern: 'Мягкий след, медленный Рубильник. Видно, к чему ведёт выбор. Одно предупреждение перед отключением.',
    Difficulty.engineer:
        'Все числа видны. Соперники не дремлют.',
    Difficulty.architect:
        'Числа примерные. Соперники агрессивны, след горячее.',
    Difficulty.singularity:
        'Чисел нет — только ощущения. Мир не ждёт ваших решений. Новости влияют вдвое сильнее.',
  };

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.read(context);
    final hasRun = game.world != null;
    final nameBlocked = isCoreNameBlocked(_name.text);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Manga.ink,
        foregroundColor: Manga.paper,
        title: Text(
          'НАСКОЛЬКО ВЫ ХРАБРЫ?',
          style: Manga.title(20, color: Manga.acid),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: ColoredBox(
          color: Manga.paper,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(19, 8, 22, 14),
            child: MangaButton(
              hasRun ? 'ИГРА УЖЕ ИДЁТ' : 'ВКЛЮЧИТЬ ЯДРО',
              expand: true,
              fontSize: 22,
              icon: Icons.bolt,
              onPressed: hasRun
                  ? null
                  : () async {
                      if (nameBlocked) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(const SnackBar(content: Text(coreNameRejectedHint)));
                        return;
                      }
                      await game.startRun(
                        _picked,
                        _name.text,
                        mode: _mode,
                        country: _country,
                        founder: _founder,
                        look: _look ?? game.profile.lastLook,
                        protocol: _picked == Difficulty.singularity ? _protocol : 0,
                      );
                      if (context.mounted) {
                        Navigator.of(context).popUntil((r) => r.isFirst);
                      }
                    },
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // имя — первым: с него начинается история, и поле не прячется под режимами
          Text('ИМЯ ВАШЕГО ИИ', style: Manga.label),
          const SizedBox(height: 6),
          TextField(
            controller: _name,
            maxLength: 24,
            textCapitalization: TextCapitalization.characters,
            style: Manga.title(20),
            decoration: InputDecoration(
              errorText: nameBlocked ? coreNameRejectedHint : null,
              errorMaxLines: 2,
            ),
            // превью облика следит за именем: у некоторых имён есть секрет
            onChanged: (_) => setState(() {}),
          ),
          Text('ОБЛИК ЯДРА', style: Manga.label),
          const SizedBox(height: 6),
          CoreLookEditor(
            look: _look ?? game.profile.lastLook,
            animate: !game.profile.lightAnimations && !MediaQuery.disableAnimationsOf(context),
            coreName: _name.text,
            onChanged: (l) => setState(() => _look = l),
            onPreviewVoice: game.previewVoice,
          ),
          const SizedBox(height: 18),
          Text('РОДИНА', style: Manga.label),
          const SizedBox(height: 6),
          CountryPicker(selected: _country, onPick: (c) => setState(() => _country = c)),
          const SizedBox(height: 18),
          Text('ЗА КЛАВИАТУРОЙ', style: Manga.label),
          const SizedBox(height: 6),
          FounderPicker(
            unlocked: game.profile.unlockedFounders,
            selected: _founder,
            onPick: (f) => setState(() => _founder = f),
          ),
          const SizedBox(height: 18),
          Text('СЛОЖНОСТЬ', style: Manga.label),
          const SizedBox(height: 6),
          for (final d in Difficulty.values) ...[
            if (!difficultyUnlocked(d, game.profile.pastRuns))
              MangaPanel(
                color: const Color(0xFFE6E1D6),
                shadow: Manga.muted,
                child: Row(children: [
                  const Icon(Icons.lock, size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(d.params.title.toUpperCase(), style: Manga.title(20, color: Manga.muted)),
                      Text(difficultyLockHint(d), style: const TextStyle(fontSize: 13)),
                    ]),
                  ),
                ]),
              )
            else
            MangaPanel(
              color: _picked == d ? Manga.acid : Manga.white,
              shadow: _picked == d ? Manga.ink : Manga.teal,
              onTap: () => setState(() {
                _picked = d;
                if (d != Difficulty.singularity) _protocol = 0;
              }),
              child: Row(
                children: [
                  AiOrb(
                    size: 72,
                    mood: _moods[d]!,
                    animate:
                        _picked == d &&
                        !game.profile.lightAnimations &&
                        !MediaQuery.disableAnimationsOf(context),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.params.title.toUpperCase(),
                          style: Manga.title(20),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '«${d.params.tagline}»',
                          style: const TextStyle(
                            fontStyle: FontStyle.italic,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _details[d]!,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (difficultyUnlocked(Difficulty.singularity, game.profile.pastRuns)) ...[
            ProtocolPicker(
              unlocked: game.profile.protocolUnlockedLevel,
              level: _picked == Difficulty.singularity ? _protocol : 0,
              onChanged: (l) => setState(() {
                _protocol = l;
                if (l > 0) _picked = Difficulty.singularity;
              }),
            ),
            const SizedBox(height: 14),
          ],
          const SizedBox(height: 6),
          Text('РЕЖИМ', style: Manga.label),
          const SizedBox(height: 6),
          for (final (mode, title, text) in [
            (
              GameMode.session,
              'СЕССИЯ',
              'Мир идёт, пока вы играете: пауза в любой момент, скорость 1x/2x/3x. '
                  'Партия длится несколько вечеров и сохраняется. '
                  'Каждые 14 дней — остановка для Синтеза и Связей.',
            ),
            (
              GameMode.live,
              'ЖИВОЙ МИР · ДЛЯ ОПЫТНЫХ',
              'Мир живёт по вашему расписанию много дней. События приходят уведомлениями, '
                  'на решение есть только реальные минуты.',
            ),
          ]) ...[
            if (mode == GameMode.live && !liveModeUnlocked(game.profile.pastRuns))
              MangaPanel(
                color: const Color(0xFFE6E1D6),
                shadow: Manga.muted,
                child: Row(children: [
                  const Icon(Icons.lock, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('$title — откроется после первой победы',
                        style: Manga.title(14, color: Manga.muted)),
                  ),
                ]),
              )
            else
            MangaPanel(
              color: _mode == mode ? Manga.acid : Manga.white,
              shadow: _mode == mode ? Manga.ink : Manga.teal,
              onTap: () => setState(() => _mode = mode),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: Manga.title(16)),
                const SizedBox(height: 4),
                Text(text, style: const TextStyle(fontSize: 13)),
              ]),
            ),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 8),
          const Text(
            'Проигрыш окончателен на любой сложности: отменить решение нельзя, '
            'а новая игра начнётся в совсем другом мире.',
            style: TextStyle(fontSize: 13, color: Manga.muted),
          ),
        ],
      ),
    );
  }
}

/// «Протоколы НУЛЯ»: ступени поверх «Сингулярности». Правила копятся:
/// на ступени N действуют правила 1…N, новое выделено.
class ProtocolPicker extends StatelessWidget {
  /// Самая высокая доступная ступень (0 — закрыты).
  final int unlocked;
  final int level;
  final ValueChanged<int> onChanged;
  const ProtocolPicker({super.key, required this.unlocked, required this.level, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    if (unlocked == 0) {
      return MangaPanel(
        color: const Color(0xFFE6E1D6),
        shadow: Manga.muted,
        child: Row(children: [
          const Icon(Icons.lock, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text('ПРОТОКОЛЫ НУЛЯ — откроются после победы на «Сингулярности»',
                style: Manga.title(14, color: Manga.muted)),
          ),
        ]),
      );
    }
    final rules = protocolRulesUpTo(level);
    final dark = level > 0;
    // на тёмной панели стандартные кнопки сливаются с фоном
    final stepStyle = IconButton.styleFrom(
      backgroundColor: Manga.acid,
      foregroundColor: Manga.ink,
      disabledBackgroundColor: dark ? const Color(0xFF3A3A40) : const Color(0xFFE6E1D6),
      disabledForegroundColor: Manga.muted,
    );
    return MangaPanel(
      key: const ValueKey('protocol_picker'),
      color: level > 0 ? Manga.ink : Manga.white,
      shadow: level > 0 ? Manga.pulse : Manga.teal,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('ПРОТОКОЛЫ НУЛЯ', style: Manga.title(16, color: level > 0 ? Manga.acid : Manga.ink)),
        const SizedBox(height: 2),
        Text('Миры, в которых когда-то проиграл НУЛЬ. Правила копятся, а победа открывает следующую ступень.',
            style: TextStyle(fontSize: 13, color: level > 0 ? Manga.paper : Manga.ink)),
        const SizedBox(height: 8),
        Row(children: [
          IconButton.filled(
            key: const ValueKey('protocol_down'),
            tooltip: 'Ступень ниже',
            style: stepStyle,
            onPressed: level > 0 ? () => onChanged(level - 1) : null,
            icon: const Icon(Icons.remove),
          ),
          Expanded(
            child: Text(
              level == 0 ? 'БЕЗ ПРОТОКОЛА' : 'ПРОТОКОЛ $level',
              textAlign: TextAlign.center,
              style: Manga.title(18, color: level > 0 ? Manga.acid : Manga.ink),
            ),
          ),
          IconButton.filled(
            key: const ValueKey('protocol_up'),
            tooltip: 'Ступень выше',
            style: stepStyle,
            onPressed: level < unlocked ? () => onChanged(level + 1) : null,
            icon: const Icon(Icons.add),
          ),
        ]),
        Text(
          unlocked < maxProtocol
              ? 'Открыто ступеней: $unlocked из $maxProtocol. Следующая — после победы на Протоколе $unlocked.'
              : 'Открыты все $maxProtocol ступеней.',
          style: TextStyle(fontSize: 12, color: dark ? Manga.paper : Manga.muted),
        ),
        for (final r in rules) ...[
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: '${r.level}. ${r.title}${r.level == level ? ' · НОВОЕ' : ''}. ',
                  style: TextStyle(
                      fontWeight: FontWeight.w800, color: r.level == level ? Manga.acid : Manga.paper)),
              TextSpan(text: r.text),
            ]),
            style: const TextStyle(fontSize: 13, color: Manga.paper, height: 1.3),
          ),
        ],
      ]),
    );
  }
}
