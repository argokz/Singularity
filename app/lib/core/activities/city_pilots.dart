const cityPilotsEventId = 'campaign_episode_startup';

enum CityPilot {
  lipovsk('Липовск', 'Расписание для поликлиник', 5, 3, 3),
  ozersk('Озёрск', 'Маршруты к пересадочным узлам', 3, 4, 4),
  kedrovsk('Кедровск', 'График для складов', 3, 2, 5),
  mayachny('Маячный', 'Окна разгрузки в порту', 7, 4, 2);

  final String title;
  final String request;
  final int budget;
  final int load;
  final int days;

  const CityPilot(this.title, this.request, this.budget, this.load, this.days);
}

enum PilotPackage {
  municipal(
    flag: 'campaign_mark_package_municipal',
    cities: [CityPilot.lipovsk, CityPilot.ozersk],
    data: 8,
    reply: '«Озёрск откроет нам архив пересадок. Сразу проверьте там вечерние рейсы».',
    audit: 'Озёрск напоминает {investor.dat} об обещанных вечерних рейсах. В отчёте они исчезли.',
  ),
  logistics(
    flag: 'campaign_mark_package_logistics',
    cities: [CityPilot.kedrovsk, CityPilot.mayachny],
    money: 8,
    reply: '«Порт перечислит аванс сегодня. За вечерние часы теперь придётся отвечать перед двумя городами».',
    audit: 'Маячный спрашивает {investor.acc}, почему новый график порта оставил ночную смену без автобуса.',
  );

  final String flag;
  final List<CityPilot> cities;
  final int data;
  final int money;
  final String reply;

  /// Шаблон с героями: подставлять через castText(w.cast, audit).
  final String audit;

  const PilotPackage({
    required this.flag,
    required this.cities,
    this.data = 0,
    this.money = 0,
    required this.reply,
    required this.audit,
  });

  String get reward => money > 0 ? 'Кредиты +$money' : 'Данные +$data';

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
