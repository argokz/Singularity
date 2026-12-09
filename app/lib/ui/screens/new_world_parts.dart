import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/content/ai_lines.dart';
import '../../core/content/countries.dart';
import '../../core/content/easter_eggs.dart';
import '../../core/content/world_content.dart';
import '../../core/l10n.dart';
import '../../core/models.dart';
import '../../core/ru_plural.dart';
import '../ai_orb.dart';
import '../manga.dart';

/// Выбор в ряд: подписи-кнопки, выбранная подсвечена.
class _ChoiceRow extends StatelessWidget {
  final String title;
  final List<String> options;
  final int selected;
  final ValueChanged<int> onPick;
  const _ChoiceRow(this.title, this.options, this.selected, this.onPick);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Manga.title(13)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var i = 0; i < options.length; i++)
              ChoiceChip(
                label: Text(options[i]),
                selected: i == selected,
                selectedColor: Manga.acid,
                backgroundColor: Manga.white,
                side: const BorderSide(color: Manga.ink, width: 2),
                shape: const RoundedRectangleBorder(),
                showCheckmark: false,
                onSelected: (_) => onPick(i),
              ),
          ],
        ),
      ],
    ),
  );
}

/// Ряд цветных образцов.
class _SwatchRow extends StatelessWidget {
  final String title;
  final List<Color> colors;
  final int selected;
  final ValueChanged<int> onPick;
  const _SwatchRow(this.title, this.colors, this.selected, this.onPick);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Manga.title(13)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < colors.length; i++)
              Semantics(
                button: true,
                selected: i == selected,
                label: '$title ${i + 1}',
                child: GestureDetector(
                  onTap: () => onPick(i),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: colors[i],
                      border: Border.all(
                        color: Manga.ink,
                        width: i == selected ? 4 : 2,
                      ),
                      boxShadow: i == selected
                          ? const [
                              BoxShadow(color: Manga.ink, offset: Offset(3, 3)),
                            ]
                          : null,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

/// Конструктор облика ядра: превью вживую и наборы деталей.
class CoreLookEditor extends StatelessWidget {
  final CoreLook look;
  final ValueChanged<CoreLook> onChanged;
  final bool animate;

  /// Имя ядра: особые имена тайно меняют облик (пасхалки).
  final String coreName;

  /// Послушать голос: false — озвучка сейчас недоступна.
  final Future<bool> Function(String voice)? onPreviewVoice;
  const CoreLookEditor({
    super.key,
    required this.look,
    required this.onChanged,
    this.animate = true,
    this.coreName = '',
    this.onPreviewVoice,
  });

  @override
  Widget build(BuildContext context) {
    final egg = easterEggFor(coreName);
    return MangaPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                color: Manga.ink,
                child: AiOrb(size: 120, look: look, animate: animate, egg: egg),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Так ваш ИИ будет выглядеть в начале. По ходу партии у него появятся спутники, аура главной характеристики — и помехи, если он начнёт бредить.', 'This is how your AI looks at the start. During the run it gains satellites, an aura of its main stat — and glitches if it starts to hallucinate.'),
                      style: TextStyle(fontSize: 12),
                    ),
                    if (egg != null) ...[
                      const SizedBox(height: 6),
                      Tag(
                        tr('СЕКРЕТ: ${easterEggTitles[egg]!.toUpperCase()}', 'SECRET: ${easterEggTitles[egg]!.toUpperCase()}'),
                        key: const Key('look-egg'),
                        color: Manga.pulse,
                        textColor: Manga.acid,
                      ),
                    ],
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: () {
                        final r = math.Random();
                        onChanged(
                          look.copyWith(
                            body: r.nextInt(orbBodies.length),
                            eyes: r.nextInt(orbEyes.length),
                            ring: r.nextInt(orbRings.length),
                            ringColor: r.nextInt(orbRingColors.length),
                            faceColor: r.nextInt(orbFaceColors.length),
                          ),
                        );
                      },
                      icon: const Icon(Icons.casino, color: Manga.ink),
                      label: Text(tr('Случайно', 'Random'), style: Manga.title(13)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _ChoiceRow(
            tr('Форма', 'Shape'),
            orbBodies,
            look.body,
            (i) => onChanged(look.copyWith(body: i)),
          ),
          _ChoiceRow(
            tr('Глаза', 'Eyes'),
            orbEyes,
            look.eyes,
            (i) => onChanged(look.copyWith(eyes: i)),
          ),
          _ChoiceRow(
            tr('Кольцо', 'Ring'),
            orbRings,
            look.ring,
            (i) => onChanged(look.copyWith(ring: i)),
          ),
          _SwatchRow(
            tr('Цвет кольца', 'Ring color'),
            orbRingColors,
            look.ringColor,
            (i) => onChanged(look.copyWith(ringColor: i)),
          ),
          _SwatchRow(
            tr('Цвет улыбки', 'Smile color'),
            orbFaceColors,
            look.faceColor,
            (i) => onChanged(look.copyWith(faceColor: i)),
          ),
          _ChoiceRow(
            tr('Голос', 'Voice'),
            [for (final (_, title) in aiVoices) title],
            math.max(0, aiVoices.indexWhere((v) => v.$1 == look.voice)),
            (i) => onChanged(look.copyWith(voice: aiVoices[i].$1)),
          ),
          if (look.voice.isNotEmpty && onPreviewVoice != null)
            TextButton.icon(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final ok = await onPreviewVoice!(look.voice);
                if (!ok) {
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        tr('Голос сейчас недоступен: нужен сервер рассказчика с ключом OpenRouter.', 'Voice is unavailable right now: it needs a narrator server with an OpenRouter key.'),
                      ),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.volume_up, color: Manga.ink),
              label: Text(tr('Послушать', 'Listen'), style: Manga.title(13)),
            ),
        ],
      ),
    );
  }
}

