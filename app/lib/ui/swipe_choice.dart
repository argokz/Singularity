import 'package:material_ui/material_ui.dart';

import 'manga.dart';

/// Порог свайпа: доля ширины карточки, после которой выбор засчитан.
const swipeThreshold = 0.28;

/// С какого сдвига (в пикселях) карточка «склоняется» к варианту.
const swipeLeanDeadzone = 12.0;

/// Какой выбор даст свайп на [dx] пикселей при ширине [width]:
/// влево — первый (0), вправо — второй (1), не дотянули — null.
int? swipeChoiceFor(double dx, double width, {double threshold = swipeThreshold}) {
  if (width <= 0) return null;
  if (dx <= -threshold * width) return 0;
  if (dx >= threshold * width) return 1;
  return null;
}

/// К какому варианту склоняется карточка (ещё не засчитан): по знаку сдвига.
int? swipeLeanFor(double dx) =>
    dx.abs() < swipeLeanDeadzone ? null : (dx < 0 ? 0 : 1);

/// Карточка в стиле «Reigns»: её можно смахнуть влево или вправо, чтобы
/// выбрать один из двух вариантов. Пока палец держит карточку, сверху
/// видно, какой вариант будет выбран. Не дотянули до порога — карточка
/// пружинит назад. Кнопки под карточкой остаются: свайп — только ускоритель.
///
/// Без [animate] (лёгкие анимации, «уменьшить движение») карточка не
/// наклоняется и возвращается на место сразу, без пружины.
class SwipeChoice extends StatefulWidget {
  final Widget child;

  /// Подписи двух вариантов: [0] — влево, [1] — вправо.
  final List<String> labels;
  final bool enabled;
  final bool animate;

  /// Куда склоняется карточка (null — стоит ровно). Для подсветки ресурсов
  /// и взгляда ядра.
  final ValueChanged<int?>? onLean;

  /// Свайп засчитан: индекс выбора.
  final ValueChanged<int> onChoose;

  const SwipeChoice({
    super.key,
    required this.child,
    required this.labels,
    required this.onChoose,
    this.onLean,
    this.enabled = true,
    this.animate = true,
  });

  @override
  State<SwipeChoice> createState() => _SwipeChoiceState();
}

class _SwipeChoiceState extends State<SwipeChoice>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  )..addListener(_springTick);
  double _dx = 0;
  double _from = 0;
  double _width = 1;
  int? _lean;

  bool get _animate => widget.animate && !MediaQuery.disableAnimationsOf(context);

  void _springTick() {
    _setDx(_from * (1 - Curves.easeOutBack.transform(_spring.value)));
  }

  void _setDx(double dx) {
    setState(() => _dx = dx);
    final lean = swipeLeanFor(dx);
    if (lean != _lean) {
      _lean = lean;
      widget.onLean?.call(lean);
    }
  }

  void _start(DragStartDetails _) {
    _spring.stop();
  }

  void _update(DragUpdateDetails d) => _setDx(_dx + d.delta.dx);

  void _end(DragEndDetails _) {
    final pick = swipeChoiceFor(_dx, _width);
    _home();
    if (pick != null) widget.onChoose(pick);
  }

  /// Вернуть карточку на место: пружиной или сразу.
  void _home() {
    if (_dx == 0) return;
    if (!_animate) {
      _setDx(0);
      return;
    }
    _from = _dx;
    _spring.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant SwipeChoice old) {
    super.didUpdateWidget(old);
    if (!widget.enabled && _dx != 0 && !_spring.isAnimating) _home();
  }

  @override
  void dispose() {
    _spring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        _width = box.maxWidth.isFinite ? box.maxWidth : MediaQuery.sizeOf(context).width;
        final progress = (_dx.abs() / (swipeThreshold * _width)).clamp(0.0, 1.0);
        final lean = swipeLeanFor(_dx);
        final committed = swipeChoiceFor(_dx, _width) != null;
        final tilt = _animate ? _dx / _width * 0.18 : 0.0;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: widget.enabled ? _start : null,
          onHorizontalDragUpdate: widget.enabled ? _update : null,
          onHorizontalDragEnd: widget.enabled ? _end : null,
          onHorizontalDragCancel: widget.enabled ? _home : null,
          child: Transform.translate(
            offset: Offset(_dx, 0),
            child: Transform.rotate(
              angle: tilt,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  widget.child,
                  if (lean != null)
                    Positioned(
                      top: 10,
                      left: 12,
                      right: 12,
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: 0.35 + 0.65 * progress,
                          child: _SwipeStamp(
                            label: widget.labels[lean],
                            right: lean == 1,
                            committed: committed,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Плашка над карточкой: какой вариант будет выбран.
class _SwipeStamp extends StatelessWidget {
  final String label;
  final bool right;
  final bool committed;
  const _SwipeStamp({required this.label, required this.right, required this.committed});

  @override
  Widget build(BuildContext context) => Align(
    alignment: right ? Alignment.topRight : Alignment.topLeft,
    child: Container(
      key: const Key('swipe-stamp'),
      constraints: const BoxConstraints(maxWidth: 300),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: committed ? Manga.acid : Manga.paper,
        border: Border.all(color: Manga.ink, width: Manga.border),
        boxShadow: const [BoxShadow(color: Manga.pulse, offset: Offset(4, 4))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!right) const Icon(Icons.west, size: 18, color: Manga.ink),
          if (!right) const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Manga.title(15),
            ),
          ),
          if (right) const SizedBox(width: 6),
          if (right) const Icon(Icons.east, size: 18, color: Manga.ink),
        ],
      ),
    ),
  );
}
