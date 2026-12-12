import 'dart:math';

import '../../cards/domain/playing_card.dart';

enum BasraScoring { traditional, count }

/// Seats advance in table order (counter-clockwise). Opposite seats share a pile.
class BasraRules {
  static int rank(int card) => card % 13 + 1;
  static bool komi(int card) => card == 19;
  static bool special(int card) => rank(card) == 11 || komi(card);
  static int team(int seat) => seat % 2;

  static PlayingCardModel artwork(int card) => PlayingCardModel(
        id: 'basra-$card',
        rank: const [
          'A',
          '2',
          '3',
          '4',
          '5',
          '6',
          '7',
          '8',
          '9',
          '10',
          'J',
          'Q',
          'K'
        ][rank(card) - 1],
        suit: CardSuit.values[card ~/ 13],
      );

  // Integer partitions model indistinguishable ranks. Concrete card IDs
  // are restored by plan(), while validate() rejects reused instances.
  static final _patterns = [
    for (var n = 0; n <= 10; n++) _partitions(n, 1),
  ];

  static List<List<int>> _partitions(int n, int low) {
    if (n == 0) return [[]];
    return [
      for (var i = low; i <= n; i++)
        for (final tail in _partitions(n - i, i)) [i, ...tail],
    ];
  }

  static List<List<int>> _groups(int played, List<int> floor) {
    if (special(played)) return floor.isEmpty ? [] : [floor];
    final value = rank(played);
    final byRank =
        List.generate(14, (n) => floor.where((c) => rank(c) == n).toList());
    if (value > 10) {
      return [
        for (final card in byRank[value]) [card]
      ];
    }
    final groups = <List<int>>[];
    for (final pattern in _patterns[value]) {
      final used = List.filled(14, 0);
      final group = <int>[];
      for (final n in pattern) {
        if (used[n] == byRank[n].length) break;
        group.add(byRank[n][used[n]++]);
      }
      if (group.length == pattern.length) groups.add(group);
    }
    return groups;
  }

  static Set<int> eligible(int played, List<int> floor) {
    if (special(played)) return floor.toSet();
    final ranks = _groups(played, floor).expand((g) => g.map(rank)).toSet();
    return floor.where((card) => ranks.contains(rank(card))).toSet();
  }

  static List<int> plan(int played, List<int> floor, {Random? random}) {
    final left = [...floor];
    final result = <int>[];
    while (true) {
      final groups = _groups(played, left);
      if (groups.isEmpty) return result;
      if (random == null) {
        groups.sort((a, b) => b.length.compareTo(a.length));
      }
      final group = groups[random?.nextInt(groups.length) ?? 0];
      result.addAll(group);
      left.removeWhere(group.contains);
    }
  }

  static bool valid(int played, List<int> floor, List<int> selection) {
    final chosen = selection.toSet();
    if (chosen.length != selection.length ||
        !floor.toSet().containsAll(chosen)) {
      return false;
    }
    if (special(played)) return chosen.length == floor.length;
    if (_groups(played, floor.where((c) => !chosen.contains(c)).toList())
        .isNotEmpty) {
      return false;
    }
    final value = rank(played);
    if (value > 10) return chosen.every((c) => rank(c) == value);
    final counts = List.filled(11, 0);
    for (final card in selection) {
      final n = rank(card);
      if (n > value) return false;
      counts[n]++;
    }
    final failures = <String>{};
    bool partition() {
      final low = counts.indexWhere((n) => n > 0);
      if (low < 0) return true;
      final key = counts.join();
      if (!failures.add(key)) return false;
      for (final pattern in _patterns[value]) {
        if (pattern.first != low) continue;
        final taken = <int>[];
        for (final n in pattern) {
          if (counts[n] == 0) break;
          counts[n]--;
          taken.add(n);
        }
        final ok = taken.length == pattern.length && partition();
        for (final n in taken) {
          counts[n]++;
        }
        if (ok) return true;
      }
      return false;
    }

    return partition();
  }

  static bool sweep(int played, List<int> floor, List<int> captured) {
    if (floor.isEmpty ||
        captured.length != floor.length ||
        rank(played) == 11) {
      return false;
    }
    return !komi(played) ||
        floor.every((c) => rank(c) <= 10) &&
            floor.fold<int>(0, (n, c) => n + rank(c)) <= 10;
  }

  static int bonus(int c) => switch (c) {
        22 => 3, // 10 diamonds
        27 => 2, // 2 clubs
        _ => rank(c) == 1 || rank(c) == 11 ? 1 : 0,
      };

