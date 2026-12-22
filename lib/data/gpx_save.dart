// Сохранение GPX в выбранную папку (системный диалог выбора папки на
// Android) — вместо одних только штрак «Поделиться», где непонятно, куда
// на самом деле уйдёт файл.
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// Показывает выбор папки и кладёт файл туда.
/// Возвращает путь к файлу или null, если пользователь закрыл диалог.
Future<String?> saveGpxToFolder(Uint8List bytes, String filename) async {
  final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Папка для GPX-файла');
  if (dir == null) return null;
  final file = File('$dir${Platform.pathSeparator}$filename');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
