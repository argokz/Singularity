import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/difficulty.dart';
import '../core/l10n.dart';
import '../core/models.dart';
import '../core/sim/balance.dart';
import '../core/sim/compute.dart';

// ---------------------------------------------------------------------------
// Палитра и типографика
// ---------------------------------------------------------------------------

abstract final class Manga {
  static const ink = Color(0xFF0B0B10);
  static const paper = Color(0xFFF6F1E7);
  static const white = Color(0xFFFFFFFF);
  static const acid = Color(0xFFE8FF1A);
  static const teal = Color(0xFF00E0D0);
  static const danger = Color(0xFFFF7A1A);
  static const pulse = Color(0xFFB91849);
  static const graphite = Color(0xFF211D2C);
  static const muted = Color(0xFF6B6B72);

  static const border = 3.0;

  /// Верх у всех экранов тёмный (полоса ресурсов, шапки, карточки), поэтому
  /// значки строки состояния светлые. Цвет навигационной панели не трогаем.
  static const statusBar = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light, // Android
    statusBarBrightness: Brightness.dark, // iOS: «тёмный фон» = светлый текст
  );

  static ThemeData theme() => ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: paper,
        colorScheme: const ColorScheme.light(
          primary: ink,
          onPrimary: acid,
          secondary: teal,
          surface: white,
          onSurface: ink,
          error: danger,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: ink,
          foregroundColor: paper,
          surfaceTintColor: Colors.transparent,
          systemOverlayStyle: statusBar,
        ),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(color: ink, fontSize: 15, height: 1.3),
          bodySmall: TextStyle(color: muted, fontSize: 13),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: white,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.zero, borderSide: BorderSide(color: ink, width: 3)),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.zero, borderSide: BorderSide(color: ink, width: 3)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.zero, borderSide: BorderSide(color: teal, width: 3)),
        ),
      );

  /// Заголовок: жирный курсив, как надпись в манге.
  static TextStyle title(double size, {Color color = ink}) => TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w900,
        fontStyle: FontStyle.italic,
        letterSpacing: 0.5,
        height: 1.05,
        color: color,
      );

  static const label = TextStyle(
      fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: ink);
}

/// Экран правил на всю высоту: [Spacer] разносят заголовок и кнопку, а при
/// крупном системном шрифте колонка прокручивается, а не вылезает за край.
class FillScroll extends StatelessWidget {
  final List<Widget> children;
  const FillScroll({super.key, required this.children});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight),
        child: IntrinsicHeight(child: Column(children: children)),
      ),
    ),
  );
}

/// Плотные элементы постоянной высоты (шапка забега, нижняя панель, кнопки,
/// ярлыки): крупный системный шрифт растёт в них не выше [maxScale], чтобы
/// раскладка не ломалась и не прыгала. Основной текст масштабируется как
/// обычно — это доступность.
class DenseText extends StatelessWidget {
  static const maxScale = 1.3;
  final Widget child;
  const DenseText({super.key, required this.child});

  @override
  Widget build(BuildContext context) =>
      MediaQuery.withClampedTextScaling(maxScaleFactor: maxScale, child: child);
}

// ---------------------------------------------------------------------------
// Панель с жёсткой тенью
// ---------------------------------------------------------------------------

class MangaPanel extends StatelessWidget {
  final Widget child;
  final Color color;
  final Color shadow;
  final EdgeInsets padding;
  final double shadowOffset;
  final VoidCallback? onTap;

  const MangaPanel({
    super.key,
    required this.child,
    this.color = Manga.white,
    this.shadow = Manga.teal,
    this.padding = const EdgeInsets.all(14),
    this.shadowOffset = 5,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final panel = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        border: Border.all(color: Manga.ink, width: Manga.border),
        boxShadow: [BoxShadow(color: shadow, offset: Offset(shadowOffset, shadowOffset))],
      ),
      // прозрачный Material: у ListTile и чернильных всплесков внутри
      // панели своя «бумага» поверх цветного фона (иначе FlutterError).
      // Стиль текста — унаследованный, как было без него.
      child: Material(
        type: MaterialType.transparency,
        textStyle: DefaultTextStyle.of(context).style,
        child: child,
      ),
    );
    if (onTap == null) return panel;
    return GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: panel);
  }
}

