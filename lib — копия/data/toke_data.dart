import '../models/models.dart';

/// Реальные КП ТОКЕ-2026 (300 км: Петрозаводск -> Кижи -> Медвежьегорск -> Повенец).
/// Все точки можно править прямо в приложении (вкладка «Настройки»).
class TokeData {
  static const int totalKm = 300;

  static final List<Checkpoint> checkpoints = [
    Checkpoint(id: 1, name: "СТАРТ Петрозаводск", shortName: "Старт", km: 0, serviced: true, stopMin: 0, lat: 61.791, lng: 34.391),
    Checkpoint(id: 2, name: "ИВАНОВСКИЙ МАЯК", shortName: "Ивановский", km: 15, serviced: false, stopMin: 0, lat: 61.752444, lng: 34.651669),
    Checkpoint(id: 3, name: "ЯЛГУБА", shortName: "Ялгуба", km: 31, serviced: true, stopMin: 30, lat: 61.871314, lng: 34.5727),
    Checkpoint(id: 4, name: "МОНАК МАЯК", shortName: "Монак", km: 41, serviced: false, stopMin: 0, lat: 61.843689, lng: 34.757458),
    Checkpoint(id: 5, name: "ГАРНИЦКИЙ МАЯК", shortName: "Гарницкий", km: 63, serviced: false, stopMin: 0, lat: 61.913811, lng: 35.137519),
    Checkpoint(id: 6, name: "Обход ЛЭП", shortName: "ЛЭП", km: 78, serviced: false, stopMin: 0, lat: 62.035419, lng: 35.238547),
    Checkpoint(id: 7, name: "Парк Кижи", shortName: "Парк Кижи", km: 80, serviced: false, stopMin: 0, lat: 62.053372, lng: 35.231967),
    Checkpoint(id: 8, name: "Кижи 1", shortName: "Кижи 1", km: 81, serviced: false, stopMin: 0, lat: 62.057594, lng: 35.231356),
    Checkpoint(id: 9, name: "Кижи 2", shortName: "Кижи 2", km: 81, serviced: false, stopMin: 0, lat: 62.062986, lng: 35.231556),
    Checkpoint(id: 10, name: "КИЖИ КП", shortName: "Кижи", km: 82, serviced: true, stopMin: 60, lat: 62.068131, lng: 35.225967),
    Checkpoint(id: 11, name: "Кижи Аут", shortName: "Кижи Аут", km: 87, serviced: false, stopMin: 0, lat: 62.090172, lng: 35.306339),
    Checkpoint(id: 12, name: "ВОРОНИЙ ОСТРОВ", shortName: "Вороний", km: 101, serviced: true, stopMin: 30, lat: 62.178436, lng: 35.506878),
    Checkpoint(id: 13, name: "ПЕСЧАНОЕ", shortName: "Песчаное", km: 116, serviced: true, stopMin: 0, lat: 62.168244, lng: 35.780247),
    Checkpoint(id: 14, name: "ПУДОЖГУБА", shortName: "Пудожгуба", km: 134, serviced: false, stopMin: 0, lat: 62.316389, lng: 35.853333),
    Checkpoint(id: 15, name: "ПЯЛЬМА", shortName: "Пяльма", km: 148, serviced: true, stopMin: 30, lat: 62.430364, lng: 35.839364),
    Checkpoint(id: 16, name: "ЧЁЛМУЖИ ДЕЛЬТА", shortName: "Чёлм.Дельта", km: 168, serviced: true, stopMin: 0, lat: 62.559711, lng: 35.582231),
    Checkpoint(id: 17, name: "ПАРК 1", shortName: "Парк 1", km: 169, serviced: false, stopMin: 0, lat: 62.532886, lng: 35.560558),
    Checkpoint(id: 18, name: "ЧЁЛМУЖИ МЫС", shortName: "Чёлм.Мыс", km: 171, serviced: true, stopMin: 30, lat: 62.531917, lng: 35.558083),
    Checkpoint(id: 19, name: "ПАРК 2", shortName: "Парк 2", km: 172, serviced: false, stopMin: 0, lat: 62.532106, lng: 35.555156),
    Checkpoint(id: 20, name: "ВОЗРИЦЫ", shortName: "Возрицы", km: 188, serviced: false, stopMin: 0, lat: 62.656053, lng: 35.388581),
    Checkpoint(id: 21, name: "ПИГМАТКА", shortName: "Пигматка", km: 200, serviced: true, stopMin: 30, lat: 62.705897, lng: 35.209753),
    Checkpoint(id: 22, name: "СИГОВО", shortName: "Сигово", km: 228, serviced: false, stopMin: 0, lat: 62.656833, lng: 34.71525),
    Checkpoint(id: 23, name: "МЕДВЕЖЬЕГОРСК", shortName: "Медвежьег.", km: 258, serviced: true, stopMin: 60, lat: 62.905214, lng: 34.464789),
    Checkpoint(id: 24, name: "G", shortName: "Точка G", km: 272, serviced: false, stopMin: 0, lat: 62.879275, lng: 34.602308),
    Checkpoint(id: 25, name: "МАЯК БЫЧОК", shortName: "Бычок", km: 294, serviced: false, stopMin: 0, lat: 62.773467, lng: 34.871117),
    Checkpoint(id: 26, name: "ФИНИШ ПОВЕНЕЦ", shortName: "Финиш", km: 300, serviced: true, stopMin: 0, lat: 62.831103, lng: 34.806161),
  ];

  static List<Team> seedTeams() => [
        Team(id: "severyane", name: "Северяне", members: "Участник 1, Участник 2", startNumber: 19, cat: "fem", colorValue: 0xFFE63946, progress: 9.0),
        Team(id: "veterok", name: "Ветер.ок", members: "Участник 1, Участник 2", startNumber: 7, cat: "mix", colorValue: 0xFF2A9D8F, progress: 8.2),
        Team(id: "ginger", name: "Ginger Jet", members: "Участник 1, Участник 2", startNumber: 12, cat: "male", colorValue: 0xFFF4A261, progress: 7.4),
        Team(id: "polar", name: "Polar Turisto", members: "Участник 1, Участник 2", startNumber: 8, cat: "mix", colorValue: 0xFF8338EC, progress: 6.1),
        Team(id: "loko", name: "ЛОКО", members: "Участник 1, Участник 2", startNumber: 23, cat: "fem", colorValue: 0xFF3A86FF, progress: 4.5),
        Team(id: "gusi", name: "Гуси-лебеди", members: "Участник 1, Участник 2", startNumber: 22, cat: "male", colorValue: 0xFFFB5607, progress: 2.3),
      ];

  static const List<int> teamColors = [
    0xFFE63946, 0xFF2A9D8F, 0xFFF4A261, 0xFF8338EC,
    0xFF3A86FF, 0xFFFB5607, 0xFF06D6A0, 0xFFEF476F,
    0xFF118AB2, 0xFF073B4C,
  ];
}
