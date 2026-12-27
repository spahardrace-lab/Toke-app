// Настройка гонки и автономный режим.
//
// Жалоба-задача: «название гонки и PIN меняются только новой сборкой».
// Здесь проверяется модель настроек (файл, валидация, PIN) и то, что
// автономный режим действительно выключает базу, а не только пишет плашку.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/data/race_profile.dart';
import 'package:toke_app/state/app_state.dart';

Future<AppState> _state() async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(onlineOverride: true);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  state.role = AppRole.staff;
  return state;
}

void main() {
  group('Настройки гонки', () {
    test('Название печатается как задано, пустое — заменяется', () {
      const profile = RaceProfile(title: '  ТРАНС-ОНЕГО 2027  ');
      expect(profile.safeTitle, 'ТРАНС-ОНЕГО 2027');
      expect(const RaceProfile(title: '   ').safeTitle, RaceProfile.defaultTitle);
      // Длинное название не должно ломать шапку листа A4.
      final long = RaceProfile(title: 'О' * 90);
      expect(long.safeTitle.length, RaceProfile.maxTitleLength);
    });

    test('PIN: только цифры, 4–8 символов', () {
      expect(RaceProfile.validPin('2025'), isTrue);
      expect(RaceProfile.validPin('12345678'), isTrue);
      expect(RaceProfile.validPin('123'), isFalse);
      expect(RaceProfile.validPin('123456789'), isFalse);
      expect(RaceProfile.validPin('20a5'), isFalse);
      expect(RaceProfile.validPin(''), isFalse);
    });

    test('Неверный PIN при сохранении не запирает приложение', () {
      // Человек стёр поле или ввёл буквы — остаётся прежний PIN,
      // а не «никакой»: иначе в настройку гонки больше не войти.
      final profile =
          const RaceProfile(title: 'Гонка', organizerPin: 'ab').normalized();
      expect(profile.organizerPin, RaceProfile.defaultOrganizerPin);
      expect(profile.checkPin(RaceProfile.defaultOrganizerPin), isTrue);
    });

    test('Файл настроек читается, мусор и битый JSON — отказ', () {
      const profile = RaceProfile(
          title: 'ГОНКА 2027', organizerPin: '4321', autonomous: true);
      final restored = RaceProfile.parse(profile.encode());
      expect(restored, isNotNull);
      expect(restored!.title, 'ГОНКА 2027');
      expect(restored.organizerPin, '4321');
      expect(restored.autonomous, isTrue);

      expect(RaceProfile.parse('<html>логин</html>'), isNull);
      expect(RaceProfile.parse('{"title": "x"}')!.title, 'x');
      expect(RaceProfile.parse('[]'), isNull);
    });
  });

  group('Вход организатора', () {
    test('Верный PIN открывает доступ, неверный — нет', () async {
      final state = await _state();
      expect(state.organizerUnlocked, isFalse);
      expect(state.unlockOrganizer('0000'), isFalse);
      expect(state.organizerUnlocked, isFalse,
          reason: 'неверный PIN не должен открывать настройку гонки');
      expect(state.unlockOrganizer(RaceProfile.defaultOrganizerPin), isTrue);
      expect(state.organizerUnlocked, isTrue);
      state.lockOrganizer();
      expect(state.organizerUnlocked, isFalse);
      state.dispose();
    });
  });

  group('Автономный режим', () {
    test('Включается сохранением настроек и выключает сеть', () async {
      final state = await _state();
      expect(state.canUseNetwork, isTrue);

      await state.saveRaceProfile(const RaceProfile(
          title: 'ГОНКА БЕЗ СЕТИ', organizerPin: '5555', autonomous: true));

      expect(state.autonomousMode, isTrue);
      expect(state.canUseNetwork, isFalse,
          reason: 'в автономном режиме сеть не используется вообще');
      expect(state.raceTitle, 'ГОНКА БЕЗ СЕТИ');
      state.dispose();
    });

    test('Бэкап в базу в автономном режиме объясняет отказ', () async {
      final state = await _state();
      await state.saveRaceProfile(
          const RaceProfile(organizerPin: '5555', autonomous: true));
      final err = await state.backupVisitsNow();
      expect(err, isNotNull);
      expect(err, contains('автономный'));
      state.dispose();
    });

    test('Настройки переживают перезапуск', () async {
      SharedPreferences.setMockInitialValues({});
      final first = AppState(onlineOverride: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await first.saveRaceProfile(const RaceProfile(
          title: 'ГОНКА ПОСЛЕ ПЕРЕЗАПУСКА',
          organizerPin: '7777',
          autonomous: true));
      first.dispose();

      final second = AppState(onlineOverride: true);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(second.raceTitle, 'ГОНКА ПОСЛЕ ПЕРЕЗАПУСКА');
      expect(second.autonomousMode, isTrue);
      expect(second.canUseNetwork, isFalse,
          reason: 'после перезапуска автономный режим не должен тянуть базу');
      expect(second.unlockOrganizer('7777'), isTrue);
      second.dispose();
    });
  });
}
