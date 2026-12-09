import '../l10n.dart';

const cityPilotsEventId = 'campaign_episode_startup';

enum CityPilot {
  lipovsk(5, 3, 3),
  ozersk(3, 4, 4),
  kedrovsk(3, 2, 5),
  mayachny(7, 4, 2);

  final int budget;
  final int load;
  final int days;

  const CityPilot(this.budget, this.load, this.days);

  String get title => switch (this) {
    lipovsk => tr('Липовск', 'Lipovsk'),
    ozersk => tr('Озёрск', 'Ozersk'),
    kedrovsk => tr('Кедровск', 'Kedrovsk'),
    mayachny => tr('Маячный', 'Mayachny'),
  };

  String get request => switch (this) {
    lipovsk => tr('Расписание для поликлиник', 'Clinic schedules'),
    ozersk => tr('Маршруты к пересадочным узлам', 'Routes to transfer hubs'),
    kedrovsk => tr('График для складов', 'Warehouse timetable'),
    mayachny => tr('Окна разгрузки в порту', 'Port unloading slots'),
  };
}

enum PilotPackage {
  municipal(
    flag: 'campaign_mark_package_municipal',
    cities: [CityPilot.lipovsk, CityPilot.ozersk],
    data: 8,
  ),
  logistics(
    flag: 'campaign_mark_package_logistics',
    cities: [CityPilot.kedrovsk, CityPilot.mayachny],
    money: 8,
  );

  final String flag;
  final List<CityPilot> cities;
  final int data;
  final int money;

  const PilotPackage({
    required this.flag,
    required this.cities,
    this.data = 0,
    this.money = 0,
  });

  String get reply => switch (this) {
    municipal => tr('«Озёрск откроет нам архив пересадок. Сразу проверьте там вечерние рейсы».',
        '"Ozersk will open its transfer archive to us. Check the evening buses there right away."'),
    logistics => tr('«Порт перечислит аванс сегодня. За вечерние часы теперь придётся отвечать перед двумя городами».',
        '"The port will send the advance today. Now we answer to two cities for the evening hours."'),
  };

  /// Шаблон с героями: подставлять через castText(w.cast, audit).
  String get audit => switch (this) {
    municipal => tr('Озёрск напоминает {investor.dat} об обещанных вечерних рейсах. В отчёте они исчезли.',
        'Ozersk reminds {investor} about the promised evening buses. They vanished from the report.'),
    logistics => tr('Маячный спрашивает {investor.acc}, почему новый график порта оставил ночную смену без автобуса.',
        'Mayachny asks {investor} why the new port timetable left the night shift without a bus.'),
  };

  String get reward => money > 0 ? tr('Кредиты +$money', 'Credits +$money') : tr('Данные +$data', 'Data +$data');

  static PilotPackage? fromFlags(Map<String, int> flags) {
    for (final package in values) {
      if (flags.containsKey(package.flag)) return package;
    }
    return null;
  }
}

class PilotPlan {
  static const cityCount = 2;
  static const budgetLimit = 11;
  static const loadLimit = 7;
  static const dayLimit = 7;

  final Set<CityPilot> cities;

  PilotPlan(Iterable<CityPilot> cities) : cities = Set.unmodifiable(cities);

  int get budget => cities.fold(0, (sum, city) => sum + city.budget);
  int get load => cities.fold(0, (sum, city) => sum + city.load);
  int get days => cities.fold(0, (sum, city) => sum + city.days);

  PilotPackage? get package {
    if (cities.length != cityCount ||
        budget > budgetLimit ||
        load > loadLimit ||
        days > dayLimit) {
      return null;
    }
    for (final package in PilotPackage.values) {
      if (cities.containsAll(package.cities)) return package;
    }
    return null;
  }
}
