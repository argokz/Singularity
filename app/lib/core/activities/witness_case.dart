enum WitnessRole { driver, dispatcher, agent }

enum WitnessQuestion { observation, record }

/// Состояние источника в момент разговора. Оно входит в протокол.
enum WitnessSource { person, defector, archive }

enum WitnessArgument {
  protectDepartures,
  publishDepartures,
  reserveChannel,
  confirmAuthority,
  protectTraining,
  publishCosts;

  static WitnessArgument forInterview(
    WitnessRole role,
    WitnessQuestion question,
  ) => switch ((role, question)) {
    (WitnessRole.driver, WitnessQuestion.observation) => protectDepartures,
    (WitnessRole.driver, WitnessQuestion.record) => publishDepartures,
    (WitnessRole.dispatcher, WitnessQuestion.observation) => reserveChannel,
    (WitnessRole.dispatcher, WitnessQuestion.record) => confirmAuthority,
    (WitnessRole.agent, WitnessQuestion.observation) => protectTraining,
    (WitnessRole.agent, WitnessQuestion.record) => publishCosts,
  };
}

class WitnessInterview {
  final WitnessRole role;
  final WitnessQuestion question;
  final WitnessSource source;

  const WitnessInterview(this.role, this.question, this.source);

  WitnessArgument get argument => WitnessArgument.forInterview(role, question);

  Map<String, dynamic> toJson() => {
    'role': role.name,
    'question': question.name,
    'source': source.name,
  };

  static WitnessInterview? fromJson(Map<String, dynamic> json) {
    final role = WitnessRole.values
        .where((r) => r.name == json['role'])
        .firstOrNull;
    final question = WitnessQuestion.values
        .where((q) => q.name == json['question'])
        .firstOrNull;
    final source = WitnessSource.values
        .where((s) => s.name == json['source'])
        .firstOrNull;
    return role == null || question == null || source == null
        ? null
        : WitnessInterview(role, question, source);
  }
}

const witnessInterviewLimit = 2;

class WitnessCase {
  final int openedDay;
  final String agentId;
  final String agentName;
  final List<WitnessInterview> interviews;
  WitnessArgument? verdict;

  WitnessCase({
    required this.openedDay,
    this.agentId = '',
    this.agentName = '',
    List<WitnessInterview>? interviews,
    this.verdict,
  }) : interviews = interviews ?? [];

  bool get ready => interviews.length == witnessInterviewLimit;
  bool heard(WitnessRole role) => interviews.any((i) => i.role == role);

  Map<String, dynamic> toJson() => {
    'openedDay': openedDay,
    'agentId': agentId,
    'agentName': agentName,
    'interviews': interviews.map((i) => i.toJson()).toList(),
    if (verdict case final result?) 'verdict': result.name,
  };

  factory WitnessCase.fromJson(Map<String, dynamic> json) {
    final interviews = <WitnessInterview>[];
    final raw = json['interviews'];
    if (raw is List) {
      for (final entry in raw.whereType<Map<String, dynamic>>()) {
        final i = WitnessInterview.fromJson(entry);
        if (i != null && !interviews.any((old) => old.role == i.role)) {
          interviews.add(i);
          if (interviews.length == witnessInterviewLimit) break;
        }
      }
    }
    final verdict = interviews
        .map((i) => i.argument)
        .where((a) => a.name == json['verdict'])
        .firstOrNull;
    return WitnessCase(
      openedDay: json['openedDay'] is int ? json['openedDay'] as int : 0,
      agentId: json['agentId'] is String ? json['agentId'] as String : '',
      agentName: json['agentName'] is String ? json['agentName'] as String : '',
      interviews: interviews,
      verdict: verdict,
    );
  }
}