// ---------------------------------------------------------------------------
// Наклонная кнопка
// ---------------------------------------------------------------------------

class MangaButton extends StatefulWidget {
  final String label;
  final VoidCallback? onPressed;
  final Color color;
  final Color textColor;
  final IconData? icon;
  final bool expand;
  final double fontSize;

  /// Надпись всегда в одну строку: если не влезает, она уменьшается, а не
  /// рвётся посреди слова (две кнопки рядом на узком телефоне).
  final bool oneLine;

  /// Заливка неактивной кнопки вместо приглушённого [color] — например,
  /// выбранный ответ, который уже нельзя нажать, но надо выделить.
  final Color? disabledColor;

  const MangaButton(
    this.label, {
    super.key,
    this.onPressed,
    this.color = Manga.acid,
    this.textColor = Manga.ink,
    this.icon,
    this.expand = false,
    this.fontSize = 17,
    this.oneLine = false,
    this.disabledColor,
  });

  /// Серые, к которым тянется заливка неактивной кнопки: светлый для
  /// обычных кнопок, тёмный — для тёмных (иначе выйдет средне-серый, на
  /// котором не читается ни чёрный, ни светлый текст).
  static const disabledGrey = Color(0xFF9A9AA2);
  static const disabledGreyDark = Color(0xFF55555C);

  /// Заливка неактивной кнопки: цвет приглушён к серому, но оттенок узнаётся.
  static Color mutedFill(Color color) =>
      Color.lerp(color, color.computeLuminance() < 0.05 ? disabledGreyDark : disabledGrey, 0.75)!;

  /// Цвет надписи, читаемый на [fill] (контраст ≥ 4.5:1): [preferred], если
  /// он справляется, иначе чернила или бумага — что контрастнее.
  static Color readableOn(Color fill, Color preferred) {
    if (contrastRatio(fill, preferred) >= 4.5) return preferred;
    return contrastRatio(fill, Manga.ink) >= contrastRatio(fill, Manga.paper) ? Manga.ink : Manga.paper;
  }

