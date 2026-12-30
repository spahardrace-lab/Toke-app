// Вход организатора по PIN — одна точка для всех экранов.
//
// Зачем: в поле телефон держит судья, а не организатор. Раньше добавить
// команду, поправить КП, распределить участников или очистить журнал можно
// было с любого экрана — одно неверное нажатие стирало работу. Теперь эти
// действия за PIN, и спрашивают его здесь, чтобы поведение было одинаковым.
import 'package:flutter/material.dart';

import '../data/race_profile.dart';
import '../state/app_state.dart';

/// Спросить PIN организатора. true — PIN верный, доступ открыт до перезапуска.
Future<bool> askOrganizerPin(BuildContext context, AppState state) async {
  if (state.organizerUnlocked) return true;
  final ctrl = TextEditingController();
  final pin = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Вход организатора'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        keyboardType: TextInputType.number,
        obscureText: true,
        decoration: InputDecoration(
          labelText: 'PIN организатора',
          helperText: 'По умолчанию ${RaceProfile.defaultOrganizerPin} — '
              'меняется в настройке гонки',
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (value) => Navigator.pop(ctx, value),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
        ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Войти')),
      ],
    ),
  );
  ctrl.dispose();
  if (pin == null) return false;
  if (!state.unlockOrganizer(pin)) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(
            content: Text('PIN не подошёл. Спросите его у организатора.')));
    }
    return false;
  }
  return true;
}

/// Для кнопок «изменить» на полевых экранах: если доступ не открыт —
/// объяснить, где он открывается, и не делать ничего.
Future<bool> requireOrganizer(BuildContext context, AppState state) async {
  if (state.organizerUnlocked) return true;
  final ok = await askOrganizerPin(context, state);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(const SnackBar(
          content: Text('Без PIN организатора данные не меняются. '
              'Вход: Настройки → Организатор.')));
  }
  return ok;
}

/// Пояснение для полевых экранов, где кнопки изменения спрятаны.
void organizerLockedHint(BuildContext context) {
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(const SnackBar(
        content: Text('Только просмотр. Менять команды, КП, участников и '
            'журнал может организатор: Настройки → Организатор.')));
}