  static ({List<int> points, int carry}) score(List<List<int>> piles,
      List<int> basras, BasraScoring scoring, int carry) {
    final counts = piles.map((p) => p.length).toList();
    if (scoring == BasraScoring.count) return (points: counts, carry: 0);
    final tied = counts[0] == counts[1];
    return (
      points: [
        for (var t = 0; t < 2; t++)
          piles[t].fold<int>(0, (sum, c) => sum + bonus(c)) +
              10 * basras[t] +
              (counts[t] > counts[1 - t] ? 30 + carry : 0),
      ],
      carry: tied ? carry + 30 : 0,
    );
  }
}

class BasraTable {
  BasraTable({required this.seats, required this.scoring, required this.target})
      : hands = List.generate(seats, (_) => <int>[]) {
    if (seats != 2 && seats != 4 || target < 1) {
      throw ArgumentError('Basra settings');
    }
  }

  final int seats;
  final BasraScoring scoring;
  final int target;
  final List<List<int>> hands;
  final floor = <int>[];
  final stock = <int>[];
  final piles = [<int>[], <int>[]];
  final seen = <int>{};
  final totals = [0, 0];
  final basras = [0, 0];
  List<int>? points;
  int carry = 0;
  int round = 0;
  int dealer = -1;
  int turn = 0;
  int? lastCapture;
  int? lastCard;
  bool lastBasra = false;

  int? get winner => points != null &&
          max(totals[0], totals[1]) >= target &&
          totals[0] != totals[1]
      ? (totals[0] > totals[1] ? 0 : 1)
      : null;

  void start(List<int> deck) {
    if (round != 0 && (points == null || winner != null)) {
      throw StateError('Cannot deal now');
    }
    if (deck.length != 52 ||
        deck.toSet().length != 52 ||
        deck.any((c) => c < 0 || c >= 52)) {
      throw ArgumentError('Invalid deck');
    }
    round++;
    dealer = (dealer + 1) % seats;
    turn = (dealer + 1) % seats;
    points = null;
    lastCapture = null;
    lastCard = null;
    lastBasra = false;
    seen.clear();
    floor.clear();
    stock
      ..clear()
      ..addAll(deck);
    for (var t = 0; t < 2; t++) {
      piles[t].clear();
      basras[t] = 0;
    }
    _deal();
    final buried = <int>[];
    while (floor.length < 4) {
      final card = stock.removeAt(0);
      (BasraRules.special(card) ? buried : floor).add(card);
    }
    stock.addAll(buried);
    seen.addAll(floor);
  }

  void _deal() {
    for (var i = 0; i < 4; i++) {
      for (var offset = 1; offset <= seats; offset++) {
        hands[(dealer + offset) % seats].add(stock.removeAt(0));
      }
    }
  }

  void play(int seat, int card, List<int> capture) {
    if (round == 0 ||
        points != null ||
        turn != seat ||
        !hands[seat].contains(card) ||
        !BasraRules.valid(card, floor, capture)) {
      throw StateError('Invalid Basra move');
    }
    hands[seat].remove(card);
    lastCard = card;
    seen.add(card);
    lastBasra = BasraRules.sweep(card, floor, capture);
    final t = BasraRules.team(seat);
    if (capture.isEmpty) {
      floor.add(card);
    } else {
      floor.removeWhere(capture.contains);
      piles[t].addAll([card, ...capture]);
      lastCapture = t;
      if (lastBasra) basras[t]++;
    }
    turn = (turn + 1) % seats;
    if (hands.any((hand) => hand.isNotEmpty)) return;
    if (stock.isNotEmpty) {
      _deal();
      return;
    }
    piles[lastCapture ?? t].addAll(floor);
    floor.clear();
    final result = BasraRules.score(piles, basras, scoring, carry);
    points = result.points;
    carry = result.carry;
    for (var i = 0; i < 2; i++) {
      totals[i] += result.points[i];
    }
  }

  Map<String, dynamic> snapshot(int seat) => {
        'seat': seat,
        'seats': seats,
        'scoring': scoring.name,
        'target': target,
        'turn': turn,
        'dealer': dealer,
        'round': round,
        'stock': stock.length,
        'floor': [...floor],
        'hand': [...hands[seat]],
        'counts': hands.map((h) => h.length).toList(),
        'piles': piles.map((p) => p.length).toList(),
        'basras': [...basras],
        'totals': [...totals],
        'points': points,
        'carry': carry,
        'lastCard': lastCard,
        'lastBasra': lastBasra,
        'winner': winner,
      };
}