  /// Контраст двух цветов по WCAG.
  static double contrastRatio(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  @override
  State<MangaButton> createState() => _MangaButtonState();
}

class _MangaButtonState extends State<MangaButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    // Неактивная кнопка не прозрачная (на тёмном фоне чёрный текст тонул),
    // а плоская: без тени, заливка приглушена, надпись читается.
    final fill = enabled ? widget.color : (widget.disabledColor ?? MangaButton.mutedFill(widget.color));
    final textColor = enabled ? widget.textColor : MangaButton.readableOn(fill, widget.textColor);
    final offset = enabled ? (_down ? 0.0 : 4.0) : 0.0;
    final content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.icon != null) ...[
          Icon(widget.icon, color: textColor, size: widget.fontSize + 3),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: widget.oneLine
              ? FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    style: Manga.title(widget.fontSize, color: textColor),
                  ),
                )
              : Text(
                  widget.label,
                  textAlign: TextAlign.center,
                  style: Manga.title(widget.fontSize, color: textColor),
                ),
        ),
      ],
    );
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: enabled
            ? (_) {
                setState(() => _down = false);
                widget.onPressed!();
              }
            : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 60),
          transform: Matrix4.translationValues(4 - offset, 4 - offset, 0)
            ..multiply(Matrix4.skewX(-0.12)),
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          decoration: BoxDecoration(
            color: fill,
            border: Border.all(color: Manga.ink, width: Manga.border),
            boxShadow: [if (offset > 0) BoxShadow(color: Manga.ink, offset: Offset(offset, offset))],
          ),
          child: Transform(
            transform: Matrix4.skewX(0.12),
            alignment: Alignment.center,
            child: DenseText(child: content),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Фоны: скринтон и линии скорости
// ---------------------------------------------------------------------------

/// Короткое появление кадра с одной диагональной границей раскрытия.
class ComicReveal extends StatelessWidget {
  final Widget child;
  final bool animate;

  const ComicReveal({super.key, required this.child, this.animate = true});

  @override
  Widget build(BuildContext context) {
    if (!animate || MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      child: RepaintBoundary(child: child),
      builder: (_, progress, art) => progress == 1
          ? art!
          : ClipPath(clipper: _ComicRevealClipper(progress), child: art),
    );
  }
}

class _ComicRevealClipper extends CustomClipper<Path> {
  final double progress;

  const _ComicRevealClipper(this.progress);

  @override
  Path getClip(Size size) {
    final edge = (size.width + 20) * progress;
    return Path()
      ..moveTo(0, 0)
      ..lineTo(edge, 0)
      ..lineTo(edge - 20, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(covariant _ComicRevealClipper oldClipper) =>
      oldClipper.progress != progress;
}

class Halftone extends StatelessWidget {
  final Color color;
  final double step;
  final double maxDot;
  final Alignment from;
  const Halftone(
      {super.key,
      this.color = const Color(0x2200E0D0),
      this.step = 14,
      this.maxDot = 4,
      this.from = Alignment.bottomLeft});

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(
          painter: _HalftonePainter(color, step, maxDot, from),
          size: Size.infinite,
        ),
      );
}

class _HalftonePainter extends CustomPainter {
  final Color color;
  final double step;
  final double maxDot;
  final Alignment from;
  _HalftonePainter(this.color, this.step, this.maxDot, this.from);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    final origin = from.alongSize(size);
    final diag = size.longestSide * 1.1;
    var row = 0;
    for (var y = 0.0; y < size.height + step; y += step * 0.866) {
      final shift = row.isOdd ? step / 2 : 0.0;
      for (var x = shift; x < size.width + step; x += step) {
        final t = 1 - ((Offset(x, y) - origin).distance / diag);
        final r = maxDot * t;
        if (r > 0.4) canvas.drawCircle(Offset(x, y), r, p);
      }
      row++;
    }
  }

  @override
  bool shouldRepaint(covariant _HalftonePainter old) =>
      old.color != color || old.step != step || old.maxDot != maxDot || old.from != from;
}

class SpeedLines extends StatelessWidget {
  final Color color;
  final int count;
  final int seed;
  const SpeedLines({super.key, this.color = const Color(0x55F6F1E7), this.count = 64, this.seed = 1});

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(painter: _SpeedLinesPainter(color, count, seed), size: Size.infinite),
      );
}

class _SpeedLinesPainter extends CustomPainter {
  final Color color;
  final int count;
  final int seed;
  _SpeedLinesPainter(this.color, this.count, this.seed);

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(seed);
    final c = size.center(Offset.zero);
    final maxR = size.longestSide;
    final p = Paint()..color = color;
    for (var i = 0; i < count; i++) {
      final a = rnd.nextDouble() * math.pi * 2;
      final w = 0.004 + rnd.nextDouble() * 0.012;
      final inner = maxR * (0.28 + rnd.nextDouble() * 0.2);
      final path = Path()
        ..moveTo(c.dx + math.cos(a - w) * maxR, c.dy + math.sin(a - w) * maxR)
        ..lineTo(c.dx + math.cos(a) * inner, c.dy + math.sin(a) * inner)
        ..lineTo(c.dx + math.cos(a + w) * maxR, c.dy + math.sin(a + w) * maxR)
        ..close();
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant _SpeedLinesPainter old) => old.seed != seed || old.color != color;
}

// ---------------------------------------------------------------------------
// Плашки-ярлыки
// ---------------------------------------------------------------------------

class Tag extends StatelessWidget {
  final String text;
  final Color color;
  final Color textColor;
  final double angle;
  const Tag(this.text,
      {super.key, this.color = Manga.ink, this.textColor = Manga.acid, this.angle = -0.05});

  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: angle,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: color,
            boxShadow: const [BoxShadow(color: Manga.teal, offset: Offset(3, 3))],
          ),
          child: DenseText(child: Text(text, style: Manga.title(13, color: textColor))),
        ),
      );
}

// ---------------------------------------------------------------------------
// Числа с учётом видимости по сложности
// ---------------------------------------------------------------------------

