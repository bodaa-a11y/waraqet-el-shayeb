import 'package:flutter/material.dart';

import '../../../theme/cafe_style.dart';
import '../domain/playing_card.dart';
import 'cafe_card_face.dart';

/// Renders the same vector card art across home, game, tutorial and results.
class PlayingCardWidget extends StatelessWidget {
  const PlayingCardWidget({
    super.key,
    this.card,
    this.faceDown = false,
    this.width = 76,
    this.height = 112,
    this.isSelected = false,
    this.isInteractive = false,
    this.showMatchCheckmark = false,
    this.matchGroup,
    this.reducedMotion = false,
    this.onTap,
  });

  final PlayingCardModel? card;
  final bool faceDown;
  final double width;
  final double height;
  final bool isSelected;
  final bool isInteractive;
  final bool showMatchCheckmark;
  final int? matchGroup;
  final bool reducedMotion;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final visible = faceDown ? null : card;
    final group = matchGroup;
    final duration = reducedMotion || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);

    return Semantics(
      button: onTap != null,
      selected: isSelected,
      onTap: onTap,
      excludeSemantics: true,
      label: switch (visible) {
        null => isInteractive || onTap != null
            ? 'ورقة مقلوبة قابلة للسحب'
            : 'ورقة مقلوبة',
        final value when value.isElShayeb => 'ورقة الشايب - ملك القلوب',
        final value => 'ورقة ${value.arabicRankLabel} ${value.suit.arabicName}'
            '${group == null ? '' : '، علامة الزوج ${cafePairLabel(group)}'}',
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          width: width,
          height: height,
          duration: duration,
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, isSelected ? -5 : 0, 0),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (visible == null)
                const CafeImage(CafeArt.cardBack, fit: BoxFit.fill)
              else
                FittedBox(
                  fit: BoxFit.fill,
                  child: CafeCardFace(
                      width: width,
                      card: visible,
                      badge: group,
                      selected: isSelected),
                ),
              if (visible != null && showMatchCheckmark)
                Positioned(
                  bottom: 5,
                  left: 5,
                  child: DecoratedBox(
                    key: ValueKey('card_match_check_${visible.id}'),
                    decoration: const BoxDecoration(
                        color: Cafe.wine, shape: BoxShape.circle),
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(Icons.check, size: 13, color: Cafe.cream),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
