import 'dart:math';

import 'package:el_shayeb_online/features/basra/domain/basra_bot.dart';
import 'package:el_shayeb_online/features/basra/domain/basra_rules.dart';
import 'package:el_shayeb_online/features/game/domain/bot_behavior.dart';
import 'package:el_shayeb_online/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('rank matches and disjoint sums must be taken without reusing cards',
      () {
    const table = [9, 3, 5, 17, 43, 12];
    expect(BasraRules.valid(22, table, [9, 3, 5, 17, 43]), isTrue);
    expect(BasraRules.valid(22, table, [9, 3, 5, 17, 17]), isFalse);
    expect(BasraRules.valid(22, table, [9, 3, 5]), isFalse);
    expect(BasraRules.valid(22, table, [9, 3, 5, 17, 43, 12]), isFalse);
    expect(BasraRules.eligible(22, table), {9, 3, 5, 17, 43});
  });

  test('Jack and Komi sweeps, card points and majority carry', () {
    expect(BasraRules.valid(10, [12, 4], [12, 4]), isTrue);
    expect(BasraRules.sweep(10, [12, 4], [12, 4]), isFalse);
    expect(BasraRules.sweep(19, [3, 5], [3, 5]), isTrue);
    expect(BasraRules.sweep(19, [12], [12]), isFalse);
    expect(BasraRules.sweep(19, [4, 5], [4, 5]), isFalse);
    expect(BasraRules.valid(6, [19], [19]), isTrue);
    final piles = [
      List.generate(26, (i) => i),
      List.generate(26, (i) => i + 26)
    ];
    final tie = BasraRules.score(piles, [1, 0], BasraScoring.traditional, 0);
    expect(tie.carry, 30);
    expect(tie.points, [17, 6]);
    piles.first.add(piles.last.removeLast());
    expect(BasraRules.score(piles, [0, 0], BasraScoring.traditional, 30).points,
        [67, 6]);
    expect(BasraRules.score(piles, [0, 0], BasraScoring.count, 30).points,
        [27, 25]);
  });

  for (final seats in [2, 4]) {
    for (final scoring in BasraScoring.values) {
      test('complete $seats-seat match · ${scoring.name}', () {
        final rng = Random(seats);
        final game = BasraTable(seats: seats, scoring: scoring, target: 101);
        final bots = List.generate(
            seats,
            (i) => BasraBot(
                BotDifficulty.values[i % 3], BotPersonality.values[i]));
        while (game.winner == null) {
          expect(game.round, lessThan(22));
          game.start(List.generate(52, (i) => i)..shuffle(rng));
          expect(game.floor.length, 4);
          expect(game.floor.any(BasraRules.special), isFalse);
          expect(game.hands.map((h) => h.length), everyElement(4));
          for (var moves = 0; game.points == null; moves++) {
            expect(moves, lessThan(49));
            final seat = game.turn;
            expect(game.snapshot(seat), isNot(contains('hands')));
            final move = bots[seat].choose(
                hand: game.hands[seat],
                floor: game.floor,
                seen: game.seen,
                random: rng);
            expect(
                BasraRules.valid(move.card, game.floor, move.capture), isTrue);
            game.play(seat, move.card, move.capture);
            final all = [
              ...game.stock,
              ...game.floor,
              ...game.hands.expand((h) => h),
              ...game.piles.expand((p) => p)
            ];
            expect(all.length, 52);
            expect(all.toSet(), hasLength(52));
          }
          if (scoring == BasraScoring.count) {
            expect(game.points!.reduce((a, b) => a + b), 52);
          }
        }
      });
    }
  }

  testWidgets(
      'small-screen production lobby, interactive tutorial, and legacy route',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'shayeb_sound': false, 'shayeb_reduced_motion': true});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const ProviderScope(
        child:
            ElShayebOnlineApp(skipOnboarding: true, gameSelectionFirst: true)));
    await tester.pumpAndSettle();
    expect(find.text('قريبًا'), findsWidgets);
    await tester.tap(find.text('الباصرة'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('تدريب الباصرة'));
    await tester.pumpAndSettle();
    for (final floor in [
      [2],
      [9, 3, 5, 17, 43],
      [12, 4, 2],
      [3, 5]
    ]) {
      await tester.tap(find.byKey(const Key('tutorial-hand')));
      await tester.pumpAndSettle();
      for (final card in floor) {
        await tester.tap(find.byKey(ValueKey('tutorial-floor-$card')));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('أكد الالتقاط'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الدرس اللي بعده'));
      await tester.pumpAndSettle();
    }
    expect(find.text('تمام، جاهز للقعدة'), findsOneWidget);
    await tester.tap(find.text('خلصت التدريب'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('اختيار الألعاب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ورقة الشايب'));
    await tester.pumpAndSettle();
    expect(find.text('العب أونلاين'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
