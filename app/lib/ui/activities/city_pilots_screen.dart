import 'package:material_ui/material_ui.dart';

import '../../core/activities/city_pilots.dart';
import '../../main.dart';
import '../manga.dart';

class CityPilotsScreen extends StatefulWidget {
  const CityPilotsScreen({super.key});

  @override
  State<CityPilotsScreen> createState() => _CityPilotsScreenState();
}

class _CityPilotsScreenState extends State<CityPilotsScreen> {
  final _cities = <CityPilot>{};
  bool _busy = false;
  String? _error;

  void _toggle(CityPilot city) {
    setState(() {
      _error = null;
      if (!_cities.remove(city)) _cities.add(city);
    });
  }

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() => _busy = true);
    final result = await GameScope.read(context).submitCityPilots(_cities);
    if (!mounted) return;
    if (result.ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _busy = false;
        _error = result.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = PilotPlan(_cities);
    final package = plan.package;
    final excess = [
      if (plan.budget > PilotPlan.budgetLimit) 'бюджет',
      if (plan.load > PilotPlan.loadLimit) 'мощность',
      if (plan.days > PilotPlan.dayLimit) 'срок',
    ];
    final feedback =
        _error ??
        package?.reward ??
        (excess.isEmpty
            ? 'Выбрано ${plan.cities.length} из ${PilotPlan.cityCount}'
            : 'За пределами лимита · ${excess.join(', ')}');
    return Scaffold(
      backgroundColor: Manga.ink,
      appBar: AppBar(
        title: Text(
          'ГОРОДСКИЕ ПИЛОТЫ',
          style: Manga.title(20, color: Manga.acid),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              children: [
                const Text(
                  'Выберите два города. Команда запускает пилоты по очереди, а ядро поддерживает оба сразу.',
                  style: TextStyle(color: Manga.paper, fontSize: 15),
                ),
                const SizedBox(height: 12),
                for (final city in CityPilot.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: CheckboxListTile(
                      value: _cities.contains(city),
                      onChanged:
                          _busy ||
                              (_cities.length == PilotPlan.cityCount &&
                                  !_cities.contains(city))
                          ? null
                          : (_) => _toggle(city),
                      tileColor: Manga.paper,
                      selectedTileColor: Manga.acid,
                      selected: _cities.contains(city),
                      checkColor: Manga.ink,
                      activeColor: Manga.teal,
                      title: Text(city.title, style: Manga.title(16)),
                      subtitle: Text(
                        '${city.request}\n${city.budget} кр. · ${city.load} мощности · ${city.days} дн.',
                        style: const TextStyle(color: Manga.ink, fontSize: 13),
                      ),
                      isThreeLine: true,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                liveRegion: true,
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    _Limit('Бюджет', plan.budget, PilotPlan.budgetLimit),
                    _Limit('Мощность', plan.load, PilotPlan.loadLimit),
                    _Limit('Дни', plan.days, PilotPlan.dayLimit),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                feedback,
                textAlign: TextAlign.center,
                style: Manga.title(
                  14,
                  color: _error != null || excess.isNotEmpty
                      ? Manga.danger
                      : Manga.paper,
                ),
              ),
              const SizedBox(height: 8),
              MangaButton(
                'УТВЕРДИТЬ ПЛАН',
                expand: true,
                onPressed: _busy || package == null ? null : _confirm,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Limit extends StatelessWidget {
  final String name;
  final int used;
  final int max;

  const _Limit(this.name, this.used, this.max);

  @override
  Widget build(BuildContext context) => Tag(
    '$name $used/$max${used > max ? ' ↑' : ''}',
    color: used > max ? Manga.danger : Manga.paper,
    textColor: Manga.ink,
  );
}
