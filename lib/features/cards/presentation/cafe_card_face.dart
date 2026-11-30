import 'package:flutter/material.dart';

import '../domain/playing_card.dart';
import '../../game/domain/dart_rules_engine.dart';
import '../../../theme/cafe_style.dart';

String cafePairLabel(int group) =>
    '${ShayebDartRulesEngine.ranks[group ~/ 2]}${group.isOdd ? '+' : ''}';

class CafeCardFace extends StatelessWidget {
  const CafeCardFace({
    super.key,
    required this.width,
    required this.card,
    this.badge,
    this.selected = false,
    this.elevation = false,
  });

  final double width;
  final PlayingCardModel card;
  final int? badge;
  final bool selected;
  final bool elevation;

  @override
  Widget build(BuildContext context) {
    final ink = card.suit.isRed ? const Color(0xFF923C52) : Cafe.ink;
    final court = ['J', 'Q', 'K'].contains(card.rank);
    final radius = BorderRadius.circular(width * .108);
    final badgeColors = [
      const Color(0xFF793752),
      const Color(0xFF875234),
      const Color(0xFF584564),
      const Color(0xFF64502D),
    ];
    final badgeColor =
        badge == null ? null : badgeColors[badge! % badgeColors.length];

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        width: width,
        height: width * 1.46,
        decoration: BoxDecoration(
          color: Cafe.paper,
          borderRadius: radius,
          border: Border.all(
            color: selected ? Cafe.wine : const Color(0xFFD6B99E),
            width: selected ? 2 : 1,
          ),
          boxShadow: elevation
              ? const [
                  BoxShadow(
                      color: Color(0x62190F16),
                      blurRadius: 9,
                      offset: Offset(0, 5)),
                ]
              : null,
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: width * .17,
                  vertical: width * .23,
                ),
                child: court
                    ? CafeImage(switch (card.rank) {
                        'K' => CafeArt.shayeb,
                        'J' => CafeArt.jack,
                        _ => CafeArt.court,
                      })
                    : Center(child: _SuitMark(card.suit, ink, width * .43)),
              ),
            ),
            Positioned(
              left: width * .09,
              top: width * .09,
              child: _Index(card: card, color: ink, size: width * .18),
            ),
            Positioned(
              right: width * .09,
              bottom: width * .09,
              child: RotatedBox(
                  quarterTurns: 2,
                  child: _Index(card: card, color: ink, size: width * .18)),
            ),
            if (badge case final group?)
              Positioned(
                top: width * .075,
                right: width * .075,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  decoration: BoxDecoration(
                    color: badgeColor,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(cafePairLabel(group),
                      textScaler: TextScaler.noScaling,
                      style: const TextStyle(
                          color: Cafe.paper,
                          fontSize: 10,
                          height: 1.05,
                          fontWeight: FontWeight.w800)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Index extends StatelessWidget {
  const _Index({required this.card, required this.color, required this.size});

  final PlayingCardModel card;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(card.rank,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                  color: color,
                  fontSize: size,
                  fontWeight: FontWeight.w800,
                  height: 1)),
          _SuitMark(card.suit, color, size * .83),
        ],
      );
}

class _SuitMark extends StatelessWidget {
  const _SuitMark(this.suit, this.color, this.size);

  final CardSuit suit;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _SuitPainter(suit, color),
      );
}

class _SuitPainter extends CustomPainter {
  const _SuitPainter(this.suit, this.color);

  final CardSuit suit;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()..color = color;
    final stem = Path()
      ..moveTo(10, 14)
      ..lineTo(14, 14)
      ..quadraticBezierTo(13.5, 20, 16.5, 22)
      ..lineTo(7.5, 22)
      ..quadraticBezierTo(10.5, 20, 10, 14)
      ..close();

    switch (suit) {
      case CardSuit.hearts:
        canvas.drawPath(
            Path()
              ..moveTo(12, 22)
              ..cubicTo(7.5, 17, 1, 13.5, 1, 8)
              ..cubicTo(1, 2.5, 8, 1, 12, 6)
              ..cubicTo(16, 1, 23, 2.5, 23, 8)
              ..cubicTo(23, 13.5, 16.5, 17, 12, 22)
              ..close(),
            paint);
      case CardSuit.diamonds:
        canvas.drawPath(
            Path()
              ..moveTo(12, 1)
              ..lineTo(21, 12)
              ..lineTo(12, 23)
              ..lineTo(3, 12)
              ..close(),
            paint);
      case CardSuit.clubs:
        canvas.drawPath(stem, paint);
        canvas.drawCircle(const Offset(12, 13), 4, paint);
        canvas.drawCircle(const Offset(12, 7), 5.2, paint);
        canvas.drawCircle(const Offset(6.2, 14.1), 5.15, paint);
        canvas.drawCircle(const Offset(17.8, 14.1), 5.15, paint);
      case CardSuit.spades:
        canvas.drawPath(stem, paint);
        canvas.drawPath(
            Path()
              ..moveTo(12, 1)
              ..cubicTo(16.5, 6, 23, 10, 23, 15)
              ..cubicTo(23, 20, 16, 21, 12, 16.5)
              ..cubicTo(8, 21, 1, 20, 1, 15)
              ..cubicTo(1, 10, 7.5, 6, 12, 1)
              ..close(),
            paint);
    }
  }

  @override
  bool shouldRepaint(_SuitPainter oldDelegate) =>
      oldDelegate.suit != suit || oldDelegate.color != color;
}