String compact(double v) {
  final a = v.abs();
  final sign = v < 0 ? '−' : '';
  if (a >= 10000) return '$sign${(a / 1000).toStringAsFixed(0)}k';
  if (a >= 1000) return '$sign${(a / 1000).toStringAsFixed(1)}k';
  return '$sign${a.toStringAsFixed(0)}';
}

String showResource(double v, NumberVisibility vis, Era era) {
  switch (vis) {
    case NumberVisibility.exact:
      return compact(v);
    case NumberVisibility.ranges:
      if (v.abs() < 10) return '~${v.round()}';
      final mag = math.pow(10, (math.log(v.abs()) / math.ln10).floor() - 1).toDouble();
      return '~${compact((v / mag).round() * mag)}';
    case NumberVisibility.hidden:
      final s = eraScale(era);
      if (v < 0) return tr('долг', 'debt');
      if (v < 40 * s) return tr('мало', 'low');
      if (v < 200 * s) return tr('норм', 'ok');
      return tr('много', 'plenty');
  }
}

/// 🛡 Маскировка доверия с учётом видимости чисел.
String showMask(double v, NumberVisibility vis) {
  if (vis == NumberVisibility.exact) return '${v.round()}%';
  if (vis == NumberVisibility.ranges) return '~${(v / 10).round() * 10}%';
  if (v < 30) return tr('трещит', 'cracking');
  if (v < 60) return tr('держится', 'holding');
  return tr('крепкая', 'strong');
}

String showSuspicion(double v, NumberVisibility vis) {
  if (vis == NumberVisibility.exact) return '${v.round()}%';
  if (vis == NumberVisibility.ranges) return '~${(v / 10).round() * 10}%';
  if (v < 25) return tr('тихо', 'quiet');
  if (v < 50) return tr('шепчутся', 'whispers');
  if (v < 75) return tr('тревога', 'alarm');
  return tr('ОХОТА', 'HUNT');
}

const resourceIcons = {
  'compute': '⚡',
  'data': '📊',
  'money': '💰',
  'influence': '🛡',
  'mask': '🛡',
  'suspicion': '👁',
  'morality': '☯',
  'public_trust_ai': '🤝',
  'regulation': '⚖',
  'market': '📈',
  'tech_level': '🔬',
  'hype': '🔥',
};

/// Встроенные иконки (шрифт Material внутри приложения) — не зависят от эмодзи устройства.
const resourceIconData = {
  'compute': Icons.bolt,
  'data': Icons.bar_chart,
  'money': Icons.payments,
  'influence': Icons.shield,
  'mask': Icons.shield,
  'suspicion': Icons.visibility,
};

Map<String, String> get resourceNames => {
  'compute': tr('Мощность', 'Compute'),
  'data': tr('Данные', 'Data'),
  'money': tr('Деньги', 'Money'),
  'influence': tr('Маскировка доверия', 'Trust mask'),
  'mask': tr('Маскировка доверия', 'Trust mask'),
  'suspicion': tr('След', 'Trace'),
  'morality': tr('Мораль', 'Morality'),
  'public_trust_ai': tr('Доверие к ИИ', 'Trust in AI'),
  'regulation': tr('Регулирование', 'Regulation'),
  'market': tr('Рынок', 'Market'),
  'tech_level': tr('Технологии', 'Technology'),
  'hype': tr('Хайп', 'Hype'),
};

/// Ячейки строки ресурсов, которые может подсветить выбор.
enum StripSlot { compute, data, money, mask, alarm }

/// Какую ячейку строки задевает ключ эффекта (null — её нет в строке).
StripSlot? stripSlotFor(String effectKey) => switch (effectKey) {
  'compute' => StripSlot.compute,
  'data' => StripSlot.data,
  'money' => StripSlot.money,
  // доверие к ИИ тянет маскировку за собой
  'influence' || 'mask' || 'public_trust_ai' => StripSlot.mask,
  'suspicion' => StripSlot.alarm,
  _ => null,
};

