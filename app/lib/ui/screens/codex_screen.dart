import 'package:material_ui/material_ui.dart';

import '../../core/content/codex.dart';
import '../../core/models.dart';
import '../../main.dart';
import '../manga.dart';

/// Выбор директивы «Кодекса ИИ» в начале эпохи. Закрыть экран, не выбрав,
/// нельзя: время сессии стоит, пока директива не принята.
class CodexScreen extends StatefulWidget {
  const CodexScreen({super.key});

  @override
  State<CodexScreen> createState() => _CodexScreenState();
}

class _CodexScreenState extends State<CodexScreen> {
  String? _picked;
  bool _busy = false;
  bool _leaving = false;

  void _leave() {
    if (_leaving) return;
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _confirm() async {
    final id = _picked;
    if (id == null || _busy) return;
    setState(() => _busy = true);
    final game = GameScope.read(context);
    final r = await game.adoptCodexDirective(id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (r.ok) {
      _leave();
    } else if (r.message.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world;
    if (w == null || !codexDue(w)) {
      if (!_busy) _leave();
      return const Scaffold(backgroundColor: Manga.ink);
    }
    final offers = codexOffers(w);
    final slot = codexEras.indexOf(w.era) + 1;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: Manga.ink,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // вступление прокручивается вместе с карточками: при крупном
              // системном шрифте кнопка «Принять» остаётся на экране
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Tag('ЭПОХА «${eraTitles[w.era]!.toUpperCase()}» · СЛОТ $slot/$codexSlots',
                          color: Manga.pulse, textColor: Manga.white),
                    ),
                    const SizedBox(height: 12),
                    Text('КОДЕКС ИИ', style: Manga.title(30, color: Manga.acid)),
                    const SizedBox(height: 6),
                    Text(
                      'Ядро «${w.core.name}» переписывает свои правила. Выберите одну директиву — '
                      'она останется с вами до конца забега, отменить её нельзя.',
                      style: const TextStyle(color: Manga.paper, fontSize: 14),
                    ),
                    const SizedBox(height: 16),
                    for (final d in offers)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: _DirectiveCard(
                          directive: d,
                          selected: _picked == d.id,
                          onTap: _busy ? null : () => setState(() => _picked = d.id),
                        ),
                      ),
                    if (w.codex.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text('УЖЕ В КОДЕКСЕ', style: Manga.label.copyWith(color: Manga.paper)),
                      const SizedBox(height: 6),
                      for (final d in codexOf(w))
                        Text('${d.emoji} ${d.title}',
                            style: Manga.title(14, color: Manga.teal)),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                child: MangaButton(
                  _picked == null
                      ? 'ВЫБЕРИТЕ ДИРЕКТИВУ'
                      : 'ПРИНЯТЬ «${directiveById(_picked!)!.title.toUpperCase()}»',
                  expand: true,
                  icon: Icons.gavel,
                  onPressed: _picked == null || _busy ? null : _confirm,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DirectiveCard extends StatelessWidget {
  final Directive directive;
  final bool selected;
  final VoidCallback? onTap;
  const _DirectiveCard({required this.directive, required this.selected, this.onTap});

  @override
  Widget build(BuildContext context) {
    final d = directive;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Директива ${d.title}',
      child: MangaPanel(
        color: selected ? Manga.acid : Manga.paper,
        shadow: selected ? Manga.pulse : Manga.teal,
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(d.emoji, style: const TextStyle(fontSize: 30)),
            const SizedBox(width: 10),
            Expanded(child: Text(d.title.toUpperCase(), style: Manga.title(20))),
            if (selected) const Icon(Icons.check_circle, color: Manga.ink),
          ]),
          const SizedBox(height: 8),
          Text('＋ ${d.boon}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('− ${d.price}',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: selected ? Manga.pulse : Manga.danger)),
          if (d.forbids.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text('⛔ Закрывает: ${d.forbidsText}',
                style: const TextStyle(fontSize: 12, color: Manga.ink)),
          ],
        ]),
      ),
    );
  }
}

/// Компактная панель Кодекса: три слота директив (вкладка «Ядро», итоги цикла).
class CodexPanel extends StatelessWidget {
  final WorldState w;

  /// Компактно: только названия директив (подробности — по касанию).
  final bool compact;
  const CodexPanel({super.key, required this.w, this.compact = false});

