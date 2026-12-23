import 'package:flutter/material.dart';

import '../config.dart';
import '../state/update_service.dart';

/// Тонкая полоса «Доступно обновление» под шапкой приложения.
///
/// Появляется сама, когда найдена новая сборка, и не мешает работе:
/// можно нажать «Обновить» или «Позже» (тогда версия не напоминает).
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key, required this.updates});

  final UpdateService updates;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: updates,
      builder: (context, _) {
        final visible = updates.state == UpdateState.available ||
            updates.state == UpdateState.downloading ||
            updates.state == UpdateState.readyToInstall;
        if (!visible) return const SizedBox.shrink();

        final downloading = updates.state == UpdateState.downloading;
        final ready = updates.state == UpdateState.readyToInstall;
        final version = updates.availableBuild?['version'] ?? '';
        return Material(
          color: const Color(0xFFE8F1F8),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
            child: Row(
              children: [
                Icon(
                  downloading
                      ? Icons.downloading
                      : ready
                          ? Icons.check_circle_outline
                          : Icons.system_update_alt,
                  size: 18,
                  color: const Color(0xFF0B2A4A),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        downloading
                            ? 'Скачиваю обновление ${updates.progress ?? ''}${updates.progress == null ? '' : ' %'}'
                            : ready
                                ? 'Обновление скачано — подтвердите установку'
                                : 'Доступна новая версия $version',
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (downloading)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: LinearProgressIndicator(
                            value: updates.progress == null
                                ? null
                                : updates.progress! / 100,
                            minHeight: 3,
                          ),
                        )
                      else
                        Text(
                          ready
                              ? 'Обновитесь и продолжайте работу'
                              : 'Текущая: ${AppConfig.appVersion}',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.black54),
                        ),
                    ],
                  ),
                ),
                if (!ready && !downloading)
                  TextButton(
                    onPressed: () => updates.skipThisVersion(),
                    style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 40)),
                    child: const Text('Позже', style: TextStyle(fontSize: 12)),
                  ),
                if (!downloading)
                  FilledButton(
                    onPressed: () => updates.downloadAndInstall(),
                    style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        minimumSize: const Size(0, 40)),
                    child: Text(ready ? 'Открыть' : 'Обновить',
                        style: const TextStyle(fontSize: 12)),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Блок «Обновление приложения» для экрана настроек.
class UpdateCard extends StatelessWidget {
  const UpdateCard({super.key, required this.updates});

  final UpdateService updates;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: updates,
      builder: (context, _) {
        final available = updates.state == UpdateState.available ||
            updates.state == UpdateState.downloading ||
            updates.state == UpdateState.readyToInstall;
        return Card(
          color: available ? Colors.blue.shade50 : null,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Заголовок и версия в одной строке не влезали на телефоне
                // (вылезали за карточку на 160 px). Текст сжимаемый.
                Row(children: [
                  const Icon(Icons.system_update_alt, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Обновление приложения',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15)),
                  ),
                  const SizedBox(width: 8),
                  Text(AppConfig.appVersion,
                      style: const TextStyle(fontSize: 12, color: Colors.black54)),
                ]),
                const SizedBox(height: 6),
                Text(updates.statusText,
                    style: const TextStyle(fontSize: 12.5)),
                if (updates.state == UpdateState.downloading) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: updates.progress == null
                        ? null
                        : updates.progress! / 100,
                    minHeight: 4,
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton.icon(
                    onPressed: updates.state == UpdateState.checking ||
                            updates.state == UpdateState.downloading
                        ? null
                        : () => updates.checkForUpdate(),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Проверить'),
                  ),
                  if (available &&
                      !AppConfig.needsManualInstall(updates.availableBuild ?? {}))
                    FilledButton.icon(
                      onPressed: () => updates.downloadAndInstall(),
                      icon: const Icon(Icons.download, size: 18),
                      label: const Text('Скачать и установить'),
                    ),
                  // Универсальный путь: работает всегда, даже если автообновление
                  // не смогло прочитать манифест или проверить контрольную сумму.
                  OutlinedButton.icon(
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final ok = await updates.openUpdateFolder();
                      if (!ok) {
                        messenger.showSnackBar(SnackBar(
                            content: Text(
                                'Откройте вручную: ${AppConfig.updateFolderUrl}')));
                      }
                    },
                    icon: const Icon(Icons.folder_open, size: 18),
                    label: const Text('Папка со сборками'),
                  ),
                ]),
                const SizedBox(height: 8),
                const Text(
                  'Установку подтверждает Android своим окном. Новые сборки '
                  'принимаются только с совпавшей контрольной суммой.',
                  style: TextStyle(fontSize: 11, color: Colors.black54),
                ),
                if (updates.state == UpdateState.failed)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Если скачать внутри приложения не получается — откройте '
                      'папку со сборками и установите новый APK вручную. '
                      'Данные и настройки сохранятся.',
                      style: TextStyle(fontSize: 11, color: Colors.orange.shade900),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
