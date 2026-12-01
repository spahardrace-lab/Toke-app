# ТОКЕ — Trans-Onego Kite Enduro (Flutter + Android APK)

Демо-приложение по логике официального сайта trans-onego.ru:
карта маршрута, панель судьи на КП, таблица приходов/уходов, гистограмма прогресса, ночёвки.

**Маршрут ТОКЕ-2025:** Повенец (старт) → Кижи → Медвежьегорск → Повенец (финиш), 357 км, 21 КП.
Зелёные КП — обслуживаемые (есть судья), голубые — необслуживаемые. Синие метки N — ночёвки.

## Структура

```
lib/
  main.dart                  — вход, нижняя навигация (Карта/Таблица/Гистограмма/Судья)
  models/models.dart         — Checkpoint, Team, Visit, NightStop
  data/toke_data.dart        — реальные КП 2025 + команды (сид)
  state/app_state.dart       — состояние, журнал, симуляция движения, офлайн-логика (заглушка под Supabase)
  screens/map_screen.dart    — карта OpenStreetMap + маршрут + треки + КП
  screens/table_screen.dart  — таблица приходов/уходов по обслуживаемым КП
  screens/bars_screen.dart   — гистограмма прогресса
  screens/judge_screen.dart  — панель судьи: Приход / Уход / Ночёвка
toke-demo.html               — веб-демо той же логики (открой в браузере)
```

## Как запустить (с нуля)

### 1. Установить инструменты
1. **Android Studio** — https://developer.android.com/studio (скачай и установи, при установке поставь Android SDK)
2. **Flutter SDK** — https://flutter.dev/docs/get-started/install
   - Скачай архив, распакуй, добавь `flutter/bin` в PATH
   - Проверка: `flutter doctor` — все галочки зелёные

### 2. Открыть проект
```bash
cd toke-flutter
flutter create . --project-name toke_app --platforms=android
# это сгенерирует папку android/ — код в lib/ уже готов, ничего не затирать
flutter pub get
flutter run
```
Подключи телефон с включённой отладкой по USB или запусти эмулятор в Android Studio.

### 3. Собрать APK
```bash
flutter build apk --release
```
Готовый файл: `build/app/outputs/flutter-apk/app-release.apk`
Его можно перекинуть на телефон и установить. Для публикации в Play нужен подписанный AAB:
```bash
flutter build appbundle --release
```

## Что дальше для боевого варианта

1. **База данных (Supabase/Firebase)** — заменить `AppState` на синхронизацию:
   таблицы `checkpoints`, `teams`, `visits`, `nights`, `tracks`
2. **Живой GPS по IMEI** — подключить DOTS (Технодар) API или свой трекер на телефоне команды, писать точки в `tracks` каждые 30–60 сек
3. **Офлайн для судей** — локальная SQLite + очередь отправки, как в `addVisit`
4. **Точные координаты КП** — сейчас в `toke_data.dart` приблизительные, замените на реальные GPS перед гонкой
5. **Авторизация судьи** — PIN-код на КП, роль судья/зритель/организатор

## Правила ТОКЕ, заложенные в логику
- Команды шлют координаты на ночлег SMS/Telegram до 20:30, старт после ночёвки не ранее 07:00
- Зачёт по второму участнику команды
- На обслуживаемых КП — контрольное время закрытия
- Итоги: группы «Общая» и «Смешанные и женские»
