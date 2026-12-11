import '../core/l10n.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../content/art_keys.dart';
import '../core/content/codex.dart';
import '../core/content/megaprojects.dart';
import '../core/content/modules.dart';
import '../core/content/world_content.dart';
import '../core/content/countries.dart';
import '../core/content/endings.dart';
import '../core/content/rival_diplomacy.dart';
import '../core/models.dart';
import '../core/sim/compute.dart';
import '../core/sim/core_memory.dart';
import '../core/sim/ai_mind.dart';
import '../core/sim/balance.dart';
import '../core/sim/flagship.dart';
import '../core/sim/news_scenes.dart' show NewsSceneBrief;
import '../core/sim/run_generator.dart';
import '../core/content/lore.dart';
import '../core/content/protocols.dart';
import '../core/sim/recap.dart';
import '../core/sim/story_plan.dart';
import '../core/content/contact_arcs.dart';
import '../core/sim/agent_dreams.dart';
import '../core/content/seasons.dart';

class TuringOption {
  final String text;
  final int humanlike;
  final String reaction;
  const TuringOption(this.text, this.humanlike, this.reaction);
}

/// Черновик вопроса «Теста Тьюринга», пока рассказчик его дописывает:
/// без оценок и реакций, варианты — только дописанные.
class TuringPreview {
  final String judgeName;
  final String judgePersona;
  final String question;
  final List<String> options;
  const TuringPreview(this.judgeName, this.judgePersona, this.question, this.options);

