import 'dart:math';

import 'package:el_shayeb_online/features/game/application/game_controller.dart';
import 'package:el_shayeb_online/features/game/domain/bot_behavior.dart';
import 'package:el_shayeb_online/features/game/domain/dart_rules_engine.dart';
import 'package:el_shayeb_online/localization/ar_eg_strings.dart';
import 'package:el_shayeb_online/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
      'every personality thinks and hesitates within the requested timing bands',
      () {
    final policy = BotDecisionPolicy(Random(17));
    final pace = <BotPersonality, int>{};
    for (final bot in BotPersonality.values) {
      var sum = 0;
      for (var i = 0; i < 200; i++) {
        final duration = policy.think(bot).inMilliseconds;
        expect(duration, inInclusiveRange(2000, 5000));
        expect(policy.pick(bot).inMilliseconds, inInclusiveRange(500, 1000));
        sum += duration;
      }
      pace[bot] = sum ~/ 200;
    }
    expect(
        pace[BotPersonality.teacher], greaterThan(pace[BotPersonality.lucky]!));
    expect(BotPersonality.values.map((bot) => bot.id).toSet(), hasLength(5));
  });

  test(
      'play levels choose legal face-down slots and only pair the bot own cards',
      () {
    final policy = BotDecisionPolicy(Random(9));
    for (final difficulty in BotDifficulty.values) {
      for (var count = 1; count <= 25; count++) {
        for (var i = 0; i < 12; i++) {
          final slot = policy.selectFaceDownSlot(
            visibleCount: count,
            difficulty: difficulty,
            previousSlot: count - 1,
          );
          expect(slot, inInclusiveRange(0, count - 1));
          if (difficulty == BotDifficulty.professional && count > 1) {
            expect(slot, isNot(count - 1));
          }
        }
      }
      final deck = ShayebDartRulesEngine.makeDeck();
      final hand = [
        deck.firstWhere((card) => card.isElShayeb),
        ...deck.take(24)
      ];
      final pair = policy.findPair(hand, difficulty, BotPersonality.prince)!;
      final selected = hand
          .where((card) => card.id == pair.$1 || card.id == pair.$2)
          .toList();
      expect(selected, hasLength(2));
      expect(selected.first.rank, selected.last.rank);
      expect(selected.any((card) => card.isElShayeb), isFalse);
    }
  });

  testWidgets('practice room paces a real bot pair and cancels it on leaving',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'shayeb_sound': false,
      'shayeb_haptics': false,
    });
    final game = ProviderContainer();
    addTearDown(game.dispose);
    final controller = game.read(activeGameSessionProvider.notifier);
    ActiveGameSessionState current() => game.read(activeGameSessionProvider);
    await controller.createRoom(
      title: 'اختبار التدريب',
      maxPlayers: 2,
      totalRounds: 1,
      direction: 'clockwise',
      visibility: 'private',
      challengeMode: 'disabled',
      turnTimerSeconds: 0,
      localPracticeMode: true,
      botDifficulty: BotDifficulty.professional,
    );
    await controller.startMatch();
    expect(current().botDifficulty, BotDifficulty.professional);
    expect(current().botCue?.actor, BotPersonality.teacher);
    expect(current().botCue?.stage, BotStage.checking);
    expect(current().publicRound?.discardCount, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(current().publicRound?.discardCount, 0);
    await tester.pump(const Duration(seconds: 2));
    expect(current().publicRound?.discardCount, 2);
    expect(current().publicRound?.isInitialPairsPhase, isTrue);

    await controller.leaveCurrentRoom();
    await tester.pump(const Duration(seconds: 10));
    expect(current().room, isNull);
    expect(current().botCue, isNull);
  });

  testWidgets('a six-seat practice room uses all five distinct characters',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'shayeb_sound': false,
      'shayeb_haptics': false,
    });
    final game = ProviderContainer();
    addTearDown(game.dispose);
    final controller = game.read(activeGameSessionProvider.notifier);
    await controller.createRoom(
      title: 'اختبار الستة',
      maxPlayers: 6,
      totalRounds: 5,
      direction: 'counterclockwise',
      visibility: 'private',
      challengeMode: 'disabled',
      turnTimerSeconds: 0,
      localPracticeMode: true,
      botDifficulty: BotDifficulty.easy,
    );
    final room = game.read(activeGameSessionProvider).room!;
    expect(room.players.skip(1).map((player) => player.nickname),
        BotPersonality.values.map((bot) => bot.name));
    expect(room.players.skip(1).map((player) => player.avatarId).toSet(),
        hasLength(5));
    await controller.leaveCurrentRoom();
  });

  testWidgets(
      'real practice engine completes five rounds through staged bot turns',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'shayeb_sound': false,
      'shayeb_haptics': false,
    });
    final game = ProviderContainer();
    addTearDown(game.dispose);
    final controller = game.read(activeGameSessionProvider.notifier);
    final seen = <BotStage>{};
    final random = Random(5);
    await controller.createRoom(
      title: 'اختبار الماتش',
      maxPlayers: 2,
      totalRounds: 5,
      direction: 'clockwise',
      visibility: 'private',
      challengeMode: 'disabled',
      turnTimerSeconds: 0,
      localPracticeMode: true,
      botDifficulty: BotDifficulty.medium,
    );
    await controller.startMatch();
    for (var roundNumber = 1; roundNumber <= 5; roundNumber++) {
      for (var tick = 0; tick < 4000; tick++) {
        final session = game.read(activeGameSessionProvider);
        final room = session.room!;
        final round = session.publicRound!;
        final human = room.hostId;
        if (room.status != 'playing') break;
        if (session.botCue case final cue?) seen.add(cue.stage);
        if (!session.awaitingLocalReveal) {
          if (round.isInitialPairsPhase &&
                  !round.isInitialPairsConfirmed(human) ||
              round.isResolvingPostDrawPair &&
                  round.pendingPairPlayerId == human) {
            final pair = ShayebDartRulesEngine.findFirstPair(session.ownHand);
            if (pair != null) {
              expect(await controller.discardPair(pair.$1, pair.$2), isTrue);
            } else {
              expect(await controller.confirmInitialPairs(), isTrue);
            }
          } else if (round.isWaitingForDraw && round.currentPlayerId == human) {
            final count = round.handCounts[round.drawTargetId]!;
            await controller.drawCardFromTarget(random.nextInt(count));
          }
        }
        await tester.pump(const Duration(milliseconds: 400));
      }
      final finished = game.read(activeGameSessionProvider);
      expect(finished.room!.roundNumber, roundNumber);
      expect(finished.room!.status,
          roundNumber == 5 ? 'finished' : 'round_results');
      expect(finished.room!.scores.values.reduce((a, b) => a + b), roundNumber);
      expect(
          finished.publicRound!.handCounts.values.reduce((a, b) => a + b), 1);
      if (roundNumber != 5) await controller.startNextRound();
    }
    expect(
        seen,
        containsAll([
          BotStage.thinking,
          BotStage.hesitating,
          BotStage.drawing,
          BotStage.discarding
        ]));
    await controller.leaveCurrentRoom();
  });

  testWidgets(
      'small screen starts professional practice from the production home',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'shayeb_sound': false,
      'shayeb_haptics': false,
      'shayeb_reduced_motion': true,
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
        const ProviderScope(child: ElShayebOnlineApp(skipOnboarding: true)));
    await tester.pumpAndSettle();
    final practice = find.text('تمرّن مع الكمبيوتر');
    await tester.scrollUntilVisible(practice, 120,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(practice);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'محترف'));
    await tester.tap(find.widgetWithText(ChoiceChip, '6'));
    await tester.tap(find.text('ادخل قعدة التدريب'));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(ElShayebOnlineApp));
    final game = ProviderScope.containerOf(context);
    expect(
        game
            .read(activeGameSessionProvider)
            .room!
            .players
            .map((player) => player.nickname),
        contains('المعلم صبري'));
    final start = find.text(ArEgStrings.startGameBtn);
    await tester.scrollUntilVisible(start, 180,
        scrollable: find.byType(Scrollable).last);
    await tester.tap(start);
    await tester.pumpAndSettle();
    final session = game.read(activeGameSessionProvider);
    expect(session.room!.players, hasLength(6));
    expect(session.botDifficulty, BotDifficulty.professional);
    expect(find.text('المعلم بيراجع ورقه…'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await game.read(activeGameSessionProvider.notifier).leaveCurrentRoom();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
