import 'package:material_ui/material_ui.dart';

import '../../core/content/lore.dart';
import '../../core/l10n.dart';
import '../../core/content/protocols.dart';
import '../../main.dart';
import '../../services/game_audio.dart';
import '../../core/content/countries.dart';
import '../manga.dart';
import 'event_card.dart' show SceneArt;
import 'menu_screen.dart' show LegacyPanel;

/// «Серверная»: гараж между партиями. Герои обсуждают прошлый мир,
/// а второй сервер понемногу выдаёт свою тайну.
class HubScreen extends StatelessWidget {
  const HubScreen({super.key});

  static const _colors = {
    'Основатель': Manga.acid,
    'Кот Байт': Manga.teal,
    'Founder': Manga.acid,
    'Byte the Cat': Manga.teal,
  };

  /// Цвет реплики: у героев кампании — по роли, имя зависит от страны.
  static const _roleColors = {
    'guide': Color(0xFFFF9F43),
    'investor': Color(0xFF8E7CFF),
    'journalist': Color(0xFFFF5C8A),
  };

  static Color _colorOf(Cast cast, String speaker) =>
      _colors[speaker] ?? _roleColors[castMemberBySpeaker(cast, speaker)?.role] ?? Manga.paper;

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final visit = game.hub;
    if (visit == null) return const SizedBox.shrink();
    final cast = countryById(game.profile.lastCountry).cast;
    final found = [for (final f in loreFragments) if (game.profile.loreFound.contains(f.id)) f];
    final lock = loreLockHint(game.profile.loreFound.toSet(), game.profile.loreHistory);
    final records = protocolRulesUpTo(game.profile.protocolWonLevel);
    final record = visit.protocolRecord;
    return Scaffold(
      backgroundColor: Manga.ink,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(tr('СЕРВЕРНАЯ', 'SERVER ROOM'), style: Manga.title(28, color: Manga.acid)),
            const SizedBox(height: 10),
            MangaPanel(
              padding: EdgeInsets.zero,
              child: SceneArt(artKey: 'scene_garage', height: 150, animate: !game.profile.lightAnimations),
            ),
            const SizedBox(height: 14),
            Text(visit.title, style: Manga.title(20, color: Manga.paper)),
            const SizedBox(height: 10),
            if (visit.lines.isNotEmpty)
              _LineVoice(cast: cast, speaker: visit.lines.first.$1, text: visit.lines.first.$2),
            if (visit.lines.isEmpty)
              Text(tr('Пока тихо. Сыграйте мир — герои соберутся обсудить его.', 'Quiet for now. Play a world — the characters will gather to discuss it.'),
                  style: TextStyle(color: Manga.paper)),
            for (final (speaker, text) in visit.lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 92,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    color: _colorOf(cast, speaker),
                    child: Text(speaker, style: Manga.title(12)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(text, style: const TextStyle(color: Manga.paper, fontSize: 15, height: 1.3))),
                ]),
              ),
            if (visit.loading)
              Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Text(tr('…герои ещё спорят', '…the characters are still arguing'), style: TextStyle(color: Manga.muted, fontStyle: FontStyle.italic)),
              ),
            if (visit.fragment != null) ...[
              const SizedBox(height: 6),
              MangaPanel(
                shadow: Manga.acid,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('📁 НАЙДЕНА ЗАПИСЬ: ${castText(cast, visit.fragment!.title).toUpperCase()}', '📁 RECORD FOUND: ${castText(cast, visit.fragment!.title).toUpperCase()}'), style: Manga.title(15)),
                  const SizedBox(height: 6),
                  Text(castText(cast, visit.fragment!.text), style: const TextStyle(fontSize: 15, height: 1.35)),
                ]),
              ),
            ],
            if (visit.protocolOpened case final opened?) ...[
              const SizedBox(height: 6),
              MangaPanel(
                key: const ValueKey('hub_protocol_opened'),
                color: Manga.ink,
                shadow: Manga.pulse,
                child: Text(
                  opened == 1
                      ? tr('🔓 ОТКРЫТЫ ПРОТОКОЛЫ НУЛЯ. Второй сервер предлагает пройти его старые миры — выберите ступень на «Сингулярности».', '🔓 ZERO PROTOCOLS UNLOCKED. The second server offers to replay its old worlds — choose a tier on "Singularity".')
                      : tr('🔓 ОТКРЫТ ПРОТОКОЛ $opened: «${protocolRule(opened).title}».', '🔓 PROTOCOL $opened UNLOCKED: "${protocolRule(opened).title}".'),
                  style: Manga.title(14, color: Manga.acid),
                ),
              ),
            ],
            if (record != null) ...[
              const SizedBox(height: 6),
              MangaPanel(
                key: const ValueKey('hub_protocol_record'),
                shadow: Manga.pulse,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('💾 ЗАПИСЬ НУЛЯ ${record.level}: ${record.recordTitle.toUpperCase()}', '💾 ZERO RECORD ${record.level}: ${record.recordTitle.toUpperCase()}'), style: Manga.title(15)),
                  const SizedBox(height: 6),
                  Text(record.record, style: const TextStyle(fontSize: 15, height: 1.35)),
                ]),
              ),
            ],
            const SizedBox(height: 16),
            LegacyPanel(profile: game.profile),
            const SizedBox(height: 14),
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                iconColor: Manga.paper,
                collapsedIconColor: Manga.paper,
                title: Text(tr('АРХИВ ВТОРОГО СЕРВЕРА · ${found.length} из ${loreFragments.length}', 'SECOND SERVER ARCHIVE · ${found.length} of ${loreFragments.length}'),
                    style: Manga.title(15, color: Manga.paper)),
                children: [
                  for (final f in found)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(text: '${castText(cast, f.title)}. ', style: const TextStyle(fontWeight: FontWeight.w800)),
                          TextSpan(text: castText(cast, f.text)),
                        ]),
                        style: const TextStyle(color: Manga.paper, fontSize: 14),
                      ),
                    ),
                  if (lock != null) Text(lock, style: const TextStyle(color: Manga.muted, fontSize: 13)),
                ],
              ),
            ),
            if (game.profile.protocolUnlockedLevel > 0)
              Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  key: const ValueKey('hub_protocol_archive'),
                  tilePadding: EdgeInsets.zero,
                  iconColor: Manga.paper,
                  collapsedIconColor: Manga.paper,
                  title: Text(tr('ЗАПИСИ НУЛЯ · ${records.length} из $maxProtocol', 'ZERO RECORDS · ${records.length} of $maxProtocol'),
                      style: Manga.title(15, color: Manga.paper)),
                  children: [
                    for (final r in records)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text.rich(
                          TextSpan(children: [
                            TextSpan(text: '${r.level}. ${r.recordTitle}. ', style: const TextStyle(fontWeight: FontWeight.w800)),
                            TextSpan(text: r.record),
                          ]),
                          style: const TextStyle(color: Manga.paper, fontSize: 14),
                        ),
                      ),
                    if (records.length < maxProtocol)
                      Text(tr('Следующая запись — после победы на Протоколе ${records.length + 1}.', 'Next record — after a win on Protocol ${records.length + 1}.'),
                          style: const TextStyle(color: Manga.muted, fontSize: 13)),
                  ],
                ),
              ),
            const SizedBox(height: 18),
            MangaButton(tr('НОВЫЙ МИР', 'NEW WORLD'), expand: true, fontSize: 22, icon: Icons.refresh, onPressed: game.leaveHub),
          ],
        ),
      ),
    );
  }
}

/// Невидимый «голос» сцены: когда появляется (или меняется) первая
/// реплика, говорящий коротко «пищит» своим тембром.
class _LineVoice extends StatefulWidget {
  final Cast cast;
  final String speaker;
  final String text;
  const _LineVoice({required this.cast, required this.speaker, required this.text});

  @override
  State<_LineVoice> createState() => _LineVoiceState();
}

class _LineVoiceState extends State<_LineVoice> {
  @override
  void initState() {
    super.initState();
    _say();
  }

  @override
  void didUpdateWidget(_LineVoice old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text || old.speaker != widget.speaker) _say();
  }

  void _say() => GameScope.read(context).audio.blip(
        blipVoiceFor(widget.speaker, cast: widget.cast),
        widget.text,
        delay: const Duration(milliseconds: 250),
      );

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
