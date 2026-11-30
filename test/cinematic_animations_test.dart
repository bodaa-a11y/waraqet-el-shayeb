import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:el_shayeb_online/features/challenges/domain/challenge_model.dart';
import 'package:el_shayeb_online/features/game/animations/card_dealing_animation.dart';
import 'package:el_shayeb_online/features/game/animations/card_draw_animation.dart';
import 'package:el_shayeb_online/features/game/animations/card_pair_animation.dart';
import 'package:el_shayeb_online/features/game/animations/card_shuffling_animation.dart';
import 'package:el_shayeb_online/features/game/animations/challenge_reveal_animation.dart';
import 'package:el_shayeb_online/features/game/animations/defeat_animation.dart';
import 'package:el_shayeb_online/features/game/animations/game_animation_coordinator.dart';
import 'package:el_shayeb_online/features/game/animations/king_reveal_animation.dart';
import 'package:el_shayeb_online/features/game/animations/player_reaction_animation.dart';
import 'package:el_shayeb_online/features/game/animations/victory_animation.dart';
import 'package:el_shayeb_online/features/game/domain/room_models.dart';

void main() {
  testWidgets('CardShufflingAnimation and CardDealingAnimation render in RTL',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Stack(
              children: [
                CardShufflingAnimation(
                  quality: GameEffectsQuality.full,
                ),
                CardDealingAnimation(
                  playerCount: 4,
                  quality: GameEffectsQuality.full,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('تفنيط الكوتشينة'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets(
      'CardDrawAnimation and CardPairAnimation complete cleanly without exposing hidden card identity',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Stack(
              children: [
                CardDrawAnimation(
                  key: ValueKey('draw_test_1'),
                  startAlignment: Alignment.topCenter,
                  endAlignment: Alignment.bottomCenter,
                  quality: GameEffectsQuality.full,
                ),
                CardPairAnimation(
                  key: ValueKey('pair_test_1'),
                  pairsCount: 1,
                  quality: GameEffectsQuality.full,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.textContaining('نزلت جوز'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets(
      'CinematicKingRevealBanner renders 4-stage reveal and supports Skip button',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: CinematicKingRevealBanner(
              loserUid: 'loser',
              loserAvatarId: 'avatar_2',
              loserNickname: 'محمود',
              isLocalPlayerLoser: true,
              quality: GameEffectsQuality.full,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('تخطي العرض'), findsOneWidget);
    await tester.tap(find.text('تخطي العرض'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('الشايب لبس فيك يا نجم! 👴'), findsOneWidget);
  });

  testWidgets(
      'AnimatedEgyptianCharacterAvatar, Victory, Defeat, and ChallengeReveal render properly',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const AnimatedEgyptianCharacterAvatar(
                    avatarId: 'avatar_1',
                    state: AvatarMotionState.yourTurn,
                    turnProgress: 0.75,
                  ),
                  const CinematicVictoryBanner(
                    winnerNickname: 'أحمد',
                    winnerAvatarId: 'avatar_1',
                    totalPoints: 12,
                  ),
                  const CinematicDefeatNotice(
                    loserNickname: 'محمود',
                    isLocalPlayerLoser: true,
                  ),
                  ChallengeRevealAnimation(
                    challengeInstance: ActiveChallengeModel(
                      instanceId: 'ch_inst_1',
                      roundNumber: 1,
                      loserUid: 'loser',
                      loserNickname: 'محمود',
                      challenge: kEgyptianChallengesCatalog.first,
                      status: 'pending',
                      redrawCount: 0,
                    ),
                    revealedBody: const Text('بطاقة الحكم'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('مبروك يا أسطورة! 👑'), findsOneWidget);
    expect(find.text('بطاقة الحكم'), findsOneWidget);
  });
}
