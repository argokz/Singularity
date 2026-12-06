import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../main.dart';
import '../manga.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _url;
  String? _status;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _url = TextEditingController(text: GameScope.read(context).profile.serverUrl);
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final game = GameScope.read(context);
    setState(() {
      _checking = true;
      _status = null;
    });
    await game.setServerUrl(_url.text);
    final ok = await game.api.health();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _status = ok
          ? '✅ Рассказчик на связи'
          : '⚠️ Сервер не отвечает. Игра будет брать запасные события.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Manga.ink,
        foregroundColor: Manga.paper,
        title: Text('НАСТРОЙКИ', style: Manga.title(20, color: Manga.acid)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('СЕРВЕР РАССКАЗЧИКА', style: Manga.label),
          const SizedBox(height: 6),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(hintText: '192.168.1.10:8787'),
          ),
          const SizedBox(height: 6),
          const Text(
            'Адрес сервера-рассказчика: его запускают на компьютере в той же Wi-Fi сети. '
            'Без сервера игра берёт запасные события.',
            style: TextStyle(fontSize: 13, color: Manga.muted),
          ),
          const SizedBox(height: 10),
          MangaButton(_checking ? 'ПРОВЕРЯЮ…' : 'ПОДКЛЮЧИТЬ',
              color: Manga.teal, onPressed: _checking ? null : _check),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(_status!, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          const SizedBox(height: 28),
          MangaPanel(
            child: Row(
              children: [
                const Expanded(
                  child: Text('Лёгкий режим анимаций\n(для слабых телефонов)',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                Switch(
                  value: game.profile.lightAnimations,
                  activeTrackColor: Manga.teal,
                  onChanged: game.setLightAnimations,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          MangaPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ЗВУК', style: Manga.label),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Музыка'),
                  value: game.profile.musicEnabled,
                  onChanged: (value) => game.setAudio(music: value),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Эффекты'),
                  value: game.profile.soundEnabled,
                  onChanged: (value) => game.setAudio(sound: value),
                ),
                if (!kIsWeb)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Вибрация'),
                    value: game.profile.hapticsEnabled,
                    onChanged: (value) => game.setAudio(haptics: value),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          MangaButton('РАЗРЕШИТЬ УВЕДОМЛЕНИЯ',
              color: Manga.paper,
              onPressed: () async {
                final ok = await game.notifications.requestPermission();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(ok ? 'Уведомления включены' : 'Уведомления не разрешены')));
              }),
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
            const SizedBox(height: 12),
            MangaButton(
              'ТОЧНОЕ ВРЕМЯ НАПОМИНАНИЙ',
              color: Manga.paper,
              onPressed: () async {
                final exact = await game.notifications.requestPreciseTiming();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(exact
                      ? 'Точное время разрешено системой'
                      : 'Система сама решает, когда показать уведомление'),
                ));
              },
            ),
          ],
          if (kDebugMode && game.world != null) ...[
            const SizedBox(height: 28),
            Text('ОТЛАДКА', style: Manga.label),
            const SizedBox(height: 8),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final m in [10, 30, 120])
                MangaButton('+$m мин', color: Manga.paper, fontSize: 14,
                    onPressed: () => game.debugFastForward(m)),
            ]),
          ],
          const SizedBox(height: 28),
          Text('ID устройства: ${game.profile.deviceId}',
              style: const TextStyle(fontSize: 11, color: Manga.muted)),
        ],
      ),
    );
  }
}