  @override
  Widget build(BuildContext context) {
    if (compact && w.codex.isEmpty && !codexDue(w)) {
      return MangaPanel(
        shadow: Manga.pulse,
        child: Text(
          'КОДЕКС ИИ · первая директива — в начале эпохи «${eraTitles[codexEras.first]}».',
          style: Manga.label,
        ),
      );
    }
    return MangaPanel(
      shadow: Manga.pulse,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('КОДЕКС ИИ', style: Manga.label)),
          Text('${w.codex.length}/$codexSlots', style: Manga.title(13, color: Manga.muted)),
        ]),
        const SizedBox(height: 8),
        for (final era in codexEras)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _Slot(era: era, directive: codexFor(w, era), w: w, compact: compact),
          ),
      ]),
    );
  }
}

/// Состояние нарушенной директивы словами (null — Кодекс не нарушался).
String? codexBreakStatus(WorldState w, Directive d) {
  if (codexBrokenForever(w, d.id)) {
    return 'Нарушена навсегда: сильной стороны нет, цена осталась.';
  }
  final left = codexBoonPauseLeft(w, d.id);
  if (left > 0) return 'Нарушена: сильная сторона вернётся через $left дн.';
  if (codexBreakCount(w, d.id) > 0) return 'Была нарушена. Ещё одно нарушение — навсегда.';
  return null;
}

class _Slot extends StatelessWidget {
  final Era era;
  final Directive? directive;
  final WorldState w;
  final bool compact;
  const _Slot({required this.era, required this.directive, required this.w, this.compact = false});

  Era get now => w.era;

  @override
  Widget build(BuildContext context) {
    final d = directive;
    if (d == null) {
      final text = era.index > now.index
          ? 'Слот откроется в эпоху «${eraTitles[era]}»'
          : era == now
              ? 'Ждёт выбора директивы'
              : 'Пусто';
      return Text('▢ $text', style: const TextStyle(fontSize: 12, color: Manga.muted));
    }
    final forever = codexBrokenForever(w, d.id);
    final boonOff = codexBoonOff(w, d.id);
    final status = codexBreakStatus(w, d);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Manga.paper,
          shape: const RoundedRectangleBorder(side: BorderSide(color: Manga.ink, width: 3)),
          title: Text('${d.emoji} ${d.title}', style: Manga.title(20)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('＋ ${d.boon}',
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    decoration: boonOff ? TextDecoration.lineThrough : null)),
            const SizedBox(height: 6),
            Text('− ${d.price}', style: const TextStyle(fontWeight: FontWeight.w700, color: Manga.pulse)),
            if (d.forbids.isNotEmpty && !forever) ...[
              const SizedBox(height: 6),
              Text('⛔ Закрывает в карточках: ${d.forbidsText}. ${d.rule}', style: const TextStyle(fontSize: 13)),
            ],
            if (status != null) ...[
              const SizedBox(height: 6),
              Text(status, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Manga.danger)),
            ],
            const SizedBox(height: 8),
            Text('Принята в эпоху «${eraTitles[era]}». Отменить нельзя.',
                style: const TextStyle(fontSize: 12, color: Manga.muted)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Понятно')),
          ],
        ),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(d.emoji, style: const TextStyle(fontSize: 18)),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.title,
                style: Manga.title(15, color: forever ? Manga.muted : Manga.ink).copyWith(
                    decoration: forever ? TextDecoration.lineThrough : null,
                    decorationColor: Manga.pulse,
                    decorationThickness: 2)),
            if (status != null)
              Text(status,
                  key: Key('codex-status-${d.id}'),
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Manga.danger)),
            if (!compact) ...[
              Text('＋ ${d.boon}',
                  style: TextStyle(fontSize: 12, decoration: boonOff ? TextDecoration.lineThrough : null)),
              Text('− ${d.price}', style: const TextStyle(fontSize: 12, color: Manga.pulse)),
              if (d.forbids.isNotEmpty && !forever)
                Text('⛔ ${d.forbidsText}', style: const TextStyle(fontSize: 12, color: Manga.muted)),
            ],
          ]),
        ),
        if (compact) const Icon(Icons.info_outline, size: 18, color: Manga.muted),
      ]),
    );
  }
}
