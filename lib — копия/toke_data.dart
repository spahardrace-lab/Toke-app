import 'package:latlong2/latlong.dart';
import '../models/models.dart';

/// Реальный маршрут ТОКЕ-2025: Повенец -> Кижи -> Медвежьегорск -> Повенец
/// 357 км, 21 КП. Координаты приблизительные — замените на точные GPS КП перед гонкой.
class TokeData {
  static const List<Checkpoint> checkpoints = [
    Checkpoint(id: 1,  name: "Повенец — СТАРТ", shortName: "Повенец-1", serviced: true,  position: LatLng(63.19, 34.83), km: 0),
    Checkpoint(id: 2,  name: "Пигматка-1", shortName: "Пигматка-1", serviced: false, position: LatLng(62.98, 34.88), km: 17),
    Checkpoint(id: 3,  name: "Возрицы-1", shortName: "Возрицы-1", serviced: false, position: LatLng(62.84, 34.98), km: 34),
    Checkpoint(id: 4,  name: "Чёлмужи Мыс-1", shortName: "Чёлмужи-1", serviced: false, position: LatLng(62.70, 35.08), km: 51),
    Checkpoint(id: 5,  name: "Пяльма-1", shortName: "Пяльма-1", serviced: true,  position: LatLng(62.56, 35.28), km: 68),
    Checkpoint(id: 6,  name: "Пудожгуба-1", shortName: "Пудожгуба-1", serviced: false, position: LatLng(62.44, 35.33), km: 85),
    Checkpoint(id: 7,  name: "Песчаное-1", shortName: "Песчаное-1", serviced: false, position: LatLng(62.32, 35.30), km: 102),
    Checkpoint(id: 8,  name: "Вороний Остров-1", shortName: "Вороний-1", serviced: false, position: LatLng(62.21, 35.26), km: 119),
    Checkpoint(id: 9,  name: "ИЛ-1", shortName: "ИЛ-1", serviced: false, position: LatLng(62.13, 35.23), km: 136),
    Checkpoint(id: 10, name: "КИЖИ", shortName: "КИЖИ", serviced: true,  position: LatLng(62.08, 35.22), km: 153),
    Checkpoint(id: 11, name: "ИЛ-2", shortName: "ИЛ-2", serviced: false, position: LatLng(62.13, 35.23), km: 170),
    Checkpoint(id: 12, name: "Вороний Остров-2", shortName: "Вороний-2", serviced: false, position: LatLng(62.21, 35.26), km: 187),
    Checkpoint(id: 13, name: "Песчаное-2", shortName: "Песчаное-2", serviced: false, position: LatLng(62.32, 35.30), km: 204),
    Checkpoint(id: 14, name: "Пудожгуба-2", shortName: "Пудожгуба-2", serviced: false, position: LatLng(62.44, 35.33), km: 221),
    Checkpoint(id: 15, name: "Пяльма-2", shortName: "Пяльма-2", serviced: true,  position: LatLng(62.56, 35.28), km: 238),
    Checkpoint(id: 16, name: "Чёлмужи Мыс-2", shortName: "Чёлмужи-2", serviced: false, position: LatLng(62.70, 35.08), km: 255),
    Checkpoint(id: 17, name: "Возрицы-2", shortName: "Возрицы-2", serviced: false, position: LatLng(62.84, 34.98), km: 272),
    Checkpoint(id: 18, name: "Пигматка-2", shortName: "Пигматка-2", serviced: false, position: LatLng(62.98, 34.88), km: 289),
    Checkpoint(id: 19, name: "Сигово", shortName: "Сигово", serviced: true,  position: LatLng(62.95, 34.60), km: 323),
    Checkpoint(id: 20, name: "МЕДВЕЖЬЕГОРСК", shortName: "Медведь.", serviced: true,  position: LatLng(62.92, 34.56), km: 340),
    Checkpoint(id: 21, name: "Повенец — ФИНИШ", shortName: "Повенец-2", serviced: true,  position: LatLng(63.19, 34.83), km: 357),
  ];

