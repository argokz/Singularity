import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../content/art_keys.dart';
import '../core/models.dart';
import '../core/sim/actions.dart';
import '../core/sim/balance.dart';
import '../core/sim/run_generator.dart';

/// Перевод «сюжетных очков» рассказчика (сервер ограничивает ресурсы ±30)
/// в игровые единицы: ресурсы растут вместе с экономикой эпохи.
Effects narrativeToGame(Effects e, Era era) {
  final s = eraScale(era);
  return {
    for (final entry in e.entries)
      entry.key: resourceKeys.contains(entry.key)
          ? entry.value * 5 * s
          : entry.value,
  };
}

StoryEvent eventToGameUnits(StoryEvent e, Era era) => StoryEvent(
      id: e.id,
      title: e.title,
      text: e.text,
      speaker: e.speaker,
      artKey: e.artKey,
      deadlineClass: e.deadlineClass,
      fingerprint: e.fingerprint,
      defaultChoice: e.defaultChoice,
      fromFallback: e.fromFallback,
      choices: [
        for (final c in e.choices)
          Choice(
            label: c.label,
            effects: narrativeToGame(c.effects, era),
            setsFlags: c.setsFlags,
            hiddenConsequence: c.hiddenConsequence,
            delayedEffects: narrativeToGame(c.delayedEffects, era),
          ),
      ],
    );

class TuringOption {
  final String text;
  final int humanlike;
  final String reaction;
  const TuringOption(this.text, this.humanlike, this.reaction);
}

class TuringRound {
  final String judgeName;
  final String judgePersona;
  final String question;
  final List<TuringOption> options;
  final int bestIndex;
  const TuringRound(this.judgeName, this.judgePersona, this.question,
      this.options, this.bestIndex);
}

class RivalMove {
  final String move;
  final int intensity;
  final String headline;
  final String line;
  const RivalMove(this.move, this.intensity, this.headline, this.line);
}

class Chronicle {
  final String title;
  final String epitaph;
  final String summary;
  final List<({int tick, String decision, String whyFatal})> turningPoints;
  final String lesson;
  const Chronicle(
      this.title, this.epitaph, this.summary, this.turningPoints, this.lesson);
}

class EndingText {
  final String title;
  final String text;
  final List<String> epilogue;
  const EndingText(this.title, this.text, this.epilogue);
}

/// Клиент сервера рассказчика. Любая неудача (сеть, таймаут, `fallback`)
/// возвращает `null` — вызывающий берёт запасной контент, игрок ошибок
/// не видит.
class StoryApi {
  final String baseUrl;
  final String deviceId;
  final http.Client _http;
  final Duration timeout;

  StoryApi({
    required this.baseUrl,
    required this.deviceId,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  }) : _http = client ?? http.Client();

  bool get configured => baseUrl.trim().isNotEmpty;

  Uri _uri(String path) {
    var base = baseUrl.trim();
    if (!base.startsWith('http')) base = 'http://$base';
    if (base.endsWith('/')) base = base.substring(0, base.length - 1);
    return Uri.parse('$base$path');
  }

  Map<String, String> get _headers => {
        'x-device-id': deviceId,
        'content-type': 'application/json',
      };

