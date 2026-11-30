import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../cards/domain/playing_card.dart';
import '../../../cards/presentation/playing_card_widget.dart';
import '../../domain/pair_hint_service.dart';

/// Responsive, accessible fanned hand supporting single-card inspection or
/// two-card manual pair selection + smooth fly-to-center discard animation.
/// Card IDs come ONLY from the authenticated player's private hand.
class AnimatedCardFan extends StatelessWidget {
  const AnimatedCardFan({
    super.key,
    required this.cards,
    required this.selectedIndex,
    required this.onCardSelected,
    this.selectedCardIds = const {},
    this.isMatchingPairSelected = false,
    this.discardingCardIds = const {},
    this.reducedMotion = false,
    this.expanded = false,
    this.showPairHints = false,
  });

  final List<PlayingCardModel> cards;
  final int? selectedIndex;
  final Set<String> selectedCardIds;
  final bool isMatchingPairSelected;
  final Set<String> discardingCardIds;
  final ValueChanged<int> onCardSelected;
  final bool reducedMotion;
  final bool expanded;
  final bool showPairHints;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final width =
          expanded ? 84.0 : (constraints.maxWidth < 400 ? 62.0 : 68.0);
      final height = width * 1.46;
      final badges = {
        if (showPairHints)
          for (final pair in PairHintService.suggest(cards)) ...{
            pair.firstId: pair.group,
            pair.secondId: pair.group
          },
      };
      final count = cards.length;
      final visible =
          constraints.maxWidth.isFinite ? constraints.maxWidth : 380.0;
      final step = width + 5;
      final naturalWidth = count == 0 ? 0.0 : width + (count - 1) * step;
      final surfaceWidth = math.max(visible, naturalWidth + 12);
      final leftInset = (surfaceWidth - naturalWidth) / 2;
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: surfaceWidth,
          height: height + 17,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (var index = 0; index < cards.length; index++)
                _buildCardItem(
                  card: cards[index],
                  index: index,
                  count: count,
                  leftInset: leftInset,
                  step: step,
                  width: width,
                  height: height,
                  matchGroup: badges[cards[index].id],
                ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildCardItem({
    required PlayingCardModel card,
    required int index,
    required int count,
    required double leftInset,
    required double step,
    required double width,
    required double height,
    required int? matchGroup,
  }) {
    final isSelected =
        selectedCardIds.contains(card.id) || selectedIndex == index;
    final isDiscarding = discardingCardIds.contains(card.id);
    final showCheck = isSelected && isMatchingPairSelected;
    const curveTop = 8.0;

    return AnimatedPositioned(
      key: ValueKey('hand_pos_${card.id}'),
      duration:
          reducedMotion ? Duration.zero : const Duration(milliseconds: 240),
      curve: isDiscarding ? Curves.easeInBack : Curves.easeOutCubic,
      left: leftInset + index * step,
      top: isDiscarding ? -78 : curveTop,
      child: AnimatedOpacity(
        duration:
            reducedMotion ? Duration.zero : const Duration(milliseconds: 220),
        opacity: isDiscarding ? 0.0 : 1.0,
        child: AnimatedScale(
          duration:
              reducedMotion ? Duration.zero : const Duration(milliseconds: 220),
          scale: isDiscarding ? 0.78 : 1.0,
          child: TweenAnimationBuilder<double>(
            key: ValueKey('hand_appear_${card.id}'),
            tween: Tween<double>(begin: reducedMotion ? 1.0 : 0.0, end: 1.0),
            duration: reducedMotion
                ? Duration.zero
                : const Duration(milliseconds: 210),
            curve: Curves.easeOutBack,
            builder: (context, progress, child) => Transform.translate(
              offset: Offset(0, (1 - progress) * 25),
              child: Opacity(
                opacity: progress.clamp(0.0, 1.0).toDouble(),
                child: child,
              ),
            ),
            child: Transform.rotate(
              angle: count <= 1
                  ? 0
                  : ((index - (count - 1) / 2) / math.max(1, (count - 1) / 2)) *
                      0.09,
              child: PlayingCardWidget(
                card: card,
                width: width,
                height: height,
                isSelected: isSelected,
                showMatchCheckmark: showCheck,
                matchGroup: matchGroup,
                reducedMotion: reducedMotion,
                onTap: isDiscarding ? null : () => onCardSelected(index),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// All cards are deliberately face-down. Only the number of cards and
/// selection index are known to the client.
class AnimatedTargetFan extends StatelessWidget {
  const AnimatedTargetFan({
    super.key,
    required this.count,
    required this.pending,
    required this.selectedIndex,
    required this.onPick,
    this.reducedMotion = false,
  });

  final int count;
  final bool pending;
  final int? selectedIndex;
  final ValueChanged<int> onPick;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      const width = 49.0;
      final visible =
          constraints.maxWidth.isFinite ? constraints.maxWidth : 350.0;
      const step = width + 5;
      final naturalWidth = count == 0 ? 0.0 : width + (count - 1) * step;
      final surfaceWidth = math.max(visible, naturalWidth + 12);
      final inset = (surfaceWidth - naturalWidth) / 2;
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: surfaceWidth,
          height: 90,
          child: Stack(children: [
            for (var i = 0; i < count; i++)
              AnimatedPositioned(
                key: ValueKey('draw_${i}_of_$count'),
                duration: reducedMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
                left: inset + step * i,
                top: i == selectedIndex ? 0 : 9,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(
                      begin: reducedMotion ? 1.0 : 0.75, end: 1.0),
                  duration: reducedMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  builder: (context, progress, child) => Transform.scale(
                    scale: progress,
                    child: child,
                  ),
                  child: PlayingCardWidget(
                    faceDown: true,
                    width: width,
                    height: 72,
                    isInteractive: !pending,
                    isSelected: i == selectedIndex,
                    onTap: pending ? null : () => onPick(i),
                  ),
                ),
              ),
          ]),
        ),
      );
    });
  }
}
