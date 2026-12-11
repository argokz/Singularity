import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/sim/ghosts.dart' show ghostRivalName;
import '../../core/l10n.dart';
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
          ? tr('✅ Рассказчик на связи', '✅ The narrator is online')
          : tr('⚠️ Сервер не отвечает. Игра будет брать запасные события.', '⚠️ The server does not answer. The game will use built-in events.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Manga.ink,
        foregroundColor: Manga.paper,
        title: Text(tr('НАСТРОЙКИ', 'SETTINGS'), style: Manga.title(20, color: Manga.acid)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // язык меняется сразу и для рассказчика (заголовок x-lang)
          Text('ЯЗЫК · LANGUAGE', style: Manga.label),
          const SizedBox(height: 6),
          Row(
            children: [
              for (final (lang, label) in [(Lang.ru, 'Русский'), (Lang.en, 'English')]) ...[
                Expanded(
                  child: MangaButton(
                    label,
                    key: Key('lang-${lang.name}'),
                    color: L.lang == lang ? Manga.acid : Manga.paper,
                    expand: true,
                    onPressed: () => game.setLang(lang),
                  ),
                ),
                if (lang == Lang.ru) const SizedBox(width: 10),
              ],
            ],
          ),
          const SizedBox(height: 20),
          Text(tr('СЕРВЕР РАССКАЗЧИКА', 'NARRATOR SERVER'), style: Manga.label),
          const SizedBox(height: 6),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(hintText: '192.168.1.10:8787'),
          ),
          const SizedBox(height: 6),
          Text(
            tr('Адрес сервера-рассказчика: его запускают на компьютере в той же Wi-Fi сети. Без сервера игра берёт запасные события.', 'Address of the narrator server: run it on a computer on the same Wi-Fi network. Without a server the game uses built-in events.'),
            style: TextStyle(fontSize: 13, color: Manga.muted),
          ),
          const SizedBox(height: 10),
          MangaButton(_checking ? tr('ПРОВЕРЯЮ…', 'CHECKING…') : tr('ПОДКЛЮЧИТЬ', 'CONNECT'),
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
                Expanded(
                  child: Text(tr('Лёгкий режим анимаций\n(для слабых телефонов)', 'Light animations\n(for slower phones)'),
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
            child: SwitchListTile(
              key: const Key('share-stats'),
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Анонимная статистика партий', 'Anonymous run statistics'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                  tr('После партии на сервер уходит короткая сводка: сложность, где она кончилась, сколько дней и сколько карточек пропущено. '
                      'Без имени, устройства и времени — так мы правим баланс.',
                      'After a run the server gets a short summary: difficulty, where it ended, how many days and how many cards were missed. '
                      'No name, device or time — it helps us tune the balance.'),
                  style: const TextStyle(fontSize: 12)),
              value: game.profile.shareStats,
              activeTrackColor: Manga.teal,
              onChanged: game.setShareStats,
            ),
          ),
          const SizedBox(height: 16),
          MangaPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('ЗВУК', 'SOUND'), style: Manga.label),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Музыка', 'Music')),
                  value: game.profile.musicEnabled,
                  onChanged: (value) => game.setAudio(music: value),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Эффекты', 'Effects')),
                  value: game.profile.soundEnabled,
                  onChanged: (value) => game.setAudio(sound: value),
                ),
                if (!kIsWeb)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Вибрация', 'Vibration')),
                    value: game.profile.hapticsEnabled,
                    onChanged: (value) => game.setAudio(haptics: value),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          MangaButton(tr('РАЗРЕШИТЬ УВЕДОМЛЕНИЯ', 'ALLOW NOTIFICATIONS'),
              color: Manga.paper,
              onPressed: () async {
                final ok = await game.notifications.requestPermission();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(ok ? tr('Уведомления включены', 'Notifications are on') : tr('Уведомления не разрешены', 'Notifications are not allowed'))));
              }),
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
            const SizedBox(height: 12),
            MangaButton(
              tr('ТОЧНОЕ ВРЕМЯ НАПОМИНАНИЙ', 'EXACT REMINDER TIME'),
              color: Manga.paper,
              onPressed: () async {
                final exact = await game.notifications.requestPreciseTiming();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(exact
                      ? tr('Точное время разрешено системой', 'The system allows exact timing')
                      : tr('Система сама решает, когда показать уведомление', 'The system decides when to show a notification')),
                ));
              },
            ),
          ],
          if (kDebugMode && game.world != null) ...[
            const SizedBox(height: 28),
            Text(tr('ОТЛАДКА', 'DEBUG'), style: Manga.label),
            const SizedBox(height: 8),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final m in [10, 30, 120])
                MangaButton(tr('+$m мин', '+$m min'), color: Manga.paper, fontSize: 14,
                    onPressed: () => game.debugFastForward(m)),
            ]),
          ],
          const SizedBox(height: 28),
          Text(tr('ID устройства: ${game.profile.deviceId}', 'Device ID: ${game.profile.deviceId}'),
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
  String? _recovery;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  String _when(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    if (t == null) return iso;
    String two(int v) => v.toString().padLeft(2, '0');
    return tr('${two(t.day)}.${two(t.month)} в ${two(t.hour)}:${two(t.minute)}', '${two(t.day)}.${two(t.month)} at ${two(t.hour)}:${two(t.minute)}');
  }

  Future<void> _upload() async {
    final err = await GameScope.read(context).cloudUpload();
    if (!mounted) return;
    setState(() => _message = err ?? tr('✅ Игра сохранена в облаке', '✅ Your game is saved to the cloud'));
  }

  Future<void> _getCode() async {
    final r = await GameScope.read(context).cloudTransferCode();
    if (!mounted) return;
    setState(() {
      _transfer = r.code;
      _message = r.error ??
          tr('Введите этот код на другом телефоне в течение ${(r.expiresIn / 60).round()} минут. Код сработает один раз.', 'Enter this code on the other phone within ${(r.expiresIn / 60).round()} minutes. The code works once.');
    });
  }

  Future<void> _getRecovery() async {
    final game = GameScope.read(context);
    if (game.profile.cloudRecoveryAt.isNotEmpty) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Выдать новый код?', 'Issue a new code?')),
          content: Text(tr(
            'Код восстановления, выданный ${_when(game.profile.cloudRecoveryAt)}, перестанет работать.',
            'The recovery code issued ${_when(game.profile.cloudRecoveryAt)} will stop working.',
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Отмена', 'Cancel'))),
            TextButton(
              key: const Key('cloud-recovery-confirm'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Выдать', 'Issue')),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    final r = await game.cloudRecoveryCode();
    if (!mounted) return;
    setState(() {
      _recovery = r.code;
      _message = r.error ??
          tr(
            'Запишите код и храните его отдельно от телефона. С ним игра вернётся, даже если телефон потеряется. Код не истекает. Никому его не показывайте: по нему можно забрать вашу игру.',
            'Write the code down and keep it away from your phone. With it your game comes back even if the phone is lost. The code does not expire. Show it to no one: it lets anyone take your game.',
          );
    });
  }

  Future<void> _claim() async {
    final code = _code.text.trim();
    if (code.isEmpty) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Перенести игру сюда?', 'Move the game here?')),
        content: Text(
          tr('Наследие, концовки и партии на этом телефоне заменятся сохранением из облака. Отменить перенос будет нельзя.', 'Legacy, endings and runs on this phone will be replaced with the cloud save. The move cannot be undone.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Отмена', 'Cancel'))),
          TextButton(
            key: const Key('cloud-claim-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Перенести', 'Move')),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final err = await GameScope.read(context).cloudClaim(code);
    if (!mounted) return;
    setState(() {
      _message = err ?? tr('✅ Игра перенесена. Облако теперь общее для обоих телефонов.', '✅ Game moved. Both phones now share one cloud save.');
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
          Text(tr('ОБЛАЧНОЕ СОХРАНЕНИЕ', 'CLOUD SAVE'), style: Manga.label),
          const SizedBox(height: 4),
          Text(
            game.cloudEnabled && saved.isNotEmpty
                ? tr('Последняя копия: ${_when(saved)}. Игра сама обновляет её после партии и при выходе.', 'Last copy: ${_when(saved)}. The game updates it after each run and when you leave.')
                : tr('Копия наследия и партий на сервере рассказчика. Без пароля и почты: на другой телефон игра переносится одноразовым кодом, а код восстановления вернёт её, даже если телефон потеряется.', 'A copy of your legacy and runs on the narrator server. No password or email: move the game to another phone with a one-time code, and a recovery code brings it back even if the phone is lost.'),
            key: const Key('cloud-status'),
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 10),
          MangaButton(
            busy ? tr('СОХРАНЯЮ…', 'SAVING…') : tr('СОХРАНИТЬ В ОБЛАКО', 'SAVE TO CLOUD'),
            key: const Key('cloud-upload'),
            color: Manga.teal,
            expand: true,
            onPressed: busy ? null : _upload,
          ),
          const SizedBox(height: 8),
          MangaButton(
            tr('КОД ДЛЯ ДРУГОГО ТЕЛЕФОНА', 'CODE FOR ANOTHER PHONE'),
            key: const Key('cloud-code'),
            color: Manga.paper,
            expand: true,
            onPressed: busy ? null : _getCode,
          ),
          if (_transfer case final code?) ...[
            const SizedBox(height: 8),
            SelectableText(code, key: const Key('cloud-code-value'), style: Manga.title(30)),
          ],
          const SizedBox(height: 8),
          MangaButton(
            tr('КОД ВОССТАНОВЛЕНИЯ', 'RECOVERY CODE'),
            key: const Key('cloud-recovery'),
            color: Manga.paper,
            expand: true,
            onPressed: busy ? null : _getRecovery,
          ),
          if (_recovery case final code?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SelectableText(code, key: const Key('cloud-recovery-value'), style: Manga.title(22)),
            )
          else if (game.profile.cloudRecoveryAt.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                tr('Код восстановления выдан ${_when(game.profile.cloudRecoveryAt)}. Потеряли — выдайте новый: старый перестанет работать.',
                    'Recovery code issued ${_when(game.profile.cloudRecoveryAt)}. Lost it? Issue a new one: the old one stops working.'),
                key: const Key('cloud-recovery-status'),
                style: const TextStyle(fontSize: 12, color: Manga.muted),
              ),
            ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('cloud-code-input'),
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(hintText: tr('Код переноса или восстановления', 'Transfer or recovery code')),
          ),
          const SizedBox(height: 8),
          MangaButton(
            tr('ПЕРЕНЕСТИ ИГРУ СЮДА', 'MOVE THE GAME HERE'),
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
          Text(tr('ПРИЗРАКИ', 'GHOSTS'), style: Manga.label),
          const SizedBox(height: 4),
          if (mine.isNotEmpty) ...[
            Text(tr('Код вашего призрака — дайте его другу:', 'Your ghost code — give it to a friend:'), style: TextStyle(fontSize: 13)),
            SelectableText(mine, key: const Key('ghost-own-code'), style: Manga.title(26)),
            Text(
              tr('Ядро из вашей последней партии придёт соперником в его мир. Победит его — вам придёт открытка.', 'The core from your last run will come as a rival into their world. If they beat it, you get a postcard.'),
              style: TextStyle(fontSize: 12, color: Manga.muted),
            ),
          ] else
            Text(
              game.cloudEnabled
                  ? tr('Код появится, когда закончится партия: ядро из неё станет вашим призраком.', 'The code appears when a run ends: its core becomes your ghost.')
                  : tr('Включите облачное сохранение — после партии ядро станет призраком для друзей.', 'Turn on cloud save — after a run your core becomes a ghost for friends.'),
              style: const TextStyle(fontSize: 13),
            ),
          const SizedBox(height: 12),
          if (invited != null) ...[
            Text(
              tr('В следующую кампанию придёт: ${ghostRivalName(invited)} — ядро ${invited.trait}.', 'Coming in your next campaign: ${ghostRivalName(invited)} — a ${invited.trait} core.'),
              key: const Key('ghost-invited'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextButton(onPressed: game.cancelGhostInvite, child: Text(tr('Отменить приглашение', 'Cancel invitation'))),
          ] else ...[
            TextField(
              key: const Key('ghost-code-input'),
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(hintText: tr('Код призрака друга: ABC234', 'Friend\'s ghost code: ABC234')),
            ),
            const SizedBox(height: 8),
            MangaButton(
              tr('ПРИГЛАСИТЬ ПРИЗРАКА', 'INVITE GHOST'),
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
