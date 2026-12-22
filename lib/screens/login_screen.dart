import 'package:flutter/material.dart';
import '../config.dart';
import '../state/app_state.dart';

/// Экран входа: сначала выбор роли, потом пароль.
/// Зритель входит без пароля — ему доступна только общая картина и рекорды.
class LoginScreen extends StatefulWidget {
  final AppState state;
  const LoginScreen({super.key, required this.state});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  AppRole? picked;
  final passCtrl = TextEditingController();
  String? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    // Закреплённая роль — подсказка: сразу шаг пароля, но уйти в общий
    // список ролей можно одной кнопкой «Другая роль».
    picked = widget.state.pinnedRole;
  }

  @override
  void dispose() {
    passCtrl.dispose();
    super.dispose();
  }

  Future<void> _enter() async {
    final r = picked;
    if (r == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    final err = await widget.state.loginAs(r, passCtrl.text);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        busy = false;
        error = err;
      });
      return;
    }
    await widget.state.markLoggedIn(remember: widget.state.rememberLogin);
    if (!mounted) return;
    setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B2A4A),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text("ТОКЕ-2026",
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1)),
                  const SizedBox(height: 4),
                  const Text("Trans-Onego Kite Enduro • 300 км • 26 КП",
                      style: TextStyle(color: Colors.white70, fontSize: 13)),
                  const SizedBox(height: 4),
                  Text("v${AppConfig.appVersion}",
                      style: const TextStyle(
                          color: Colors.white38, fontSize: 11)),
                  const SizedBox(height: 22),

                  // ── шаг 1: роль ──
                  if (picked == null) ...[
                    const Text("Выберите роль устройства",
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),
                    for (final r in AppRole.values)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Material(
                          color: Colors.white.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => setState(() {
                              picked = r;
                              error = null;
                              passCtrl.clear();
                            }),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(children: [
                                Icon(r.icon,
                                    color: Colors.white, size: 26),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(r.label,
                                          style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16)),
                                      Text(r.hint,
                                          style: const TextStyle(
                                              color: Colors.white60,
                                              fontSize: 12)),
                                    ],
                                  ),
                                ),
                                if (r == AppRole.spectator)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                        color: Colors.green.shade600,
                                        borderRadius:
                                            BorderRadius.circular(6)),
                                    child: const Text("без пароля",
                                        style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold)),
                                  )
                                else
                                  const Icon(Icons.lock_outline,
                                      color: Colors.white38, size: 18),
                              ]),
                            ),
                          ),
                        ),
                      ),
                  ] else ...[
                    // ── шаг 2: пароль ──
                    Row(children: [
                      IconButton(
                        onPressed: () => setState(() {
                          picked = null;
                          error = null;
                        }),
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                      ),
                      Icon(picked!.icon, color: Colors.white, size: 22),
                      const SizedBox(width: 8),
                      Text(picked!.label,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold)),
                    ]),
                    if (widget.state.pinnedRole != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => setState(() {
                              picked = null;
                              error = null;
                              passCtrl.clear();
                            }),
                            icon: const Icon(Icons.person_search,
                                size: 16, color: Colors.white70),
                            label: const Text('Другая роль',
                                style: TextStyle(color: Colors.white70)),
                          ),
                        ),
                      ),
                    const SizedBox(height: 14),
                    if (picked == AppRole.spectator)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          "Зрительский доступ: карта, таблица, график и рекорды. "
                          "Отметки, служебные данные и настройки недоступны.",
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                      )
                    else
                      TextField(
                        controller: passCtrl,
                        autofocus: true,
                        obscureText: true,
                        keyboardType: TextInputType.text,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: picked == AppRole.judge
                              ? "PIN вашего КП"
                              : "Пароль",
                          helperText: picked == AppRole.judge
                              ? "PIN выдаётся судье на его КП"
                              : null,
                          helperStyle: const TextStyle(color: Colors.white38),
                          labelStyle: const TextStyle(color: Colors.white70),
                          filled: true,
                          fillColor: Colors.white.withOpacity(0.08),
                          border: const OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _enter(),
                      ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: widget.state.rememberLogin,
                      activeColor: Colors.white,
                      checkColor: const Color(0xFF0B2A4A),
                      onChanged: busy
                          ? null
                          : (value) => setState(() =>
                              widget.state.rememberLogin = value ?? false),
                      title: const Text('Запомнить вход на этом устройстве',
                          style: TextStyle(color: Colors.white, fontSize: 13)),
                      subtitle: const Text(
                          'Пароль/PIN не сохраняется. Сохраняется только сеанс и роль.',
                          style: TextStyle(color: Colors.white60, fontSize: 11)),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.red.shade900.withOpacity(0.5),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(error!,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 12.5)),
                      ),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 52,
                      child: ElevatedButton(
                        onPressed: busy ? null : _enter,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2E86C1),
                          foregroundColor: Colors.white,
                        ),
                        child: Text(
                            busy ? "Проверка..." : "Войти",
                            style: const TextStyle(
                                fontSize: 17, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  const Text(
                    "Пароли выдаёт организатор. Зритель входит без пароля.",
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white38, fontSize: 11.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
