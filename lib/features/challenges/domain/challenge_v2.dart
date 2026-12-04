import 'dart:convert';

import 'package:flutter/services.dart';

const challengeLevels = {
  'fun': 'ضحك وهزار',
  'awkward': 'إحراج',
  'bold': 'مفيش رحمة',
};

class ChallengePromptV2 {
  const ChallengePromptV2({
    required this.id,
    required this.title,
    required this.description,
    required this.category,
    required this.seconds,
    this.level,
  });

  factory ChallengePromptV2.fromMap(Map<Object?, Object?> map) =>
      ChallengePromptV2(
        id: map['id'] as String,
        title: map['title'] as String,
        description: map['description'] as String,
        category: map['category'] as String,
        seconds: (map['seconds'] as num).toInt(),
        level: map['level'] as String?,
      );

  final String id;
  final String title;
  final String description;
  final String category;
  final int seconds;
  final String? level;

  String get categoryLabel => switch (category) {
        'voice' => 'صوت',
        'acting' => 'تمثيل',
        'movement' => 'حركة ورقص',
        'imitation' => 'تقليد',
        _ => 'هزار',
      };

  static Future<List<ChallengePromptV2>> loadCatalog() async {
    final source =
        await rootBundle.loadString('assets/challenges/egyptian_v2.json');
    return (jsonDecode(source) as List)
        .map((entry) =>
            ChallengePromptV2.fromMap(entry as Map<Object?, Object?>))
        .toList(growable: false);
  }
}

class ChallengeOfferV2 {
  const ChallengeOfferV2({
    required this.revision,
    required this.status,
    required this.level,
    required this.loserId,
    required this.round,
    required this.mine,
    required this.votesFor,
    required this.votesAgainst,
    required this.eligibleVoters,
    required this.redrawCount,
    this.myVote,
    this.pickedSlot,
    this.prompt,
    this.deadline,
  });

  static ChallengeOfferV2? tryParse(Object? raw) {
    if (raw is! Map || raw['active'] != true) return null;
    final revealed = raw['challenge'];
    return ChallengeOfferV2(
      revision: raw['revision'] as String,
      status: raw['status'] as String,
      level: raw['level'] as String,
      loserId: raw['loserId'] as String,
      round: (raw['round'] as num).toInt(),
      mine: raw['mine'] == true,
      pickedSlot: (raw['pickedSlot'] as num?)?.toInt(),
      prompt: revealed is Map ? ChallengePromptV2.fromMap(revealed) : null,
      deadline: DateTime.tryParse(raw['deadline'] as String? ?? ''),
      votesFor: (raw['votesFor'] as num).toInt(),
      votesAgainst: (raw['votesAgainst'] as num).toInt(),
      eligibleVoters: (raw['eligibleVoters'] as num).toInt(),
      redrawCount: (raw['redrawCount'] as num?)?.toInt() ?? 0,
      myVote: raw['myVote'] as bool?,
    );
  }

  final String revision;
  final String status;
  final String level;
  final String loserId;
  final int round;
  final bool mine;
  final int votesFor;
  final int votesAgainst;
  final int eligibleVoters;
  final int redrawCount;
  final bool? myVote;
  final int? pickedSlot;
  final ChallengePromptV2? prompt;
  final DateTime? deadline;
}
