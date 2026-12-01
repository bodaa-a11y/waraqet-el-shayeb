import 'package:el_shayeb_online/core/sound/sound_service.dart';
import 'package:el_shayeb_online/features/cards/domain/playing_card.dart';
import 'package:el_shayeb_online/features/cards/presentation/playing_card_widget.dart';
import 'package:el_shayeb_online/features/game/application/game_controller.dart';
import 'package:el_shayeb_online/features/game/domain/dart_rules_engine.dart';
import 'package:el_shayeb_online/features/game/domain/room_models.dart';
import 'package:el_shayeb_online/features/game/presentation/game_table_screen.dart';
import 'package:el_shayeb_online/localization/ar_eg_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Soft acoustic audio & volume migration (Acceptance #12)', () {
    test(
        'Default volume is quiet (0.12), cardSelect is muted, and loud prefs migrate safely',
        () async {
      expect(ShayebSoundService.defaultVolume, 0.12);
      const freshProfile = PlayerProfile(
        uid: 'u1',
        nickname: 'معلم',
        avatarId: 'avatar_1',
      );
      expect(freshProfile.soundVolume, 0.12);

      expect(ShayebSoundService.isEventAudible(ShayebSoundEvent.cardSelect),
          isFalse);
      expect(ShayebSoundService.isEventAudible(ShayebSoundEvent.kingSuspense),
          isFalse);
      expect(ShayebSoundService.isEventAudible(ShayebSoundEvent.pairMatched),
          isTrue);
      expect(
          ShayebSoundService.isEventAudible(ShayebSoundEvent.cardDraw), isTrue);

      // Simulate legacy loud saved volume (0.78, schema v1) -> safely migrates to 0.12
      SharedPreferences.setMockInitialValues(<String, Object>{
        'shayeb_uid': 'u_legacy',
        'shayeb_nickname': 'المعلم حسن',
        'shayeb_sound_volume': 0.78,
        'shayeb_sound_vol_schema': 1,
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container
          .read(playerProfileProvider.notifier)
          .loadSavedPreferences();
      final migrated = container.read(playerProfileProvider);
      expect(migrated.soundVolume, 0.12);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('shayeb_sound_vol_schema'), 2);
      expect(prefs.getDouble('shayeb_sound_volume'), 0.12);

      // Quiet user customization (< 0.50) under legacy schema is preserved
      SharedPreferences.setMockInitialValues(<String, Object>{
        'shayeb_uid': 'u_quiet',
        'shayeb_sound_volume': 0.25,
        'shayeb_sound_vol_schema': 1,
      });
      final container2 = ProviderContainer();
      addTearDown(container2.dispose);
      await container2
          .read(playerProfileProvider.notifier)
          .loadSavedPreferences();
      expect(container2.read(playerProfileProvider).soundVolume, 0.25);
    });
  });

  group('Manual pair gameplay UI & rules (Acceptance #1-#10)', () {
    Future<void> tapHandCard(WidgetTester tester, String cardId) async {
      final finder = find.byKey(ValueKey('hand_pos_$cardId'));
      expect(finder, findsOneWidget,
          reason: 'Card $cardId should exist in hand fan');
      await tester.ensureVisible(finder);
      await tester.pump();
      final paintedCard =
          find.descendant(of: finder, matching: find.byType(PlayingCardWidget));
      final wasSelected =
          tester.widget<PlayingCardWidget>(paintedCard).isSelected;
      expect(paintedCard.hitTestable(), findsOneWidget);
      await tester.tap(paintedCard);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
      expect(tester.widget<PlayingCardWidget>(paintedCard).isSelected,
          !wasSelected,
          reason: 'Tapping $cardId must change only that card selection.');
    }

    testWidgets(
      '49 cards dealt intact, manual dual-selection checkmarks, mismatch warning, discard & confirm flow (mobile 430x932)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(430, 932));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final container = ProviderContainer();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Directionality(
                textDirection: TextDirection.rtl,
                child: GameTableScreen(
                  onOpenChat: () {},
                  onLeaveMatch: () {},
                ),
              ),
            ),
          ),
        );

        final controller = container.read(activeGameSessionProvider.notifier);
        await controller.createRoom(
          title: 'قعدة اختبار يدوي',
          maxPlayers: 4,
          totalRounds: 1,
          direction: 'clockwise',
          visibility: 'private',
          challengeMode: 'every_round',
          turnTimerSeconds: 45,
          localPracticeMode: true,
        );
        await controller.startMatch();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 360));

        // Acceptance #1 & #2: All 49 cards dealt initially, 0 discarded, initial phase active
        final initialSession = container.read(activeGameSessionProvider);
        final pub0 = initialSession.publicRound!;
        expect(pub0.phase, 'RESOLVING_INITIAL_PAIRS');
        expect(pub0.discardCount, 0);
        expect(pub0.handCounts.values.fold<int>(0, (s, v) => s + v), 49);

        // Acceptance #7: Drawing blocked before initial pairs complete
        await controller.drawCardFromTarget(0);
        await tester.pump();
        expect(
            container.read(activeGameSessionProvider).publicRound!.turnNumber,
            0);
        expect(container.read(activeGameSessionProvider).publicRound!.phase,
            'RESOLVING_INITIAL_PAIRS');

        // Acceptance #5: Select two different ranks -> mismatch warning shown, discard button hidden
        var hand = container.read(activeGameSessionProvider).ownHand;
        PlayingCardModel? diffA;
        PlayingCardModel? diffB;
        for (var i = 0; i < hand.length && diffB == null; i++) {
          for (var j = i + 1; j < hand.length; j++) {
            if (hand[i].rank != hand[j].rank) {
              diffA = hand[i];
              diffB = hand[j];
              break;
            }
          }
        }
        expect(diffA, isNotNull);
        expect(diffB, isNotNull);
        await tapHandCard(tester, diffA!.id);
        await tapHandCard(tester, diffB!.id);
        expect(find.byKey(const Key('pair_mismatch_warning')), findsOneWidget);
        expect(find.byKey(const Key('btn_discard_pair')), findsNothing);

        // Clear selection by tapping a 3rd card or tapping both back off
        await tapHandCard(tester, diffB.id);
        await tapHandCard(tester, diffA.id);
        expect(find.byKey(const Key('pair_mismatch_warning')), findsNothing);

        // King never accepted by discardPair
        final kingCard = hand.where((c) => c.isElShayeb).firstOrNull;
        if (kingCard != null) {
          final partner = hand.firstWhere((c) => c.id != kingCard.id);
          final kingRejected =
              await controller.discardPair(kingCard.id, partner.id);
          expect(kingRejected, isFalse);
          await tapHandCard(tester, kingCard.id);
          await tapHandCard(tester, partner.id);
          expect(find.textContaining('الشايب'), findsWidgets);
          await tapHandCard(tester, partner.id);
          await tapHandCard(tester, kingCard.id);
        }

        // Acceptance #3 & #4: Manually tap each matching pair -> verify BOTH vector checkmarks & tap «نزّل الزوج»
        while (ShayebDartRulesEngine.hasResolvablePair(
          container.read(activeGameSessionProvider).ownHand,
        )) {
          hand = container.read(activeGameSessionProvider).ownHand;
          final pair = ShayebDartRulesEngine.findFirstPair(hand)!;
          final prevLen = hand.length;
          final prevDiscarded = container
              .read(activeGameSessionProvider)
              .publicRound!
              .discardCount;

          await tapHandCard(tester, pair.$1);
          await tapHandCard(tester, pair.$2);

          expect(find.byKey(ValueKey('card_match_check_${pair.$1}')),
              findsOneWidget);
          expect(find.byKey(ValueKey('card_match_check_${pair.$2}')),
              findsOneWidget);
          expect(find.byKey(const Key('btn_discard_pair')), findsOneWidget);
          expect(find.text(ArEgStrings.discardPairBtn), findsOneWidget);

          await tester.tap(find.byKey(const Key('btn_discard_pair')));
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pump();

          final after = container.read(activeGameSessionProvider);
          expect(after.ownHand.length, prevLen - 2);
          expect(after.ownHand.any((c) => c.id == pair.$1 || c.id == pair.$2),
              isFalse);
          expect(after.publicRound!.discardCount,
              greaterThanOrEqualTo(prevDiscarded + 2));
          expect(
              (after.publicRound!.discardCount - prevDiscarded).isEven, isTrue);
        }

        // Once no pairs remain, «خلصت تنزيل» button appears
        expect(
            find.byKey(const Key('btn_confirm_initial_pairs')), findsOneWidget);
        expect(find.text(ArEgStrings.confirmInitialPairsBtn), findsOneWidget);
        await tester.tap(find.byKey(const Key('btn_confirm_initial_pairs')));
        await tester.pump();

        // Pump ticks until bots finish discarding & confirming initial pairs
        for (var tick = 0; tick < 60; tick++) {
          await tester.pump(const Duration(milliseconds: 600));
          final phase =
              container.read(activeGameSessionProvider).publicRound?.phase;
          if (phase != 'RESOLVING_INITIAL_PAIRS') break;
        }

        final postInitial =
            container.read(activeGameSessionProvider).publicRound!;
        expect(
          postInitial.phase == 'WAITING_FOR_DRAW' ||
              postInitial.phase == 'ROUND_COMPLETED',
          isTrue,
        );
        expect(tester.takeException(), isNull);

        await controller.leaveCurrentRoom();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
        container.dispose();
      },
    );

    testWidgets(
      'Acceptance #8, #9 & #10: post-draw created pair stays in RESOLVING_PAIRS until manual discard, King remains until end',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final container = ProviderContainer();
        final controller = container.read(activeGameSessionProvider.notifier);

        await controller.createRoom(
          title: 'اختبار السحب اليدوي',
          maxPlayers: 2,
          totalRounds: 1,
          direction: 'clockwise',
          visibility: 'private',
          challengeMode: 'none',
          turnTimerSeconds: 45,
          localPracticeMode: true,
        );
        await controller.startMatch();

        // Resolve local player initial pairs manually via controller
        while (ShayebDartRulesEngine.hasResolvablePair(
          container.read(activeGameSessionProvider).ownHand,
        )) {
          final pair = ShayebDartRulesEngine.findFirstPair(
            container.read(activeGameSessionProvider).ownHand,
          )!;
          final ok = await controller.discardPair(pair.$1, pair.$2);
          expect(ok, isTrue);
        }
        final confirmed = await controller.confirmInitialPairs();
        expect(confirmed, isTrue);

        // Advance bot initial confirmations + complete 2-player round
        final humanUid = container.read(playerProfileProvider).uid;
        var sawPostDrawResolving = false;
        var guard = 0;

        while (guard++ < 1600) {
          final st = container.read(activeGameSessionProvider);
          final pub = st.publicRound;
          if (pub == null || pub.status == 'finished') break;
          if (st.awaitingLocalReveal) {
            await tester.pump(const Duration(milliseconds: 400));
            continue;
          }

          if (pub.isInitialPairsPhase) {
            await tester.pump(const Duration(milliseconds: 600));
            continue;
          }

          if (pub.isResolvingPostDrawPair &&
              pub.pendingPairPlayerId == humanUid) {
            sawPostDrawResolving = true;
            expect(pub.currentPlayerId, humanUid);
            // Attempting next draw MUST be blocked until pair is manually discarded
            final verBeforeBlock = pub.version;
            await controller.drawCardFromTarget(0);
            expect(
                container.read(activeGameSessionProvider).publicRound!.version,
                verBeforeBlock);
            expect(container.read(activeGameSessionProvider).publicRound!.phase,
                'RESOLVING_PAIRS');

            final pair = ShayebDartRulesEngine.findFirstPair(
              container.read(activeGameSessionProvider).ownHand,
            )!;
            final ok = await controller.discardPair(pair.$1, pair.$2);
            expect(ok, isTrue);
            continue;
          }

          if (pub.isWaitingForDraw && pub.currentPlayerId == humanUid) {
            await controller.drawCardFromTarget(0);
            continue;
          }

          await tester.pump(const Duration(milliseconds: 900));
        }

        final finalState = container.read(activeGameSessionProvider);
        expect(finalState.publicRound?.status, 'finished');
        expect(finalState.publicRound?.phase, 'ROUND_COMPLETED');
        expect(finalState.publicRound?.discardCount, 48);
        expect(finalState.publicRound?.loserId, isNotNull);
        expect(
            sawPostDrawResolving || finalState.publicRound!.loserId != humanUid,
            isTrue);

        await controller.leaveCurrentRoom();
        await tester.pump(const Duration(seconds: 2));
        container.dispose();
      },
    );
  });
}