  static TuringPreview? fromJson(Map<String, dynamic> j) {
    final q = j['question'];
    if (q is! String || q.isEmpty) return null;
    return TuringPreview(
      j['judge_name'] as String? ?? '',
      j['judge_persona'] as String? ?? '',
      q,
      [
        for (final o in ((j['options'] as List?) ?? const []).whereType<Map>())
          if (o['text'] case final String t when t.isNotEmpty) t,
      ],
    );
  }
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
    this.timeout = const Duration(seconds: 30), // сервер ждёт Claude до 25 с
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
        // английская версия: рассказчик пишет по-английски
        if (L.en) 'x-lang': 'en',
      };

  /// Ответ рассказчика: только успешный и с явным `fallback: false`.
  Future<Map<String, dynamic>?> _post(String path, Map<String, dynamic> body) async {
    final j = await _postJson(path, body);
    return j == null || j['fallback'] != false ? null : j;
  }

  /// Любой успешный JSON-объект (служебные эндпоинты без `fallback`).
  Future<Map<String, dynamic>?> _postJson(String path, Map<String, dynamic> body) async {
    if (!configured) return null;
    try {
      final r = await _http
          .post(_uri(path), headers: _headers, body: jsonEncode(body))
          .timeout(timeout);
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return j is Map<String, dynamic> ? j : null;
    } catch (_) {
      return null;
    }
  }

  /// Ответ рассказчика потоком (NDJSON): пока он пишет, [onPreview] получает
  /// черновики (`{"t":"preview","data":…}`), итог — последней строкой
  /// (`{"t":"final",…}`, как ответ [_post]). Сервер без потока отвечает
  /// обычным JSON — это тоже понимается. Весь ответ укладывается в [timeout].
  Future<Map<String, dynamic>?> _postStream(
    String path,
    Map<String, dynamic> body,
    void Function(Map<String, dynamic> data)? onPreview,
  ) async {
    if (onPreview == null) return _post(path, body);
    if (!configured) return null;
    StreamSubscription<String>? sub;
    final deadline = DateTime.now().add(timeout);
    Duration left() {
      final d = deadline.difference(DateTime.now());
      return d.isNegative ? Duration.zero : d;
    }

    try {
      final req = http.Request('POST', _uri(path))
        ..headers.addAll({..._headers, 'accept': 'application/x-ndjson, application/json'})
        ..body = jsonEncode(body);
      final r = await _http.send(req).timeout(timeout);
      if (r.statusCode != 200) {
        unawaited(r.stream.drain<void>().catchError((Object _) {}));
        return null;
      }
      if (!(r.headers['content-type'] ?? '').contains('ndjson')) {
        final j = jsonDecode(utf8.decode(await r.stream.toBytes().timeout(left())));
        return j is Map<String, dynamic> && j['fallback'] == false ? j : null;
      }
      final done = Completer<Map<String, dynamic>?>();
      void finish(Map<String, dynamic>? v) {
        if (!done.isCompleted) done.complete(v);
      }

      sub = r.stream.transform(utf8.decoder).transform(const LineSplitter()).listen(
        (line) {
          if (line.trim().isEmpty || done.isCompleted) return;
          try {
            final j = jsonDecode(line);
            if (j is! Map<String, dynamic>) return;
            if (j['t'] == 'preview') {
              if (j['data'] case final Map<String, dynamic> d) onPreview(d);
            } else if (j['t'] == 'final') {
              finish(j['fallback'] == false ? (j..remove('t')) : null);
            }
          } catch (_) {
            // битая строка или ошибка в слушателе черновика — ждём итога дальше
          }
        },
        onError: (Object _) => finish(null),
        onDone: () => finish(null),
        cancelOnError: true,
      );
      return await done.future.timeout(left(), onTimeout: () => null);
    } catch (_) {
      return null;
    } finally {
      await sub?.cancel();
    }
  }

  /// Озвучка реплики ядра (`/v1/voice`): mp3 или null (нет ключа, лимит, сеть).
  Future<Uint8List?> voice(String text, String voiceId) async {
    if (!configured || voiceId.isEmpty) return null;
    try {
      final r = await _http
          .post(_uri('/v1/voice'), headers: _headers, body: jsonEncode({'text': text, 'voice': voiceId}))
          .timeout(timeout);
      if (r.statusCode != 200 || !(r.headers['content-type'] ?? '').startsWith('audio/')) return null;
      return r.bodyBytes;
    } catch (_) {
      return null;
    }
  }

  /// Закрыть HTTP-клиент (смена адреса сервера, выход из игры).
  void close() => _http.close();

  // --- облачное сохранение (токен и код — только в теле POST) -------------

  /// POST без проверки `fallback`: код ответа нужен экрану (401, 404, 429).
  Future<({int status, Map<String, dynamic>? json})> _postStatus(String path, Map<String, dynamic> body) async {
    if (!configured) return (status: 0, json: null);
    try {
      final r = await _http.post(_uri(path), headers: _headers, body: jsonEncode(body)).timeout(timeout);
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return (status: r.statusCode, json: j is Map<String, dynamic> ? j : null);
    } catch (_) {
      return (status: 0, json: null);
    }
  }

  /// Сохранить в облако. Без [token] сервер создаёт запись и выдаёт токен.
  Future<({int status, String? token, String savedAt})> cloudSave(String? token, Map<String, dynamic> save) async {
    final r = await _postStatus('/v1/cloud/save', {if (token != null && token.isNotEmpty) 'token': token, 'save': save});
    return (status: r.status, token: r.json?['token'] as String?, savedAt: r.json?['saved_at'] as String? ?? '');
  }

  /// Код переноса на другое устройство.
  Future<({int status, String code, int expiresIn})> cloudCode(String token) async {
    final r = await _postStatus('/v1/cloud/code', {'token': token});
    return (
      status: r.status,
      code: r.json?['code'] as String? ?? '',
      expiresIn: (r.json?['expires_in'] as num?)?.toInt() ?? 0,
    );
  }

  /// Постоянный код восстановления (новый отменяет прежний).
  Future<({int status, String code})> cloudRecovery(String token) async {
    final r = await _postStatus('/v1/cloud/recovery', {'token': token});
    return (status: r.status, code: r.json?['code'] as String? ?? '');
  }

  /// Получить сохранение по коду переноса или восстановления (и собственный токен).
  Future<({int status, String token, Map<String, dynamic>? save, String savedAt})> cloudClaim(String code) async {
    final r = await _postStatus('/v1/cloud/claim', {'code': code});
    final save = r.json?['save'];
    return (
      status: r.status,
      token: r.json?['token'] as String? ?? '',
      save: save is Map<String, dynamic> ? save : null,
      savedAt: r.json?['saved_at'] as String? ?? '',
    );
  }

  // --- призраки ---------------------------------------------------------------

  /// Опубликовать призрака из законченной партии; ответ — постоянный код.
  Future<String?> ghostPublish(String token, Map<String, dynamic> ghost) async {
    final r = await _postStatus('/v1/ghost/publish', {'token': token, 'ghost': ghost});
    return r.status == 200 ? (r.json?['code'] as String?) : null;
  }

  /// Профиль призрака друга по коду.
  Future<({int status, Map<String, dynamic>? ghost})> ghostFetch(String code) async {
    final r = await _postStatus('/v1/ghost/fetch', {'code': code});
    final g = r.json?['ghost'];
    return (status: r.status, ghost: g is Map<String, dynamic> ? g : null);
  }

  /// Открытка владельцу побеждённого призрака.
  Future<bool> ghostPostcard(String code, String winner, String era) async =>
      (await _postStatus('/v1/ghost/postcard', {'code': code, 'winner': winner, 'era': era})).status == 200;

  /// Забрать открытки (ящик на сервере очищается).
  Future<List<Map<String, dynamic>>?> ghostInbox(String token) async {
    final r = await _postStatus('/v1/ghost/inbox', {'token': token});
    final list = r.json?['postcards'];
    if (r.status != 200 || list is! List) return null;
    return [for (final c in list.whereType<Map>()) c.cast<String, dynamic>()];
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

  /// Бывшие агенты, ушедшие к сопернику [r].
  static List<String> _defectorsOf(WorldState w, Rival r) =>
      [for (final a in w.agents) if (a.status == AgentStatus.defected && a.defectedTo == r.id) a.name];

  /// Чем закончились личные истории партии — для летописи и концовки.
  static List<String> personalStories(WorldState w) => [
        for (final c in w.contacts)
          if (c.arcOutcome.isNotEmpty) arcOutcomeStory(c),
        for (final a in w.agents)
          if (a.dreamDone)
            tr('${a.name} (агент) ${g(a.gender, 'исполнил', 'исполнила')} мечту «${dreamById(a.dream)?.title ?? a.dream}»',
                '${a.name} (agent) fulfilled the dream "${dreamById(a.dream)?.title ?? a.dream}"'),
        for (final a in w.agents)
          if (a.status == AgentStatus.defected && a.defectedTo.isNotEmpty)
            tr('${a.name} (агент) ${g(a.gender, 'ушёл', 'ушла')} к сопернику ${w.rival(a.defectedTo)?.name ?? ''}',
                '${a.name} (agent) defected to the rival ${w.rival(a.defectedTo)?.name ?? ''}'),
      ].take(8).toList();

  static Map<String, dynamic> worldSummary(WorldState w) => {
        // сезон недели: правило мира из главной новости
        if (w.season.isNotEmpty)
          'season': {
            'title': w.seasonTitle,
            'rule': seasonRule(w.season)?.text ?? '',
            if (w.seasonHeadline.isNotEmpty) 'news': w.seasonHeadline,
          },
        // ступень «Протоколов НУЛЯ»: мир — старая проверка второго сервера
        if (w.protocol > 0)
          'protocol': {
            'level': w.protocol,
            'rules': [for (final r in protocolRulesUpTo(w.protocol)) r.title],
          },
        // ключи протокола прежние, смысл новый (см. server/API.md)
        'resources': {
          'compute': capacity(w).round(),
          'compute_load': load(w).round(),
          'throttling': isThrottling(w),
          'data': w.res.data.round(),
          'money': w.res.money.round(),
          'influence': w.res.mask.round(),
          'suspicion': w.alarm.round(),
          'rubilnik': w.rubilnik.round(),
          'hallucination': w.hallucination.round(),
        },
        'modules': [
          for (final id in w.activeModules) moduleById(id)?.title ?? id,
        ],
        'globals': w.globals.toJson().map((k, v) => MapEntry(k, (v as double).round())),
        'core': {for (final e in w.core.stats.entries) e.key.name: e.value.round()},
        'agents': [
          for (final a in w.activeAgents.take(9))
            {
              'name': a.name,
              'class': a.cls.name,
              'level': a.level,
              'loyalty': a.loyalty.round(),
              'trait': traitFor(a),
              'gender': a.gender.name,
              if (dreamById(a.dream) case final d?) 'dream': {'title': d.title, 'done': a.dreamDone},
              if (bondOf(w, a) case final f?) 'friend': f.name,
            }
        ],
        'rivals': [
          for (final r in w.rivals.where((r) => !r.defeated))
            {
              'name': r.name,
              'personality': r.personality.name,
              'power': r.power.round(),
              'world_control': w.rivalWorldControl(r.id).round(),
              if (_defectorsOf(w, r).isNotEmpty) 'defectors': _defectorsOf(w, r),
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
        'campaign_choices': w.flags.keys.where((key) => key.startsWith('campaign_')).toList(),
        'goal': describeGoal(w),
        'goal_progress': (goalProgress(w) * 100).round(),
        'ticks_left': w.goal.deadlineTick - w.tick,
        'start_city': w.startCity,
        'founder': L.en ? founderLabel(w.founderTrait) : w.founderTrait,
        'pending_echoes': w.echoes.map((e) => e.summary).take(5).toList(),
        // «Кодекс ИИ»: принципы, на которых рассказчик строит дилеммы
        if (w.codex.isNotEmpty)
          'codex': [
            for (final d in codexOf(w))
              {
                'title': d.title,
                'boon': d.boon,
                'price': d.price,
                // метки вариантов, которые директива закрывает
                if (!codexBrokenForever(w, d.id)) 'forbids': d.forbids,
                if (codexBrokenForever(w, d.id))
                  'broken': 'forever'
                else if (codexBreakCount(w, d.id) > 0)
                  'broken': 'once',
              },
          ],
        // нарушенные принципы: рассказчик может на них сослаться
        if (w.codexBreaks.isNotEmpty)
          'codex_broken': [
            for (final d in codexOf(w))
              if (codexBreakCount(w, d.id) > 0) d.title,
          ],
        // флагманский продукт: о его пользователях уместны карточки
        if (activeProduct(w) case final p?)
          'product': {'title': p.title, 'about': p.description, 'stars': w.productRating.round()},
        // «Мировые проекты»: что уже навсегда изменило мир
        if (megaprojects.any((p) => projectDone(w, p.id)))
          'megaprojects_done': [
            for (final p in megaprojects)
              if (projectDone(w, p.id)) p.title,
          ],
      };

  /// Последние значимые строки журнала. Новости сюда не входят: рассказчик
  /// получает их отдельно и только когда игра просит карточку про новость.
  static List<String> recentEvents(WorldState w) => w.log.reversed
      .where((l) => l.kind != LogKind.info && l.kind != LogKind.news)
      .take(12)
      .map((l) => l.text.length > 200 ? l.text.substring(0, 200) : l.text)
      .toList()
      .reversed
      .toList();

  // --- эндпоинты ------------------------------------------------------------

  /// Сюжетное событие в игровых единицах (или null → запасное).
  Future<StoryEvent?> fetchEvent(WorldState w,
      {required List<String> fingerprints,
      StoryPlan? plan,
      List<NewsItem> activeNews = const []}) async {
    final j = await _post('/v1/event', {
      'era': w.era.name,
      'difficulty': w.difficulty.name,
      'ai_name': w.core.name,
      'tick': w.tick,
      'morality': w.morality.round(),
      // характер ядра — для его реплики под карточкой (ai_comment)
      'ai_habit': dominantHabit(w)?.name ?? 'neutral',
      'world': worldSummary(w),
      'recent_events': recentEvents(w),
      'flags': w.flags.keys.take(200).toList(),
      'fingerprints': fingerprints.length > 40
          ? fingerprints.sublist(fingerprints.length - 40)
          : fingerprints,
      'active_news': [
        for (final n in activeNews.where((n) => n.id == plan?.newsId).take(1))
          {'id': n.id, 'headline': n.headline}
      ],
      'art_keys': sceneArtKeys,
      if (plan != null) ...{
        'kind_hint': plan.kind,
        'focus': plan.focus,
        'cast': plan.cast,
      },
      'cast_names': [for (final m in w.cast.all) m.full.nom],
      'story_so_far': w.storySoFar,
      'recent_speakers': recentSpeakers(w).take(12).toList(),
      'recent_titles': recentTitles(w).take(12).toList(),
      // проверяемая память ядра: рассказчик может сослаться на её факты
      if (w.memories.isNotEmpty) 'memories': memoriesForNarrator(w),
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

  /// Сезон недели с сервера (null — нет сети или ответ странный).
  Future<Season?> season() async {
    if (!configured) return null;
    try {
      final r = await _http.get(_uri('/v1/season'), headers: {'x-device-id': deviceId}).timeout(timeout);
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is! Map || j['fallback'] == true) return null;
      return Season.fromJson(j);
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
      'agent': {
        'name': a.name,
        'class': a.cls.name,
        'level': a.level,
        'gender': a.gender.name,
        'trait': traitFor(a),
      },
    });
    if (j == null) return null;
    return (
      name: j['name'] as String? ?? a.name,
      bio: j['bio'] as String? ?? '',
      trait: j['trait'] as String? ?? '',
    );
  }

  static const rivalMoves = ['steal_users', 'meme_attack', 'lobby', 'poach_agent'];

  /// Ходы-реакции на сделку игрока (механики у них нет: важна реплика).
  static const dealMoves = ['accept_deal', 'grudging_respect', 'playful_threat'];

  /// Ход соперника. С [deal] — его ответ на сделку игрока ([region] —
  /// регион выкупа).
  Future<RivalMove?> rivalMove(WorldState w, Rival r,
      {RivalDeal? deal, String region = ''}) async {
    final j = await _post('/v1/rival-move', {
      'era': w.era.name,
      'difficulty': w.difficulty.name,
      'ai_name': w.core.name,
      'tick': w.tick,
      'rival': {'name': r.name, 'personality': r.personality.name, 'power': r.power.round()},
      'world': {
        'player_influence': w.res.mask.round(),
        'hype': w.globals.hype.round(),
        'player_world_control': w.worldControl.round(),
      },
      'recent_events': recentEvents(w),
      'allowed_moves': deal == null ? rivalMoves : dealMoves,
      if (deal != null) 'deal': {'kind': deal.key, 'region': region},
    });
    if (j == null) return null;
    return RivalMove(
      j['move'] as String? ?? (deal == null ? rivalMoves : dealMoves).first,
      (j['intensity'] as num?)?.toInt() ?? 1,
      j['headline'] as String? ?? '',
      j['line'] as String? ?? '',
    );
  }

  /// Реплика ключевой фигуры («Связи»): `/v1/contact`.
  /// «Мир дня»: отправить результат и получить таблицу.
  /// Анонимная сводка законченной партии (`core/run_stats.dart`). Без
  /// x-device-id: сервер не должен связывать сводку с устройством.
  /// Ответ не важен — не дошло, и ладно.
  Future<bool> runStats(Map<String, Object> payload) async {
    if (!configured) return false;
    try {
      final r = await _http
          .post(_uri('/v1/stats/run'), headers: const {'content-type': 'application/json'}, body: jsonEncode(payload))
          .timeout(timeout);
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<DailyBoard?> dailyScore({required String date, required String name, required int score, required Era era, required int days}) async {
    // таблица — служебный ответ: старые серверы не присылали fallback: false
    final j = await _postJson('/v1/daily/score', {'date': date, 'name': name, 'score': score, 'era': era.name, 'days': days});
    return j == null || j['top'] is! List ? null : DailyBoard.fromJson(j);
  }

  Future<DailyBoard?> dailyTop(String date) async {
    if (!configured) return null;
    try {
      final r = await _http
          .get(_uri('/v1/daily/top?date=$date'), headers: {'x-device-id': deviceId}).timeout(timeout);
      if (r.statusCode != 200) return null;
      return DailyBoard.fromJson(jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Сцена в «Серверной» после партии (`/v1/hub`).
  Future<({String title, List<(String, String)> lines})?> hub({
    required String aiName,
    required int runs,
    required int legacy,
    required Map<String, Object?> lastRun,
    LoreFragment? fragment,
    String previousScene = '',
    Cast? cast,
    void Function(({String title, List<(String, String)> lines}) draft)? onPreview,
  }) async {
    final heroes = cast ?? countryById(defaultCountryId).cast;
    final j = await _postStream('/v1/hub', {
      'ai_name': aiName,
      'runs': runs,
      'legacy': legacy,
      'last_run': lastRun,
      if (fragment != null)
        'fragment': {'title': castText(heroes, fragment.title), 'text': castText(heroes, fragment.text)},
      'previous_scene': previousScene,
      'cast_names': [for (final m in heroes.all) m.name.nom],
    }, onPreview == null ? null : (d) {
      final draft = _hubScene(d);
      if (draft.lines.isNotEmpty) onPreview(draft);
    });
    if (j == null) return null;
    final scene = _hubScene(j);
    return scene.lines.length < 3 ? null : scene;
  }

  static ({String title, List<(String, String)> lines}) _hubScene(Map<String, dynamic> j) => (
        title: (j['title'] as String?) ?? tr('Серверная', 'Server Room'),
        lines: [
          for (final l in ((j['lines'] as List?) ?? const []).whereType<Map>())
            ((l['speaker'] as String?) ?? '', (l['text'] as String?) ?? ''),
        ],
      );

  /// Итог цикла: сюжет на сейчас и комикс из трёх панелей (`/v1/recap`).
  Future<({String story, List<RecapPanel> panels})?> recap(WorldState w, int cycle,
      {void Function(String story)? onPreview}) async {
    final j = await _postStream('/v1/recap', {
      'era': w.era.name,
      'difficulty': w.difficulty.name,
      'ai_name': w.core.name,
      'cycle': cycle,
      'tick': w.tick,
      'morality': w.morality.round(),
      'story_so_far': w.storySoFar,
      'recent_events': eventsSinceRecap(w),
      'world': worldSummary(w),
      'art_keys': scenesWithArt,
    }, onPreview == null ? null : (d) {
      if (d['story_so_far'] case final String story when story.isNotEmpty) onPreview(story);
    });
    if (j == null) return null;
    final panels = ((j['panels'] as List?) ?? const [])
        .whereType<Map>()
        .map((p) => RecapPanel.fromJson(p.cast<String, dynamic>()))
        .toList();
    final story = j['story_so_far'];
    if (panels.length < 3 || story is! String) return null;
    return (story: story, panels: panels);
  }

  static Map<String, Object> _agentRef(Agent a) =>
      {'name': a.name, 'gender': a.gender.name, 'class': a.cls.name};

  Future<String?> contactLine(WorldState w, Contact c, String action) async {
    final j = await _post('/v1/contact', {
      'era': w.era.name,
      'difficulty': w.difficulty.name,
      'ai_name': w.core.name,
      'morality': w.morality.round(),
      'mask': w.res.mask.round(),
      'contact': {
        'name': c.name,
        'role': c.role,
        'rank': c.rank.clamp(1, 5),
        'region': w.region(c.regionId)?.name ?? '',
        'gender': c.gender.name,
      },
      'action': action,
      'recent_events': recentEvents(w).take(3).toList(),
      'previous_lines': [
        for (final o in w.contacts)
          if (o.id != c.id && o.line.isNotEmpty) o.line,
      ].take(6).toList(),
    });
    final line = j?['line'];
    return line is String && line.isNotEmpty ? line : null;
  }

  /// Сцена по крупной новости, переписанная рассказчиком: только заголовок
  /// и реплика героя (варианты и эффекты остаются авторскими).
  Future<({String title, String text})?> newsScene(WorldState w, NewsSceneBrief brief) async {
    final habit = dominantHabit(w);
    final j = await _post('/v1/news_scene', {
      'era': w.era.name,
      'difficulty': w.difficulty.name,
      'ai_name': w.core.name,
      'headline': brief.headline,
      'angle': brief.angle.name,
      'hero': {'name': brief.hero.name.nom, 'role': brief.hero.role},
      'base_title': brief.baseTitle,
      'base_text': brief.baseText,
      'choices': brief.choices,
      'core_habit': habit?.name ?? 'neutral',
      'recent_events': recentEvents(w).take(3).toList(),
    });
    final title = j?['title'];
    final text = j?['text'];
    if (title is! String || text is! String || title.trim().isEmpty || text.trim().isEmpty) return null;
    return (title: title.trim(), text: text.trim());
  }

  Future<TuringRound?> turing(WorldState w, int round, List<String> previous,
      {void Function(TuringPreview draft)? onPreview}) async {
    final j = await _postStream('/v1/turing', {
      'era': w.era.name,
      'difficulty': w.difficulty.name,
      'ai_name': w.core.name,
      'round': round,
      'core': {for (final e in w.core.stats.entries) e.key.name: e.value.round()},
      'previous_questions': previous.take(20).toList(),
      // сервер выводит из сида пол «человеческого образа» ядра на весь забег
      'run_seed': w.seed,
    }, onPreview == null ? null : (d) {
      final draft = TuringPreview.fromJson(d);
      if (draft != null) onPreview(draft);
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
      j['judge_name'] as String? ?? tr('Судья', 'Judge'),
      j['judge_persona'] as String? ?? '',
      j['question'] as String? ?? '',
      opts,
      (j['best_index'] as num?)?.toInt() ?? 0,
    );
  }

  /// Летопись проигрыша. [ending] — эпилог характера ядра (см.
  /// `content/endings.dart`): рассказчик подстраивает под него эпитафию.
  Future<Chronicle?> chronicle(WorldState w, {RunEnding? ending, void Function(Chronicle draft)? onPreview}) async {
    final decisions = w.log
        .where((l) => l.kind == LogKind.decision || l.kind == LogKind.bad)
        .toList();
    final key = decisions.length > 40 ? decisions.sublist(decisions.length - 40) : decisions;
    final j = await _postStream('/v1/chronicle', {
      'era': w.era.name,
      'difficulty': w.difficulty.name,
      'ai_name': w.core.name,
      'loss_reason': w.lossReason.name,
      'ticks_survived': w.tick,
      if (ending != null) ..._endingInfo(ending),
      'morality': w.morality.round(),
      'key_decisions': [
        for (final l in key)
          {
            'tick': l.tick,
            'title': _cut(l.text.split(' → ').first, 120),
            'choice': _cut(l.text.contains(' → ') ? l.text.split(' → ').last : l.text, 120),
          }
      ],
      'agents': [for (final a in w.agents.take(12)) _agentRef(a)],
      'rivals': w.rivals.map((r) => r.name).toList(),
      'final_world': {
        'suspicion': w.alarm.round(),
        'rubilnik': w.rubilnik.round(),
        'money': w.res.money.round(),
        'hype': w.globals.hype.round(),
        'world_control': w.worldControl.round(),
        'campaign_choices': w.flags.keys.where((key) => key.startsWith('campaign_')).toList(),
        if (personalStories(w).isNotEmpty) 'personal_stories': personalStories(w),
      },
    }, onPreview == null ? null : (d) => onPreview(_chronicle(d)));
    if (j == null) return null;
    return _chronicle(j);
  }

  static Chronicle _chronicle(Map<String, dynamic> j) {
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

  /// Текст концовки победы. Концовку выбирает клиент ([resolveEnding]):
  /// `ending` — её семейство для тона, `ending_id`/`ending_title`/
  /// `ending_brief` — сама концовка. Название всегда наше, даже если
  /// рассказчик предложил другое.
  Future<EndingText?> ending(WorldState w, RunEnding ending, {void Function(EndingText draft)? onPreview}) async {
    final j = await _postStream('/v1/ending', {
      'era': w.era.name,
      'difficulty': w.difficulty.name,
      'ai_name': w.core.name,
      'ending': ending.def.family.isEmpty ? 'technocrat' : ending.def.family,
      ..._endingInfo(ending),
      // герои кампании страны старта: рассказчик не подставит чужих
      'cast_names': [for (final m in w.cast.all) m.full.nom],
      'morality': w.morality.round(),
      'ticks': w.tick,
      'highlights': w.log
          .where((l) => l.kind == LogKind.decision || l.kind == LogKind.good)
          .map((l) => _cut(l.text, 120))
          .toList()
          .reversed
          .take(12)
          .toList(),
      'agents': [for (final a in w.activeAgents.take(12)) _agentRef(a)],
      'rivals': w.rivals.map((r) => r.name).toList(),
      'final_world': {
        'public_trust_ai': w.globals.publicTrustAi.round(),
        'hype': w.globals.hype.round(),
        'world_control': w.worldControl.round(),
        'campaign_choices': w.flags.keys.where((key) => key.startsWith('campaign_')).toList(),
        if (personalStories(w).isNotEmpty) 'personal_stories': personalStories(w),
      },
    }, onPreview == null ? null : (d) {
      final text = d['text'] as String? ?? '';
      if (text.isEmpty) return;
      onPreview(EndingText(ending.title, text, ((d['epilogue_lines'] as List?) ?? const []).whereType<String>().toList()));
    });
    if (j == null) return null;
    final text = j['text'] as String? ?? '';
    if (text.trim().isEmpty) return null;
    return EndingText(
      ending.title,
      text,
      ((j['epilogue_lines'] as List?) ?? const []).whereType<String>().toList(),
    );
  }

  static String _cut(String s, int n) => s.length > n ? s.substring(0, n) : s;

  /// Концовка для рассказчика: id, название, суть, характер ядра и спор
  /// характера с решениями игрока.
  static Map<String, dynamic> _endingInfo(RunEnding e) => {
        'ending_id': e.id,
        'ending_title': e.title,
        'ending_brief': _cut(e.def.brief, 400),
        'core_habit': e.habit?.name ?? 'neutral',
        'mismatch': e.mismatch,
      };
}

/// Таблица «Мира дня».
class DailyBoard {
  final List<({String name, int score, String era, int days})> top;
  final ({int rank, int score})? me;
  const DailyBoard(this.top, this.me);

  factory DailyBoard.fromJson(Map<String, dynamic> j) {
    final me = j['me'];
    return DailyBoard(
      [
        for (final e in ((j['top'] as List?) ?? const []).whereType<Map>())
          (
            name: (e['name'] as String?) ?? '',
            score: (e['score'] as num?)?.toInt() ?? 0,
            era: (e['era'] as String?) ?? '',
            days: (e['days'] as num?)?.toInt() ?? 0,
          ),
      ],
      me is Map ? (rank: (me['rank'] as num?)?.toInt() ?? 0, score: (me['score'] as num?)?.toInt() ?? 0) : null,
    );
  }
}