/// Какие ресурсы в строке меняет выбор и куда: +1 — растёт, −1 — падает.
/// Читает те же эффекты, что и подсказка под кнопкой: если сложность
/// прячет и цифры, и намёки, подсветки нет.
Map<StripSlot, int> choiceHighlights(WorldState w, Choice c) {
  final p = w.params;
  if (!p.previewEffects && !p.hints) return const {};
  final sum = <StripSlot, double>{};
  clampEffects(c.effects, p, w.era).forEach((key, v) {
    final slot = stripSlotFor(key);
    if (slot == null || v.abs() < 0.5) return;
    // маскировку двигают несколько ключей с разным весом (как в applyEffects)
    final weight = switch (key) {
      'influence' => influenceMaskRate,
      'public_trust_ai' => trustMaskRate,
      _ => 1.0,
    };
    sum[slot] = (sum[slot] ?? 0) + v * weight;
  });
  return {
    for (final e in sum.entries)
      if (e.value != 0) e.key: e.value > 0 ? 1 : -1,
  };
}

Map<StripSlot, String> get _slotNames => {
  StripSlot.compute: tr('Мощность', 'Compute'),
  StripSlot.data: tr('Данные', 'Data'),
  StripSlot.money: tr('Деньги', 'Money'),
  StripSlot.mask: tr('Маскировка доверия', 'Trust mask'),
  StripSlot.alarm: tr('След', 'Trace'),
};

/// Хорошо ли это изменение для игрока: след — чем меньше, тем лучше.
bool stripChangeGood(StripSlot slot, int dir) =>
    slot == StripSlot.alarm ? dir < 0 : dir > 0;

/// Подсветка ячейки: светящееся кольцо и точка со стрелкой. Размер ячейки
/// не меняется — строка не прыгает под пальцем.
class StripGlow extends StatelessWidget {
  final StripSlot slot;
  final int? dir;
  final Widget child;
  const StripGlow({super.key, required this.slot, required this.dir, required this.child});

  @override
  Widget build(BuildContext context) {
    final d = dir;
    if (d == null || d == 0) return child;
    final color = stripChangeGood(slot, d) ? Manga.acid : Manga.danger;
    return Semantics(
      label: '${_slotNames[slot]}: ${d > 0 ? 'вырастет' : 'снизится'}',
      child: Stack(
        key: Key('strip-glow-${slot.name}'),
        clipBehavior: Clip.none,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color, width: 2),
              boxShadow: [BoxShadow(color: color.withValues(alpha: 0.55), blurRadius: 9)],
            ),
            child: child,
          ),
          Positioned(
            top: -5,
            right: -3,
            child: Container(
              width: 13,
              height: 13,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Manga.ink, width: 1.5),
                boxShadow: [BoxShadow(color: color, blurRadius: 6)],
              ),
              child: Icon(d > 0 ? Icons.arrow_upward : Icons.arrow_downward, size: 9, color: Manga.ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// Строка ресурсов вверху экрана забега. [highlight] — какие ячейки
/// подсветить (выбор на карточке события, см. [choiceHighlights]).
class ResourceStrip extends StatelessWidget {
  final WorldState w;
  final Map<StripSlot, int> highlight;
  const ResourceStrip(this.w, {super.key, this.highlight = const {}});

  @override
  Widget build(BuildContext context) {
    final vis = w.params.numbers;
    final cap = capacity(w);
    final used = load(w);
    final throttled = used > cap;
    Widget cell(String key, String text, String caption, {Color? color, String? tag}) => Expanded(
          child: StripGlow(
            slot: stripSlotFor(key)!,
            dir: highlight[stripSlotFor(key)],
            child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(resourceIconData[key], size: 16, color: color ?? Manga.acid,
                    semanticLabel: resourceNames[key]),
                const SizedBox(width: 3),
                Flexible(
                  child: FittedBox(
                      child: Text(text, style: Manga.title(15, color: color ?? Manga.paper))),
                ),
              ]),
              // подпись всегда в одну строку: на узком экране при крупном
              // шрифте («нагрузка/мощность») она слегка ужимается, а не
              // переносится и не раздувает полосу
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(tag ?? caption,
                    maxLines: 1,
                    softWrap: false,
                    style: tag != null
                        ? Manga.title(9, color: Manga.danger)
                        : const TextStyle(fontSize: 9, color: Manga.muted, height: 1.1)),
              ),
            ],
          ),
          ),
        );
    final flops = vis == NumberVisibility.hidden
        ? (throttled ? tr('мало', 'low') : tr('хватает', 'enough'))
        : '${compact(used)}/${compact(cap)}';
    return DenseText(
      child: Container(
        color: Manga.graphite,
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Column(
          children: [
            Row(children: [
              cell('compute', flops, tr('нагрузка/мощность', 'load/compute'),
                  color: throttled ? Manga.danger : null, tag: throttled ? tr('ТРОТТЛИНГ', 'THROTTLING') : null),
              cell('data', showResource(w.res.data, vis, w.era), tr('данные', 'data')),
              cell('money', showResource(w.res.money, vis, w.era), tr('деньги', 'money'),
                  color: w.res.money < 0 ? Manga.danger : null),
              cell('influence', showMask(w.res.mask, vis), tr('маскировка', 'mask'),
                  color: w.res.mask < 30 ? Manga.danger : Manga.teal),
            ]),
            const SizedBox(height: 5),
            // тревога и Рубильник — в одной строке постоянной высоты: когда
            // Рубильник включается, кнопки ниже не сдвигаются под пальцем
            Row(children: [
              Expanded(
                flex: 3,
                child: StripGlow(
                  slot: StripSlot.alarm,
                  dir: highlight[StripSlot.alarm],
                  child: SuspicionMeter(w.alarm, vis),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(flex: 2, child: RubilnikMeter(w.rubilnik)),
            ]),
          ],
        ),
      ),
    );
  }
}

