/// Русское множественное число по последним цифрам: 1, 21 — [one];
/// 2–4, 22–24 — [few]; 0, 5–20, 25… — [many] (и 11–14 тоже [many]).
///
/// `ruPlural(5, 'основатель', 'основателя', 'основателей')` → `основателей`.
String ruPlural(int n, String one, String few, String many) {
  final m10 = n.abs() % 10, m100 = n.abs() % 100;
  if (m100 >= 11 && m100 <= 14) return many;
  if (m10 == 1) return one;
  if (m10 >= 2 && m10 <= 4) return few;
  return many;
}
