import '../../cards/domain/playing_card.dart';
import 'dart_rules_engine.dart';

typedef SuggestedPair = ({
  String firstId,
  String secondId,
  String rank,
  int group
});

/// Computes disjoint suggestions from the current player's private hand.
abstract final class PairHintService {
  static List<SuggestedPair> suggest(Iterable<PlayingCardModel> ownHand) {
    final byRank = <String, List<PlayingCardModel>>{};
    for (final card in ownHand) {
      if (!card.isElShayeb) {
        byRank.putIfAbsent(card.rank, () => []).add(card);
      }
    }

    final result = <SuggestedPair>[];
    for (final (rankIndex, rank) in ShayebDartRulesEngine.ranks.indexed) {
      final cards = byRank[rank];
      if (cards == null || cards.length < 2) continue;
      cards.sort((a, b) => a.suit.index.compareTo(b.suit.index));
      for (var i = 0; i + 1 < cards.length; i += 2) {
        result.add((
          firstId: cards[i].id,
          secondId: cards[i + 1].id,
          rank: rank,
          group: rankIndex * 2 + i ~/ 2,
        ));
      }
    }
    return List.unmodifiable(result);
  }
}
