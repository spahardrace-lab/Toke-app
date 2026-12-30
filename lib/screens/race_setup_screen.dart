// Настройка гонки — название и PIN организатора.
//
// Зачем отдельный экран: раньше название гонки и PIN были вкомпилированы в
// AppConfig, то есть поменять их можно было только новой сборкой APK. На
// мероприятии это не работает: организатор один раз вводит название и ставит
// свой PIN — и всё это живёт на телефоне, переживает перезапуск и попадает
// в печать.
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../data/race_profile.dart';
import '../state/app_state.dart';

class RaceSetupScreen extends StatefulWidget {
  const RaceSetupScreen({super.key, required this.state});

  final AppState state;

  @override
  State<RaceSetupScreen> createState() => _RaceSetupScreenState();
}

class _RaceSetupScreenState extends State<RaceSetupScreen> {
  late final TextEditingController _title;
  late final TextEditingController _pin;
  bool _showPin = false;

  @override
  void initState() {
    super.initState();
    final profile = widget.state.raceProfile;
    _title = TextEditingController(text: profile.title);
    _pin = TextEditingController(text: profile.organizerPin);
  }

  @override
  void dispose() {
    _title.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final pin = _pin.text.trim();
    if (!RaceProfile.validPin(pin)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('PIN организатора — 4–8 цифр. Голосом по телефону '
              'цифры диктуют точнее, чем буквы.')));
      return;
    }
    if (_title.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Название гонки не может быть пустым — оно печатается '
              'в шапке ведомостей.')));
      return;
    }
    final profile = RaceProfile(title: _title.text, organizerPin: pin);
    final saved = await widget.state.saveRaceProfile(profile);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Сохранено: «$saved»')));
    Navigator.of(context).pop();
  }

  /// Отдать настройки файлом: так их переносят на второй телефон штаба,
  /// где интернета и общей базы может не быть вовсе.
  Future<void> _export() async {
    final text = const JsonEncoder.withIndent(' ').convert(
      RaceProfile(title: _title.text, organizerPin: _pin.text.trim())
          .normalized()
          .toJson(),
    );
    final name =
        'toke-race-${DateTime.now().toIso8601String().substring(0, 10)}.json';
    try {
      await Share.shareXFiles(
        [
          XFile.fromData(Uint8List.fromList(utf8.encode(text)),
              name: name, mimeType: 'application/json')
        ],
        subject: 'Настройки гонки TOKE',
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Не удалось поделиться: $error')));
    }
  }

  /// Загрузить настройки из файла (второй телефон, восстановление после
  /// переустановки).
  Future<void> _import() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        dialogTitle: 'Файл настроек гонки',
        withData: true,
        type: FileType.any,
      );
      final file = picked?.files.single;
      final bytes = file?.bytes;
      if (bytes == null) return;
      final profile = RaceProfile.parse(utf8.decode(bytes));
      if (profile == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Это не файл настроек гонки TOKE.')));
        return;
      }
      setState(() {
        _title.text = profile.title;
        _pin.text = profile.organizerPin;
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Настройки прочитаны. Проверьте и нажмите «Сохранить».')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось прочитать файл: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Настройка гонки'),
        actions: [
          IconButton(
            tooltip: 'Импорт настроек из файла',
            onPressed: _import,
            icon: const Icon(Icons.file_open),
          ),
          IconButton(
            tooltip: 'Экспорт настроек в файл',
            onPressed: _export,
            icon: const Icon(Icons.ios_share),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const Text('Название гонки',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          TextField(
            controller: _title,
            maxLength: RaceProfile.maxTitleLength,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              helperText: 'Печатается в шапке ведомостей и листа стоянок',
            ),
          ),
          const SizedBox(height: 8),
          const Text('PIN организатора',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          TextField(
            controller: _pin,
            keyboardType: TextInputType.number,
            obscureText: !_showPin,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(8),
            ],
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              helperText: '4–8 цифр. Открывает штаб организатора',
              suffixIcon: IconButton(
                tooltip: _showPin ? 'Скрыть PIN' : 'Показать PIN',
                icon: Icon(_showPin ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _showPin = !_showPin),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            color: Colors.teal.shade50,
            child: const Padding(
              padding: EdgeInsets.all(10),
              child: Text(
                'PIN знают только организаторы. Он нужен, чтобы в поле никто '
                'случайно не удалил команду, КП или участника и не стёр журнал.\n\n'
                'Файл настроек (кнопки в шапке) переносит название и PIN на '
                'другой телефон штаба.',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
                label: const Text('Отмена'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.save),
                label: const Text('Сохранить'),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}
