import 'package:flutter/material.dart';
import '../state/app_state.dart';

/// Карточка КП: просмотр отметок + правка координат/названия/км/остановки.
Future<void> showCpSheet(BuildContext context, AppState state, int cpId) async {
  final c = state.checkpoints.firstWhere((e) => e.id == cpId);
  final visits = <String>[];
  for (final t in state.teams) {
    for (final v in t.visits) {
      if (v.cpId == cpId) {
        visits.add("${t.title}: ${v.arrival ?? '—'} / ${v.departure ?? '—'}");
      }
    }
  }

  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text("${c.id}. ${c.name}",
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(
                "${c.km} км • ${c.serviced ? 'есть судья' : 'без судьи'} • "
                "остановка ${c.stopMin} мин\n"
                "GPS: ${c.lat.toStringAsFixed(5)}, ${c.lng.toStringAsFixed(5)}",
                style: const TextStyle(color: Colors.black54)),
            const SizedBox(height: 12),
            const Text("Отметки:", style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            if (visits.isEmpty) const Text("пока нет"),
            for (final v in visits)
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(v)),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    showCpEditor(context, state, cpId);
                  },
                  icon: const Icon(Icons.edit),
                  label: const Text("Редактировать КП"),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("Закрыть"),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Форма правки / добавления КП. [cpId] == null -> создание нового.
Future<void> showCpEditor(BuildContext context, AppState state, [int? cpId]) async {
  final existing =
      cpId == null ? null : state.checkpoints.firstWhere((e) => e.id == cpId);
  final nameCtrl = TextEditingController(text: existing?.name ?? "");
  final shortCtrl = TextEditingController(text: existing?.shortName ?? "");
  final kmCtrl = TextEditingController(text: "${existing?.km ?? 0}");
  final latCtrl = TextEditingController(
      text: existing == null ? "" : existing.lat.toStringAsFixed(6));
  final lngCtrl = TextEditingController(
      text: existing == null ? "" : existing.lng.toStringAsFixed(6));
  final stopCtrl = TextEditingController(text: "${existing?.stopMin ?? 0}");
  bool serviced = existing?.serviced ?? false;

  await showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSt) => AlertDialog(
        title: Text(existing == null ? "Новый КП" : "Правка КП ${existing.id}"),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                        labelText: "Название", border: OutlineInputBorder())),
                const SizedBox(height: 8),
                TextField(
                    controller: shortCtrl,
                    decoration: const InputDecoration(
                        labelText: "Короткое имя (для таблицы)",
                        border: OutlineInputBorder())),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: TextField(
                        controller: kmCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: "Км от старта",
                            border: OutlineInputBorder())),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                        controller: stopCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: "Остановка, мин",
                            border: OutlineInputBorder())),
                  ),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: TextField(
                        controller: latCtrl,
                        keyboardType:
                            const TextInputType.numberWithOptions(
                                decimal: true, signed: true),
                        decoration: const InputDecoration(
                            labelText: "Широта (N)",
                            hintText: "62.848200",
                            border: OutlineInputBorder())),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                        controller: lngCtrl,
                        keyboardType:
                            const TextInputType.numberWithOptions(
                                decimal: true, signed: true),
                        decoration: const InputDecoration(
                            labelText: "Долгота (E)",
                            hintText: "34.824500",
                            border: OutlineInputBorder())),
                  ),
                ]),
                const SizedBox(height: 2),
                const Text(
                    "впишите координаты с карты или навигатора. Оставьте как есть, чтобы взять точку трекера.",
                    style: TextStyle(fontSize: 11.5, color: Colors.black54)),
                TextButton.icon(
                  onPressed: state.riderLastLat == null ||
                          state.riderLastLng == null
                      ? null
                      : () => setSt(() {
                            latCtrl.text =
                                state.riderLastLat!.toStringAsFixed(6);
                            lngCtrl.text =
                                state.riderLastLng!.toStringAsFixed(6);
                          }),
                  icon: const Icon(Icons.gps_fixed, size: 16),
                  label: const Text("Взять точку трекера",
                      style: TextStyle(fontSize: 12.5)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text("Есть судья на КП"),
                  value: serviced,
                  onChanged: (v) => setSt(() => serviced = v),
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (existing != null)
            TextButton(
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: ctx,
                  builder: (_) => AlertDialog(
                    title: const Text("Удалить КП?"),
                    content: Text("КП ${existing.id} «${existing.name}» "
                        "будет удалён из справочника."),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(_, false),
                          child: const Text("Отмена")),
                      ElevatedButton(
                          onPressed: () => Navigator.pop(_, true),
                          child: const Text("Удалить")),
                    ],
                  ),
                );
                if (ok == true) {
                  await state.deleteCheckpoint(existing.id);
                  if (ctx.mounted) Navigator.pop(ctx);
                }
              },
              child: const Text("Удалить", style: TextStyle(color: Colors.red)),
            ),
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text("Отмена")),
          ElevatedButton(
            onPressed: () async {
              final lat = double.tryParse(latCtrl.text.replaceAll(',', '.'));
              final lng = double.tryParse(lngCtrl.text.replaceAll(',', '.'));
              if (lat == null || lng == null) {
                ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                    content: Text("Проверьте координаты (число через точку)")));
                return;
              }
              final km = int.tryParse(kmCtrl.text) ?? 0;
              final stop = int.tryParse(stopCtrl.text) ?? 0;
              if (existing == null) {
                await state.addCheckpoint(
                  name: nameCtrl.text,
                  shortName: shortCtrl.text,
                  km: km,
                  serviced: serviced,
                  lat: lat,
                  lng: lng,
                  stopMin: stop,
                );
              } else {
                await state.updateCheckpoint(
                  existing.id,
                  name: nameCtrl.text,
                  shortName: shortCtrl.text,
                  km: km,
                  serviced: serviced,
                  lat: lat,
                  lng: lng,
                  stopMin: stop,
                );
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text("Сохранить"),
          ),
        ],
      ),
    ),
  );
}
