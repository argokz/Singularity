/// Детерминированный ГСЧ (Mulberry32).
///
/// Работает одинаково на Dart VM и в вебе (dart2js): все операции
/// держатся в пределах 32 бит, умножение разложено на 16-битные половины,
/// чтобы не терять точность в JS.
class Rng {
  int _state;

  Rng(int seed) : _state = seed & 0xffffffff;

  int get state => _state;
  set state(int v) => _state = v & 0xffffffff;

  static int _imul(int a, int b) {
    final al = a & 0xffff;
    final ah = (a >> 16) & 0xffff;
    return ((al * b) + (((ah * b) & 0xffff) << 16)) & 0xffffffff;
  }

  /// Следующее 32-битное беззнаковое число.
  int nextUint32() {
    _state = (_state + 0x6D2B79F5) & 0xffffffff;
    var t = _state;
    t = _imul(t ^ (t >> 15), t | 1);
    t = (t ^ (t + _imul(t ^ (t >> 7), t | 61))) & 0xffffffff;
    return (t ^ (t >> 14)) & 0xffffffff;
  }

  /// Число в [0, 1).
  double nextDouble() => nextUint32() / 4294967296.0;

  /// Целое в [0, max).
  int nextInt(int max) {
    if (max <= 0) return 0;
    return (nextDouble() * max).floor();
  }

  /// Целое в [min, max] включительно.
  int range(int min, int max) => min + nextInt(max - min + 1);

  bool chance(double p) => nextDouble() < p;

  T pick<T>(List<T> items) => items[nextInt(items.length)];

  List<T> shuffled<T>(List<T> items) {
    final list = List<T>.of(items);
    for (var i = list.length - 1; i > 0; i--) {
      final j = nextInt(i + 1);
      final tmp = list[i];
      list[i] = list[j];
      list[j] = tmp;
    }
    return list;
  }

  /// Новый независимый поток из текущего (для подсистем).
  Rng fork() => Rng(nextUint32() ^ 0x9E3779B9);
}
