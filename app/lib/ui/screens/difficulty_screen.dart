import 'package:material_ui/material_ui.dart';

import '../../core/difficulty.dart';
import '../../main.dart';
import '../ai_orb.dart';
import '../manga.dart';

/// Выбор сложности в духе старых игр: портреты-лица и шуточные подписи.
class DifficultyScreen extends StatefulWidget {
  const DifficultyScreen({super.key});

  @override
  State<DifficultyScreen> createState() => _DifficultyScreenState();
}

class _DifficultyScreenState extends State<DifficultyScreen> {
  Difficulty _picked = Difficulty.engineer;
  final _name = TextEditingController(text: 'ВОСХОД');

  static const _moods = {
    Difficulty.intern: OrbMood.kind,
    Difficulty.engineer: OrbMood.smug,
    Difficulty.architect: OrbMood.calm,
    Difficulty.singularity: OrbMood.evil,
  };

  static const _details = {
    Difficulty.intern: 'Решения ждут час. Видно, к чему ведёт выбор. Одно предупреждение перед отключением.',
    Difficulty.engineer:
        'Полчаса на решение. Все числа видны. Соперники не дремлют.',
    Difficulty.architect:
        '15 минут на решение. Числа примерные. Соперники агрессивны.',
    Difficulty.singularity:
        '5 минут на решение. Чисел нет — только ощущения. Новости бьют вдвое.',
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
              hasRun ? 'ЗАБЕГ УЖЕ ИДЁТ' : 'ВКЛЮЧИТЬ ЯДРО',
              expand: true,
              fontSize: 22,
              icon: Icons.bolt,
              onPressed: hasRun
                  ? null
                  : () async {
                      await game.startRun(_picked, _name.text);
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
          for (final d in Difficulty.values) ...[
            MangaPanel(
              color: _picked == d ? Manga.acid : Manga.white,
              shadow: _picked == d ? Manga.ink : Manga.teal,
              onTap: () => setState(() => _picked = d),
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
          const SizedBox(height: 6),
          Text('ИМЯ ВАШЕГО ИИ', style: Manga.label),
          const SizedBox(height: 6),
          TextField(
            controller: _name,
            maxLength: 24,
            textCapitalization: TextCapitalization.characters,
            style: Manga.title(20),
          ),
          const SizedBox(height: 8),
          const Text(
            'Смерть навсегда на любой сложности. Отменить решение нельзя: '
            'проиграли — начнёте в совсем другом мире.',
            style: TextStyle(fontSize: 13, color: Manga.muted),
          ),
        ],
      ),
    );
  }
}