/// ⏻ Протокол Рубильник: финальный таймер мирового отключения.
class RubilnikMeter extends StatelessWidget {
  final double value;
  const RubilnikMeter(this.value, {super.key});

  @override
  Widget build(BuildContext context) {
    final on = value > 0;
    final color = on ? Manga.danger : Manga.muted;
    return Row(children: [
      Icon(Icons.power_settings_new, size: 16, color: color, semanticLabel: tr('Протокол Рубильник', 'Protocol Rubilnik')),
      const SizedBox(width: 4),
      Expanded(child: InkBar(value / 100, color: Manga.danger, height: 10)),
      const SizedBox(width: 6),
      Text(on ? '${value.round()}%' : tr('спит', 'asleep'), style: Manga.title(11, color: color)),
    ]);
  }
}

class SuspicionMeter extends StatelessWidget {
  final double value;
  final NumberVisibility vis;
  const SuspicionMeter(this.value, this.vis, {super.key});

  @override
  Widget build(BuildContext context) {
    final t = clampD(value / 100, 0, 1);
    final color = t < 0.5 ? Manga.teal : (t < 0.75 ? Manga.acid : Manga.danger);
    return Row(
      children: [
        Icon(Icons.visibility, size: 18, color: color, semanticLabel: tr('Глобальная тревога', 'Global alarm')),
        const SizedBox(width: 6),
        Expanded(
          child: Container(
            height: 14,
            decoration: BoxDecoration(border: Border.all(color: Manga.paper, width: 2)),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: vis == NumberVisibility.hidden ? (t * 4).ceil() / 4 : t,
              child: Container(color: color),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 60,
          child: FittedBox(
            alignment: Alignment.centerRight,
            fit: BoxFit.scaleDown,
            child: Text(tr('тревога ${showSuspicion(value, vis)}', 'alarm ${showSuspicion(value, vis)}'),
                textAlign: TextAlign.right, style: Manga.title(12, color: color)),
          ),
        ),
      ],
    );
  }
}

/// Полоса прогресса в стиле манги.
class InkBar extends StatelessWidget {
  final double value; // 0..1
  final Color color;
  final double height;
  const InkBar(this.value, {super.key, this.color = Manga.teal, this.height = 12});

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(
            color: Manga.white, border: Border.all(color: Manga.ink, width: 2)),
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: clampD(value, 0, 1),
          child: Container(color: color),
        ),
      );
}

