import 'dart:math';

import '../../cards/domain/playing_card.dart';
import 'dart_rules_engine.dart';

enum BotDifficulty {
  easy('سهل'),
  medium('متوسط'),
  professional('محترف');

  const BotDifficulty(this.label);
  final String label;
}

enum BotPersonality {
  teacher('bot_teacher', 'المعلم', 'على مهلك يا معلم', 'القعدة قعدتنا'),
  lucky('bot_lucky', 'أبو حظ', 'حظي ظبط!', 'المرة الجاية دوري'),
  prince('bot_prince', 'البرنس', 'كل حاجة في مكانها', 'قعدة زي الفل'),
  sabry('bot_sabry', 'المعلم صبري', 'بعد التفكير ده كله!', 'كنت حاسس بيها'),
  cool('bot_cool', 'الروش', 'دي لفة حلوة', 'ماتش تاني يا رجالة؟');

  const BotPersonality(this.id, this.name, this.pairLine, this.resultLine);

  final String id;
  final String name;
  final String pairLine;
  final String resultLine;

  String get lossLine => switch (this) {
        teacher => 'الشايب من ضيوفنا النهارده',
        lucky => 'الحظ أخد أجازة!',
        prince => 'رتبنا الورق ونسينا الشايب',
        sabry => 'كنت حاسس إني هختار دي',
        cool => 'خدنا الشايب بس كسبنا الضحكة',
      };

  static BotPersonality? forPlayer(String? playerId) {
    for (final personality in values) {
      if (personality.id == playerId) return personality;
    }
    return null;
  }
}

const botDrawDuration = Duration(milliseconds: 600);
const botDiscardDuration = Duration(milliseconds: 800);

enum BotStage {
  thinking('بيفكر…'),
  sorting('بيرتّب ورقه…'),
  hesitating('بيختار ورقة…'),
  drawing('بيسحب الورقة…'),
  placing('بيحط الورقة في إيده…'),
  checking('بيراجع ورقه…'),
  discarding('بينزّل زوج…'),
  passing('بيسلّم الدور…');

  const BotStage(this.label);
  final String label;
}

class BotCue {
  const BotCue(this.actor, this.stage);
  final BotPersonality actor;
  final BotStage stage;
}

/// Draw choices receive the public size of the target hand. Pair decisions
/// receive the bot's own hand. The two types of information stay separate.
class BotDecisionPolicy {
  BotDecisionPolicy(this.random);
  final Random random;

  Duration variation(int minimumMs, int maximumMs) => Duration(
        milliseconds: minimumMs + random.nextInt(maximumMs - minimumMs + 1),
      );

  Duration think(BotPersonality personality) {
    final first = variation(2000, 5000);
    final second = variation(2000, 5000);
    return switch (personality) {
      BotPersonality.lucky => first < second ? first : second,
      BotPersonality.teacher ||
      BotPersonality.sabry =>
        first > second ? first : second,
      _ => first,
    };
  }

  Duration pick(BotPersonality personality) => switch (personality) {
        BotPersonality.sabry => variation(850, 1000),
        BotPersonality.lucky => variation(500, 700),
        _ => variation(500, 1000),
      };

  int selectFaceDownSlot({
    required int visibleCount,
    required BotDifficulty difficulty,
    int? previousSlot,
  }) {
    if (visibleCount < 1) {
      throw ArgumentError.value(
          visibleCount, 'visibleCount', 'Must be positive');
    }
    final avoidPrevious = visibleCount > 1 &&
        previousSlot != null &&
        previousSlot >= 0 &&
        previousSlot < visibleCount &&
        (difficulty == BotDifficulty.professional ||
            (difficulty == BotDifficulty.medium && random.nextBool()));
    if (!avoidPrevious) return random.nextInt(visibleCount);
    final alternative = random.nextInt(visibleCount - 1);
    return alternative >= previousSlot ? alternative + 1 : alternative;
  }

  (String, String)? findPair(
    List<PlayingCardModel> ownHand,
    BotDifficulty difficulty,
    BotPersonality personality,
  ) {
    if (difficulty == BotDifficulty.easy &&
        personality != BotPersonality.prince) {
      return ShayebDartRulesEngine.findFirstPair(ownHand);
    }
    final cards = [...ownHand];
    final rankCounts = <String, int>{};
    for (final card in cards) {
      rankCounts.update(card.rank, (count) => count + 1, ifAbsent: () => 1);
    }
    cards.sort((a, b) {
      if (difficulty == BotDifficulty.professional) {
        final count = rankCounts[b.rank]!.compareTo(rankCounts[a.rank]!);
        if (count != 0) return count;
      }
      final rank = ShayebDartRulesEngine.ranks
          .indexOf(a.rank)
          .compareTo(ShayebDartRulesEngine.ranks.indexOf(b.rank));
      return rank == 0 ? a.id.compareTo(b.id) : rank;
    });
    return ShayebDartRulesEngine.findFirstPair(cards);
  }
}