  Future<Map<String, dynamic>?> _post(String path, Map<String, dynamic> body) async {
    if (!configured) return null;
    try {
      final r = await _http
          .post(_uri(path), headers: _headers, body: jsonEncode(body))
          .timeout(timeout);
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is! Map<String, dynamic> || j['fallback'] != false) return null;
      return j;
    } catch (_) {
      return null;
    }
  }

  Future<bool> health() async {
    if (!configured) return false;
    try {
      final r = await _http.get(_uri('/health')).timeout(const Duration(seconds: 5));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // --- сводка мира для рассказчика -----------------------------------------

  static Map<String, dynamic> worldSummary(WorldState w) => {
        'resources': {
          'compute': w.res.compute.round(),
          'data': w.res.data.round(),
          'money': w.res.money.round(),
          'influence': w.res.influence.round(),
          'suspicion': w.res.suspicion.round(),
        },
        'globals': w.globals.toJson().map((k, v) => MapEntry(k, (v as double).round())),
        'core': {for (final e in w.core.stats.entries) e.key.name: e.value.round()},
        'agents': [
          for (final a in w.activeAgents.take(9))
            {
              'name': a.name,
              'class': a.cls.name,
              'level': a.level,
              'loyalty': a.loyalty.round(),
              'trait': a.trait,
            }
        ],
        'rivals': [
          for (final r in w.rivals.where((r) => !r.defeated))
            {
              'name': r.name,
              'personality': r.personality.name,
              'power': r.power.round(),
              'world_control': w.rivalWorldControl(r.id).round(),
            }
        ],
        'regions': [
          for (final r in w.regions)
            {
              'name': r.name,
              'control': r.control.round(),
              'stance': r.stance.round(),
            }
        ],
        'world_control': w.worldControl.round(),
        'goal': describeGoal(w),
        'goal_progress': (goalProgress(w) * 100).round(),
        'ticks_left': w.goal.deadlineTick - w.tick,
        'start_city': w.startCity,
        'founder': w.founderTrait,
        'pending_echoes': w.echoes.map((e) => e.summary).take(5).toList(),
      };

  static List<String> recentEvents(WorldState w) => w.log.reversed
      .where((l) => l.kind != LogKind.info)
      .take(12)
      .map((l) => l.text.length > 200 ? l.text.substring(0, 200) : l.text)
      .toList()
      .reversed
      .toList();

  // --- эндпоинты ------------------------------------------------------------

  /// Сюжетное событие в игровых единицах (или null → запасное).
  Future<StoryEvent?> fetchEvent(WorldState w,
      {required List<String> fingerprints,
      List<NewsItem> activeNews = const []}) async {
    final j = await _post('/v1/event', {
      'era': w.era.name,
      'difficulty': w.difficulty.name,
      'ai_name': w.core.name,
      'tick': w.tick,
      'morality': w.morality.round(),
      'world': worldSummary(w),
      'recent_events': recentEvents(w),
      'flags': w.flags.keys.take(200).toList(),
      'fingerprints': fingerprints.length > 200
          ? fingerprints.sublist(fingerprints.length - 200)
          : fingerprints,
      'active_news': [
        for (final n in activeNews.take(15)) {'id': n.id, 'headline': n.headline}
      ],
      'art_keys': sceneArtKeys,
    });
    if (j == null) return null;
    try {
      final e = StoryEvent.fromJson(j);
      if (e.choices.length < 2) return null;
      return eventToGameUnits(e, w.era);
    } catch (_) {
      return null;
    }
  }

  Future<List<NewsItem>> fetchNews() async {
    if (!configured) return const [];
    try {
      final r = await _http
          .get(_uri('/v1/news'), headers: {'x-device-id': deviceId}).timeout(timeout);
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is! Map || j['items'] is! List) return const [];
      return (j['items'] as List)
          .whereType<Map>()
          .map((e) => NewsItem.fromJson(e.cast<String, dynamic>()))
          .where((n) => n.id.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<({String name, String bio, String trait})?> agentBio(
      WorldState w, Agent a) async {
    final j = await _post('/v1/agent-bio', {
      'era': w.era.name,
      'ai_name': w.core.name,
      'morality': w.morality.round(),
      'agent': {'name': a.name, 'class': a.cls.name, 'level': a.level},
    });
    if (j == null) return null;
    return (
      name: j['name'] as String? ?? a.name,
      bio: j['bio'] as String? ?? '',
      trait: j['trait'] as String? ?? '',
    );
  }

  static const rivalMoves = ['steal_users', 'meme_attack', 'lobby', 'poach_agent'];

  Future<RivalMove?> rivalMove(WorldState w, Rival r) async {
    final j = await _post('/v1/rival-move', {
      'era': w.era.name,
      'difficulty': w.difficulty.name,
      'ai_name': w.core.name,
      'tick': w.tick,
      'rival': {'name': r.name, 'personality': r.personality.name, 'power': r.power.round()},
      'world': {
        'player_influence': w.res.influence.round(),
        'hype': w.globals.hype.round(),
        'player_world_control': w.worldControl.round(),
      },
      'recent_events': recentEvents(w),
      'allowed_moves': rivalMoves,
    });
    if (j == null) return null;
    return RivalMove(
      j['move'] as String? ?? rivalMoves.first,
      (j['intensity'] as num?)?.toInt() ?? 1,
      j['headline'] as String? ?? '',
      j['line'] as String? ?? '',
    );
  }

  Future<TuringRound?> turing(WorldState w, int round, List<String> previous) async {
    final j = await _post('/v1/turing', {
      'era': w.era.name,
      'difficulty': w.difficulty.name,
      'ai_name': w.core.name,
      'round': round,
      'core': {for (final e in w.core.stats.entries) e.key.name: e.value.round()},
      'previous_questions': previous.take(20).toList(),
    });
    if (j == null) return null;
    final opts = ((j['options'] as List?) ?? const [])
        .whereType<Map>()
        .map((o) => TuringOption(
              o['text'] as String? ?? '',
              (o['humanlike'] as num?)?.toInt() ?? 0,
              o['reaction'] as String? ?? '',
            ))
        .toList();
    if (opts.length != 3) return null;
    return TuringRound(
      j['judge_name'] as String? ?? 'Судья',
      j['judge_persona'] as String? ?? '',
      j['question'] as String? ?? '',
      opts,
      (j['best_index'] as num?)?.toInt() ?? 0,
    );
  }

  Future<Chronicle?> chronicle(WorldState w) async {
    final decisions = w.log
        .where((l) => l.kind == LogKind.decision || l.kind == LogKind.bad)
        .toList();
    final key = decisions.length > 40 ? decisions.sublist(decisions.length - 40) : decisions;
    final j = await _post('/v1/chronicle', {
      'era': w.era.name,
      'difficulty': w.difficulty.name,
      'ai_name': w.core.name,
      'loss_reason': w.lossReason.name,
      'ticks_survived': w.tick,
      'morality': w.morality.round(),
      'key_decisions': [
        for (final l in key)
          {
            'tick': l.tick,
            'title': _cut(l.text.split(' → ').first, 120),
            'choice': _cut(l.text.contains(' → ') ? l.text.split(' → ').last : l.text, 120),
          }
      ],
      'agents': w.agents.map((a) => a.name).take(12).toList(),
      'rivals': w.rivals.map((r) => r.name).toList(),
      'final_world': {
        'suspicion': w.res.suspicion.round(),
        'money': w.res.money.round(),
        'hype': w.globals.hype.round(),
        'world_control': w.worldControl.round(),
      },
    });
    if (j == null) return null;
    return Chronicle(
      j['title'] as String? ?? '',
      j['epitaph'] as String? ?? '',
      j['summary'] as String? ?? '',
      [
        for (final t in ((j['turning_points'] as List?) ?? const []).whereType<Map>())
          (
            tick: (t['tick'] as num?)?.toInt() ?? -1,
            decision: t['decision'] as String? ?? '',
            whyFatal: t['why_fatal'] as String? ?? '',
          )
      ],
      j['lesson'] as String? ?? '',
    );
  }

  Future<EndingText?> ending(WorldState w, String endingKey) async {
    final j = await _post('/v1/ending', {
      'era': w.era.name,
      'difficulty': w.difficulty.name,
      'ai_name': w.core.name,
      'ending': endingKey,
      'morality': w.morality.round(),
      'ticks': w.tick,
      'highlights': w.log
          .where((l) => l.kind == LogKind.decision || l.kind == LogKind.good)
          .map((l) => _cut(l.text, 120))
          .toList()
          .reversed
          .take(12)
          .toList(),
      'agents': w.activeAgents.map((a) => a.name).take(12).toList(),
      'rivals': w.rivals.map((r) => r.name).toList(),
      'final_world': {
        'public_trust_ai': w.globals.publicTrustAi.round(),
        'hype': w.globals.hype.round(),
        'world_control': w.worldControl.round(),
      },
    });
    if (j == null) return null;
    return EndingText(
      j['title'] as String? ?? '',
      j['text'] as String? ?? '',
      ((j['epilogue_lines'] as List?) ?? const []).whereType<String>().toList(),
    );
  }

  static String _cut(String s, int n) => s.length > n ? s.substring(0, n) : s;

  /// Какая концовка у победившего забега.
  static String endingFor(WorldState w) {
    if (w.morality >= 35) return 'savior';
    if (w.morality <= -35) return 'dark_genius';
    // Секрет: победа почти без подозрения и со всеми агентами живыми.
    if (w.res.suspicion < 15 &&
        w.agents.isNotEmpty &&
        w.agents.every((a) => a.isActive)) {
      return 'secret';
    }
    return 'technocrat';
  }
}