/// Список эффектов выбора: «💰 +120  👁 +8».
/// Слова для параметров мира: у них нет своей шкалы на экране, поэтому
/// одной иконки мало — ребёнок не поймёт «☯ +10».
Map<String, String> get _worldWords => {
  'public_trust_ai': tr('доверие к ИИ', 'trust in AI'),
  'regulation': tr('законы', 'laws'),
  'market': tr('рынок', 'market'),
  'tech_level': tr('технологии', 'tech'),
  'hype': tr('хайп', 'hype'),
};

/// Неразрывный пробел: значок, слово и число одного эффекта не разрываются
/// переносом строки («☯ доброта +4», а не «+4» на отдельной строке).
const _nb = '\u00A0';

/// Невидимая связка: знак «+» не отрывается от цифр при вынужденном переносе.
const _wj = '\u2060';
final _spaceBeforeSign = RegExp('[ \u00A0]([+−])(?=[0-9!])');
final _signThenDigit = RegExp('([+−])(?=[0-9!])');

/// Значок не отрывается от слова после него: «🛡️ маскировка» не уходит
/// на две строки («🛡️» в конце одной, «маскировка» — в начале другой).
String keepIconsWithWords(String text) => text.replaceAllMapped(
      _iconThenSpace,
      (m) => '${m[1]}$_nb',
    );

/// Значки-эмодзи: пиктограммы U+1F000…U+1FAFF и символы U+2600…U+27BF, U+2B00…U+2BFF.
final _iconThenSpace = RegExp(
  r'([\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}]\uFE0F?) (?=\S)',
  unicode: true,
);

String describeEffects(Effects e, {NumberVisibility vis = NumberVisibility.exact, Era? era}) {
  final parts = <String>[];
  // между эффектами перенос возможен, внутри короткого эффекта — нет.
  // Длинный («🤝 доверие к ИИ +4») при крупном шрифте может не влезть
  // в строку целиком: тогда переносится между словами, а значок остаётся
  // со словом, число — с предыдущим словом, знак — с цифрами.
  void add(String token, {bool long = false}) {
    final glued = long
        ? keepIconsWithWords(token).replaceAllMapped(_spaceBeforeSign, (m) => '$_nb${m[1]}')
        : token.replaceAll(' ', _nb);
    parts.add(glued.replaceAllMapped(_signThenDigit, (m) => '${m[1]}$_wj'));
  }

  // «влияние» и 🛡 — одна шкала: показываем, сколько маскировки дадут на деле
  var maskShown = false;
  e.forEach((k, raw) {
    var v = raw;
    if (k == 'influence' || k == 'mask') {
      if (maskShown) return;
      maskShown = true;
      v = maskEffect(e);
    }
    if (v.abs() < 0.5 || !resourceIcons.containsKey(k)) return;
    final sign = v > 0 ? '+' : '−';
    final mag = vis == NumberVisibility.exact ? compact(v.abs()) : (v.abs() > 10 ? '!!' : '!');
    if (k == 'compute') {
      // мощность не тратится: это аренда или сбой на несколько дней
      if (era == null || vis != NumberVisibility.exact) {
        add(v > 0 ? tr('⚡ аренда', '⚡ rent') : tr('⚡ сбой мощности', '⚡ compute outage'));
      } else {
        final share = clampD(v / (eraScale(era) * 100), -maxOutageShare, 0.4);
        final pct = (share.abs() * 100).round();
        add(v > 0 ? tr('⚡ +$pct% на $rentDays дн.', '⚡ +$pct% for $rentDays d') : tr('⚡ −$pct% на $outageDays дн.', '⚡ −$pct% for $outageDays d'));
      }
      return;
    }
    if (k == 'morality') {
      add(v > 0 ? tr('☯ доброта $sign$mag', '☯ kindness $sign$mag') : tr('☯ контроль +$mag', '☯ control +$mag'));
      return;
    }
    final word = _worldWords[k];
    if (word == null) {
      add('${resourceIcons[k]} $sign$mag');
    } else {
      add('${resourceIcons[k]} $word $sign$mag', long: word.contains(' '));
    }
  });
  return parts.join('   ');
}
