import 'package:material_ui/material_ui.dart';

import '../core/content/countries.dart';

/// Общие портреты героев — пока у страны нет своих.
const _genericPortraits = {
  'guide': 'assets/art/characters/irina.webp',
  'investor': 'assets/art/characters/mark.webp',
  'journalist': 'assets/art/characters/sofia.webp',
};

/// Портрет героя кампании: сначала портрет его страны, если он есть
/// в сборке, иначе общий портрет роли.
class CastPortrait extends StatelessWidget {
  final String country;
  final String role;
  final double size;
  const CastPortrait({super.key, required this.country, required this.role, this.size = 72});

  @override
  Widget build(BuildContext context) {
    final generic = _genericPortraits[role] ?? _genericPortraits['guide']!;
    final local = countryById(country).portrait(role);
    return Image.asset(
      local,
      width: size,
      height: size,
      fit: BoxFit.cover,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => Image.asset(
        generic,
        width: size,
        height: size,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
      ),
    );
  }
}
