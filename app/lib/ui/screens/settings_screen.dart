import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/sim/ghosts.dart' show ghostRivalName;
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
          const _CloudPanel(),
          const SizedBox(height: 16),
          const _GhostPanel(),
          const SizedBox(height: 16),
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


/// Облачное сохранение: копия игры на сервере и перенос на другой телефон кодом.
class _CloudPanel extends StatefulWidget {
  const _CloudPanel();

  @override
  State<_CloudPanel> createState() => _CloudPanelState();
}

class _CloudPanelState extends State<_CloudPanel> {
  final _code = TextEditingController();
  String? _message;
  String? _transfer;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  String _when(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    if (t == null) return iso;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.day)}.${two(t.month)} в ${two(t.hour)}:${two(t.minute)}';
  }

  Future<void> _upload() async {
    final err = await GameScope.read(context).cloudUpload();
    if (!mounted) return;
    setState(() => _message = err ?? '✅ Игра сохранена в облаке');
  }

  Future<void> _getCode() async {
    final r = await GameScope.read(context).cloudTransferCode();
    if (!mounted) return;
    setState(() {
      _transfer = r.code;
      _message = r.error ??
          'Введите этот код на другом телефоне в течение ${(r.expiresIn / 60).round()} минут. '
              'Код сработает один раз.';
    });
  }

  Future<void> _claim() async {
    final code = _code.text.trim();
    if (code.isEmpty) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Перенести игру сюда?'),
        content: const Text(
          'Наследие, концовки и партии на этом телефоне заменятся сохранением из облака. '
          'Отменить перенос будет нельзя.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          TextButton(
            key: const Key('cloud-claim-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Перенести'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final err = await GameScope.read(context).cloudClaim(code);
    if (!mounted) return;
    setState(() {
      _message = err ?? '✅ Игра перенесена. Облако теперь общее для обоих телефонов.';
      if (err == null) _code.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final busy = game.cloudBusy;
    final saved = game.profile.cloudSavedAt;
    return MangaPanel(
      key: const Key('cloud-panel'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('ОБЛАЧНОЕ СОХРАНЕНИЕ', style: Manga.label),
          const SizedBox(height: 4),
          Text(
            game.cloudEnabled && saved.isNotEmpty
                ? 'Последняя копия: ${_when(saved)}. Игра сама обновляет её после партии и при выходе.'
                : 'Копия наследия и партий на сервере рассказчика. Без пароля и почты: '
                    'на другой телефон игра переносится одноразовым кодом.',
            key: const Key('cloud-status'),
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 10),
          MangaButton(
            busy ? 'СОХРАНЯЮ…' : 'СОХРАНИТЬ В ОБЛАКО',
            key: const Key('cloud-upload'),
            color: Manga.teal,
            expand: true,
            onPressed: busy ? null : _upload,
          ),
          const SizedBox(height: 8),
          MangaButton(
            'КОД ДЛЯ ДРУГОГО ТЕЛЕФОНА',
            key: const Key('cloud-code'),
            color: Manga.paper,
            expand: true,
            onPressed: busy ? null : _getCode,
          ),
          if (_transfer case final code?) ...[
            const SizedBox(height: 8),
            SelectableText(code, key: const Key('cloud-code-value'), style: Manga.title(30)),
          ],
          const SizedBox(height: 12),
          TextField(
            key: const Key('cloud-code-input'),
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(hintText: 'Код с другого телефона: ABCD-2345'),
          ),
          const SizedBox(height: 8),
          MangaButton(
            'ПЕРЕНЕСТИ ИГРУ СЮДА',
            key: const Key('cloud-claim'),
            color: Manga.paper,
            expand: true,
            onPressed: busy ? null : _claim,
          ),
          if (_message case final m?) ...[
            const SizedBox(height: 8),
            Text(m, key: const Key('cloud-message'), style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ],
      ),
    );
  }
}


/// Призраки: ваш код для друзей и призрак друга в следующей кампании.
class _GhostPanel extends StatefulWidget {
  const _GhostPanel();

  @override
  State<_GhostPanel> createState() => _GhostPanelState();
}

class _GhostPanelState extends State<_GhostPanel> {
  final _code = TextEditingController();
  String? _message;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _invite() async {
    setState(() => _busy = true);
    final err = await GameScope.read(context).inviteGhost(_code.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = err;
      if (err == null) _code.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final mine = game.profile.ghostCode;
    final invited = game.invitedGhost;
    return MangaPanel(
      key: const Key('ghost-panel'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('ПРИЗРАКИ', style: Manga.label),
          const SizedBox(height: 4),
          if (mine.isNotEmpty) ...[
            const Text('Код вашего призрака — дайте его другу:', style: TextStyle(fontSize: 13)),
            SelectableText(mine, key: const Key('ghost-own-code'), style: Manga.title(26)),
            const Text(
              'Ядро из вашей последней партии придёт соперником в его мир. Победит его — вам придёт открытка.',
              style: TextStyle(fontSize: 12, color: Manga.muted),
            ),
          ] else
            Text(
              game.cloudEnabled
                  ? 'Код появится, когда закончится партия: ядро из неё станет вашим призраком.'
                  : 'Включите облачное сохранение — после партии ядро станет призраком для друзей.',
              style: const TextStyle(fontSize: 13),
            ),
          const SizedBox(height: 12),
          if (invited != null) ...[
            Text(
              'В следующую кампанию придёт: ${ghostRivalName(invited)} — ядро ${invited.trait}.',
              key: const Key('ghost-invited'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextButton(onPressed: game.cancelGhostInvite, child: const Text('Отменить приглашение')),
          ] else ...[
            TextField(
              key: const Key('ghost-code-input'),
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(hintText: 'Код призрака друга: ABC234'),
            ),
            const SizedBox(height: 8),
            MangaButton(
              'ПРИГЛАСИТЬ ПРИЗРАКА',
              key: const Key('ghost-invite'),
              color: Manga.paper,
              expand: true,
              onPressed: _busy ? null : _invite,
            ),
          ],
          if (_message case final m?) ...[
            const SizedBox(height: 8),
            Text(m, style: const TextStyle(fontWeight: FontWeight.w700, color: Manga.danger)),
          ],
        ],
      ),
    );
  }
}