  static List<Team> seedTeams() => [
        Team(
          id: "severyane", name: "Северяне", members: "Радаев Э. / Игнатов М.",
          colorValue: 0xFFEF4444, progress: 9.4, status: "На дистанции",
          visits: [
            Visit(cpId: 1, arrival: "03.03 10:00", departure: "03.03 10:00"),
            Visit(cpId: 2, arrival: "03.03 11:05", departure: "03.03 11:05"),
            Visit(cpId: 5, arrival: "03.03 14:10", departure: "03.03 14:40"),
            Visit(cpId: 10, arrival: "03.03 19:20", departure: "04.03 07:05"),
          ],
          nights: [NightStop(position: const LatLng(62.28, 35.28), arrival: "03.03 17:40", departure: "04.03 07:00", label: "Ночёвка 1")],
        ),
        Team(
          id: "veterok", name: "Ветер.ок", members: "Пинешко А. / Лукьянов В.",
          colorValue: 0xFFF97316, progress: 6.6, status: "На дистанции",
          visits: [
            Visit(cpId: 1, arrival: "03.03 10:00", departure: "03.03 10:00"),
            Visit(cpId: 2, arrival: "03.03 11:11", departure: "03.03 11:11"),
            Visit(cpId: 3, arrival: "03.03 11:39", departure: "03.03 12:09"),
            Visit(cpId: 4, arrival: "03.03 13:16", departure: "03.03 13:16"),
            Visit(cpId: 5, arrival: "03.03 14:32", departure: "03.03 15:02"),
          ],
          nights: [NightStop(position: const LatLng(62.50, 35.30), arrival: "03.03 15:30", departure: "04.03 07:10", label: "Ночёвка 1")],
        ),
        Team(
          id: "ginger", name: "Ginger Jet", members: "Рыжанкова М. / Филимонов Б.",
          colorValue: 0xFFEAB308, progress: 5.8, status: "На дистанции",
          visits: [
            Visit(cpId: 1, arrival: "03.03 10:00", departure: "03.03 10:00"),
            Visit(cpId: 2, arrival: "03.03 11:20", departure: "03.03 11:20"),
            Visit(cpId: 5, arrival: "03.03 15:05", departure: "03.03 15:35"),
          ],
          nights: [NightStop(position: const LatLng(62.48, 35.29), arrival: "03.03 16:10", departure: "04.03 07:15", label: "Ночёвка 1")],
        ),
        Team(
          id: "polar", name: "Polar Turisto", members: "Команда 8",
          colorValue: 0xFF22C55E, progress: 4.5, status: "На дистанции",
          visits: [
            Visit(cpId: 1, arrival: "03.03 10:00", departure: "03.03 10:00"),
            Visit(cpId: 2, arrival: "03.03 11:35", departure: "03.03 11:35"),
            Visit(cpId: 3, arrival: "03.03 12:20", departure: "03.03 12:50"),
            Visit(cpId: 4, arrival: "03.03 14:00", departure: "03.03 14:00"),
          ],
          nights: [],
        ),
        Team(
          id: "loko", name: "ЛОКО", members: "Команда 23",
          colorValue: 0xFF3B82F6, progress: 2.7, status: "На дистанции",
          visits: [
            Visit(cpId: 1, arrival: "03.03 10:00", departure: "03.03 10:00"),
            Visit(cpId: 2, arrival: "03.03 12:05", departure: "03.03 12:05"),
          ],
          nights: [],
        ),
        Team(
          id: "gusi", name: "Гуси-лебеди", members: "Команда 22",
          colorValue: 0xFFA855F7, progress: 1.6, status: "На дистанции",
          visits: [Visit(cpId: 1, arrival: "03.03 10:00", departure: "03.03 10:00")],
          nights: [],
        ),
      ];
}
