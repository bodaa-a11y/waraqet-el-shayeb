import 'dart:math';

import '../../game/domain/bot_behavior.dart';
import 'basra_rules.dart';

class BasraBot {
  const BasraBot(this.difficulty, this.personality);
  final BotDifficulty difficulty;
  final BotPersonality personality;

  Duration think(Random random) => BotDecisionPolicy(random).think(personality);

  ({int card, List<int> capture}) choose({
    required List<int> hand,
    required List<int> floor,
    required Set<int> seen,
    required Random random,
  }) {
    if (difficulty == BotDifficulty.easy) {
      final card = hand[random.nextInt(hand.length)];
      return (
        card: card,
        capture: BasraRules.plan(card, floor, random: random)
      );
    }
    final moves = [
      for (final card in hand)
        (card: card, capture: BasraRules.plan(card, floor)),
    ]..shuffle(random);
    double value(({int card, List<int> capture}) move) {
      final capture = move.capture;
      final sweep = BasraRules.sweep(move.card, floor, capture);
      if (difficulty == BotDifficulty.medium) {
        return capture.length + (sweep ? 3 : 0);
      }
      final remaining = floor.where((c) => !capture.contains(c)).toList();
      if (capture.isEmpty) remaining.add(move.card);
      final known = {...seen, ...hand};
      final danger = List.generate(52, (i) => i)
          .where((c) =>
              !known.contains(c) &&
              BasraRules.sweep(c, remaining, BasraRules.plan(c, remaining)))
          .length;
      final caution = personality == BotPersonality.sabry ? .7 : .35;
      final gain = capture.fold<int>(0, (sum, c) => sum + BasraRules.bonus(c));
      return capture.length +
          gain +
          (sweep ? 6 : 0) -
          danger * caution -
          (BasraRules.special(move.card) ? 2 : 0);
    }

    return moves.reduce((a, b) => value(a) >= value(b) ? a : b);
  }
}
