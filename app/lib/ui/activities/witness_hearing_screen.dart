import 'package:material_ui/material_ui.dart';

import '../../core/activities/witness_case.dart';
import '../../core/l10n.dart';
import '../../core/models.dart';
import '../../core/sim/load_shift.dart' show loadShiftMapStatus;
import '../../core/sim/route_signature.dart' show routeSignatureStatus;
import '../../core/sim/witness_hearing.dart';
import '../../main.dart';
import '../../services/game_audio.dart';
import '../manga.dart';

Future<void> openWitnessHearing(BuildContext context) async {
  final game = GameScope.read(context);
  final restore = game.audio.useTheme(MusicTheme.planning);
  game.openActivity();
  try {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const WitnessHearingScreen()),
    );
  } finally {
    game.leaveActivity();
    restore();
  }
}

class WitnessHearingScreen extends StatefulWidget {
  const WitnessHearingScreen({super.key});

  @override
  State<WitnessHearingScreen> createState() => _WitnessHearingScreenState();
}

class _WitnessHearingScreenState extends State<WitnessHearingScreen> {
  final _scroll = ScrollController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _perform(Future<String?> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await action();
    if (!mounted) return;
    if (error == null && _scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final world = game.world;
    final hearing = world?.witnessCase;
    return Scaffold(
      backgroundColor: Manga.ink,
      appBar: AppBar(
        title: Text(
          witnessCaseTitle(),
          style: Manga.title(20, color: Manga.acid),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: world == null || hearing == null
                ? Text(
                    tr('Дело недоступно.', 'The case is unavailable.'),
                    style: const TextStyle(color: Manga.paper),
                  )
                : ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                    children: [
                      if (hearing.verdict case final verdict?) ...[
                        MangaPanel(
                          shadow: Manga.teal,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('ВНЕСЕНО В ПРОТОКОЛ', 'ON THE RECORD'),
                                style: Manga.label,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                witnessMotion(world, verdict).title,
                                style: Manga.title(22),
                              ),
                              const SizedBox(height: 6),
                              Text(witnessMotion(world, verdict).summary),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        MangaButton(
                          tr('ГОТОВО', 'DONE'),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ] else ...[
                        Text(
                          hearing.ready
                              ? tr('СЛУШАНИЕ', 'THE HEARING')
                              : tr('ДВА РАЗГОВОРА', 'TWO CONVERSATIONS'),
                          style: Manga.title(24, color: Manga.acid),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          hearing.ready
                              ? tr(
                                  'Внесите в протокол один из двух подтверждённых аргументов.',
                                  'Put one of the two supported arguments on the record.',
                                )
                              : tr(
                                  'Выберите двух собеседников и задайте каждому один вопрос.',
                                  'Pick two sources and ask each one question.',
                                ),
                          style: const TextStyle(
                            color: Manga.paper,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          witnessCaseStatus(hearing),
                          style: Manga.title(15, color: Manga.teal),
                        ),
                        if (_error case final error?)
                          Text(
                            error,
                            style: const TextStyle(color: Manga.danger),
                          ),
                        const SizedBox(height: 12),
                        if (hearing.ready)
                          for (final interview in hearing.interviews)
                            _InterviewRecord(
                              world: world,
                              hearing: hearing,
                              interview: interview,
                              onFile: _busy
                                  ? null
                                  : () => _perform(() async {
                                      final r = await game.fileWitnessArgument(
                                        interview.argument,
                                      );
                                      return r.ok ? null : r.message;
                                    }),
                              allowFile: true,
                            )
                        else ...[
                          if (hearing.interviews.isEmpty)
                            Text(
                              '${routeSignatureStatus(world)}\n${loadShiftMapStatus(world)}',
                              style: const TextStyle(
                                color: Manga.paper,
                                fontSize: 13,
                              ),
                            ),
                          for (final interview in hearing.interviews)
                            _InterviewRecord(
                              world: world,
                              hearing: hearing,
                              interview: interview,
                            ),
                          for (final role in WitnessRole.values)
                            if (!hearing.heard(role))
                              _QuestionCard(
                                role: role,
                                source: witnessSource(world, role),
                                hearing: hearing,
                                onQuestion: _busy
                                    ? null
                                    : (question) => _perform(() async {
                                        final r = await game.interviewWitness(
                                          role,
                                          question,
                                        );
                                        return r.ok ? null : r.message;
                                      }),
                              ),
                        ],
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _QuestionCard extends StatelessWidget {
  final WitnessRole role;
  final WitnessSource source;
  final WitnessCase hearing;
  final ValueChanged<WitnessQuestion>? onQuestion;

  const _QuestionCard({
    required this.role,
    required this.source,
    required this.hearing,
    this.onQuestion,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: MangaPanel(
        shadow: Manga.pulse,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(witnessName(hearing, role, source), style: Manga.title(18)),
            const SizedBox(height: 6),
            for (final question in WitnessQuestion.values)
              TextButton(
                key: ValueKey('witness-question-${role.name}-${question.name}'),
                onPressed: onQuestion == null
                    ? null
                    : () => onQuestion!(question),
                style: TextButton.styleFrom(
                  foregroundColor: Manga.ink,
                  alignment: Alignment.centerLeft,
                ),
                child: Text(
                  witnessQuestionLabel(role, question, source),
                  textAlign: TextAlign.start,
                  style: const TextStyle(decoration: TextDecoration.underline),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _InterviewRecord extends StatelessWidget {
  final WorldState world;
  final WitnessCase hearing;
  final WitnessInterview interview;
  final bool allowFile;
  final VoidCallback? onFile;

  const _InterviewRecord({
    required this.world,
    required this.hearing,
    required this.interview,
    this.allowFile = false,
    this.onFile,
  });

  @override
  Widget build(BuildContext context) {
    final motion = witnessMotion(world, interview.argument);
    final source = witnessName(hearing, interview.role, interview.source);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: MangaPanel(
        shadow: Manga.teal,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(source, style: Manga.label),
            const SizedBox(height: 5),
            Text(
              witnessStatement(world, interview),
              style: const TextStyle(height: 1.3),
            ),
            const SizedBox(height: 9),
            const Divider(height: 1),
            const SizedBox(height: 9),
            Text(motion.title, style: Manga.title(17)),
            if (allowFile) ...[
              const SizedBox(height: 4),
              Text(motion.summary),
              const SizedBox(height: 10),
              Semantics(
                container: true,
                excludeSemantics: true,
                button: true,
                enabled: onFile != null,
                label: tr(
                  'Внести в протокол · ${motion.title}',
                  'Put on the record · ${motion.title}',
                ),
                onTap: onFile,
                child: MangaButton(
                  tr('ВНЕСТИ В ПРОТОКОЛ', 'PUT ON THE RECORD'),
                  key: ValueKey('witness-argument-${interview.argument.name}'),
                  expand: true,
                  onPressed: onFile,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