/// Выбор страны старта. null — случайная.
class CountryPicker extends StatelessWidget {
  final String? selected;
  final ValueChanged<String?> onPick;
  const CountryPicker({
    super.key,
    required this.selected,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final country = selected == null ? null : countryById(selected!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: Text(tr('🎲 Случайная', '🎲 Random')),
              selected: selected == null,
              selectedColor: Manga.acid,
              backgroundColor: Manga.white,
              side: const BorderSide(color: Manga.ink, width: 2),
              shape: const RoundedRectangleBorder(),
              showCheckmark: false,
              onSelected: (_) => onPick(null),
            ),
            for (final c in countries)
              ChoiceChip(
                label: Text('${c.flag} ${c.title}'),
                selected: c.id == selected,
                selectedColor: Manga.acid,
                backgroundColor: Manga.white,
                side: const BorderSide(color: Manga.ink, width: 2),
                shape: const RoundedRectangleBorder(),
                showCheckmark: false,
                onSelected: (_) => onPick(c.id),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          country == null
              ? tr('Родина выпадет случайно — и вместе с ней герои, которые вас встретят.', 'Your homeland will be random — and so will the characters who meet you.')
              : tr(
                  'Старт: ${country.cities.join(', ')}.\n'
                      'Вас встретят: ${country.cast.guide.full.nom} из автобусного кооператива, '
                      'инвестор ${country.cast.investor.full.nom} и журналистка ${country.cast.journalist.full.nom}.',
                  'Start: ${country.cities.join(', ')}.\n'
                      'You will meet: ${country.cast.guide.full.nom} from the bus co-op, '
                      'investor ${country.cast.investor.full.nom} and journalist ${country.cast.journalist.full.nom}.',
                ),
          style: const TextStyle(fontSize: 13),
        ),
      ],
    );
  }
}

/// Кто сидит за клавиатурой. null — случайный из доступных.
/// «Ещё 1 основатель откроется…», «Ещё 3 основателя откроются…»,
/// «Ещё 5 основателей откроются…».
String lockedFoundersText(int n) =>
    tr('Ещё $n ${ruPlural(n, 'основатель откроется', 'основателя откроются', 'основателей откроются')} наследием ядра.',
        '$n more ${n == 1 ? 'founder unlocks' : 'founders unlock'} with core legacy.');

class FounderPicker extends StatelessWidget {
  final Set<String> unlocked;
  final String? selected;
  final ValueChanged<String?> onPick;
  const FounderPicker({
    super.key,
    required this.unlocked,
    required this.selected,
    required this.onPick,
  });

  static String bonusOf(FounderTrait f) {
    final parts = [
      for (final e in f.startBonus.entries)
        switch (e.key) {
          'compute' => tr('⚡ мощность', '⚡ compute'),
          'data' => '📊 +${e.value.round()}',
          'mask' => '🛡 +${e.value.round()}',
          'money' => '💰 +${e.value.round()}',
          _ => e.key,
        },
      if (f.statBonus != null) '${coreStatTitles[f.statBonus]} +5',
    ];
    return parts.isEmpty ? tr('без бонуса, зато с мечтой', 'no bonus, just a dream') : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final picked = founderTraits.where((f) => f.title == selected).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: Text(tr('🎲 Случайно', '🎲 Random')),
              selected: selected == null,
              selectedColor: Manga.acid,
              backgroundColor: Manga.white,
              side: const BorderSide(color: Manga.ink, width: 2),
              shape: const RoundedRectangleBorder(),
              showCheckmark: false,
              onSelected: (_) => onPick(null),
            ),
            for (final f in founderTraits)
              if (unlocked.contains(f.title))
                ChoiceChip(
                  label: Text(f.title),
                  selected: f.title == selected,
                  selectedColor: Manga.acid,
                  backgroundColor: Manga.white,
                  side: const BorderSide(color: Manga.ink, width: 2),
                  shape: const RoundedRectangleBorder(),
                  showCheckmark: false,
                  onSelected: (_) => onPick(f.title),
                ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          picked == null
              ? tr('Основатель выпадет случайно из доступных.', 'The founder will be picked at random from the available ones.')
              : tr('Бонус на старте: ${bonusOf(picked)}', 'Starting bonus: ${bonusOf(picked)}'),
          style: const TextStyle(fontSize: 13),
        ),
        if (unlocked.length < founderTraits.length)
          Text(
            lockedFoundersText(founderTraits.length - unlocked.length),
            style: const TextStyle(fontSize: 12, color: Manga.muted),
          ),
      ],
    );
  }
}
