import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../theme/shayeb_theme.dart';
import '../domain/playing_card.dart';

/// Custom-rendered Egyptian playing card widget (Face Up + Special "الشايب" King + Arabesque Face Down).
/// Never exposes hidden card identities on face-down opponent cards.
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
    this.onTap,
  });

  final PlayingCardModel? card;
  final bool faceDown;
  final double width;
  final double height;
  final bool isSelected;
  final bool isInteractive;
  final bool showMatchCheckmark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final effectiveFaceDown = faceDown || card == null;
    return Semantics(
      button: onTap != null,
      label: effectiveFaceDown
          ? 'ورقة مقلوبة قابلة للسحب'
          : (card!.isElShayeb
              ? 'ورقة الشايب - ملك القلوب'
              : 'ورقة ${card!.arabicRankLabel} ${card!.suit.arabicName}'),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          width: width,
          height: height,
          transform: Matrix4.translationValues(0, isSelected ? -12 : 0, 0),
          decoration: BoxDecoration(
            color: effectiveFaceDown
                ? const Color(0xFFF6ECD6)
                : const Color(0xFFFAF4E6),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: showMatchCheckmark
                  ? const Color(0xFF34D399)
                  : (isSelected
                      ? ShayebColors.softGold
                      : (card?.isElShayeb == true && !effectiveFaceDown
                          ? ShayebColors.goldenAccent
                          : (effectiveFaceDown
                              ? const Color(0xFFD8C29B)
                              : const Color(0xFFDCC8A6)))),
              width: showMatchCheckmark ||
                      isSelected ||
                      (card?.isElShayeb == true && !effectiveFaceDown)
                  ? 2.4
                  : 1.25,
            ),
            boxShadow: [
              if (showMatchCheckmark)
                BoxShadow(
                  color: const Color(0xFF34D399).withValues(alpha: 0.45),
                  blurRadius: 12,
                  spreadRadius: 1,
                ),
              BoxShadow(
                color: Colors.black.withValues(alpha: isSelected ? 0.5 : 0.34),
                blurRadius: isSelected ? 14 : 6,
                offset: Offset(0, isSelected ? 6 : 3),
              ),
            ],
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8.5),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 270),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) =>
                      FadeTransition(opacity: animation, child: child),
                  child: effectiveFaceDown
                      ? CustomPaint(
                          key: const ValueKey('back'),
                          painter: _EgyptianCardBackPainter(highlight: isInteractive),
                        )
                      : KeyedSubtree(
                          key: ValueKey('face_${card!.id}'),
                          child: _buildCardFace(card!),
                        ),
                ),
              ),
              if (showMatchCheckmark && !effectiveFaceDown && card != null)
                Positioned(
                  top: 4,
                  right: 4,
                  child: CustomPaint(
                    key: ValueKey('card_match_check_${card!.id}'),
                    size: const Size(22, 22),
                    painter: const _VectorMatchCheckmarkPainter(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCardFace(PlayingCardModel c) {
    final suitColor =
        c.suit.isRed ? const Color(0xFFB82522) : const Color(0xFF1D372E);
    if (c.isElShayeb) {
      return Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFFFFDF6),
              Color(0xFFFDF0D5),
              Color(0xFFF4D498),
            ],
          ),
        ),
        padding: const EdgeInsets.all(5),
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _ElShayebCharacterFramePainter(),
              ),
            ),
            Align(
              alignment: Alignment.topRight,
              child: _cornerBadge('K', c.suit.symbol, ShayebColors.richRed),
            ),
            Align(
              alignment: Alignment.bottomLeft,
              child: Transform.rotate(
                angle: math.pi,
                child: _cornerBadge('K', c.suit.symbol, ShayebColors.richRed),
              ),
            ),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: (width * 0.54).clamp(32.0, 74.0),
                    height: (height * 0.45).clamp(34.0, 76.0),
                    child: CustomPaint(
                      painter: _ElShayebPortraitPainter(),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFB3251E), Color(0xFF8A1812)],
                      ),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: ShayebColors.goldenAccent,
                        width: 1.0,
                      ),
                    ),
                    child: Text(
                      'الشايب',
                      style: TextStyle(
                        color: ShayebColors.cardWhite,
                        fontSize: (width * 0.13).clamp(8.5, 13.0),
                        fontWeight: FontWeight.w900,
                        height: 1.1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Stack(
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: _cornerBadge(c.rank, c.suit.symbol, suitColor),
            ),
            Align(
              alignment: Alignment.bottomRight,
              child: Transform.rotate(
                angle: math.pi,
                child: _cornerBadge(c.rank, c.suit.symbol, suitColor),
              ),
            ),
            Center(
              child: Text(
                c.suit.symbol,
                style: TextStyle(
                  fontSize: width * 0.44,
                  color: suitColor,
                  height: 1.0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cornerBadge(String rank, String symbol, Color color) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          rank,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w900,
            color: color,
            height: 1.0,
          ),
        ),
        Text(
          symbol,
          style: TextStyle(
            fontSize: 11,
            color: color,
            height: 1.0,
          ),
        ),
      ],
    );
  }
}

/// Decorative gold & crimson inner royal frame for the King of Hearts (الشايب).
class _ElShayebCharacterFramePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final borderPaint = Paint()
      ..color = const Color(0xFFD7A84D).withValues(alpha: 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    final innerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(2, 2, size.width - 4, size.height - 4),
      const Radius.circular(7),
    );
    canvas.drawRRect(innerRect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Hand-crafted custom vector portrait of the elderly Egyptian "الشايب" (King of Hearts)
/// featuring a royal crimson Tarboush with a golden crown emblem, white eyebrows,
/// warm mischievous eyes, and a grand white handlebar mustache.
class _ElShayebPortraitPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.min(size.width, size.height) * 0.44;

    // 1. Golden halo medallion behind the character
    final medallionPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFFFE6A3),
          const Color(0xFFD7A84D).withValues(alpha: 0.35),
        ],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy + 2), radius: r * 1.08));
    canvas.drawCircle(Offset(cx, cy + 2), r * 1.05, medallionPaint);

    final ringPaint = Paint()
      ..color = const Color(0xFFB3251E)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawCircle(Offset(cx, cy + 2), r * 1.05, ringPaint);

    // 2. Warm face oval
    final faceRect = Rect.fromCenter(
      center: Offset(cx, cy + r * 0.14),
      width: r * 1.25,
      height: r * 1.35,
    );
    final skinPaint = Paint()..color = const Color(0xFFE5B181);
    canvas.drawOval(faceRect, skinPaint);

    // 3. Royal Egyptian Tarboush (Fez) + Golden Crown rim
    final tarboushPath = Path()
      ..moveTo(cx - r * 0.62, cy - r * 0.25)
      ..lineTo(cx - r * 0.46, cy - r * 0.95)
      ..quadraticBezierTo(cx, cy - r * 1.04, cx + r * 0.46, cy - r * 0.95)
      ..lineTo(cx + r * 0.62, cy - r * 0.25)
      ..close();
    final tarboushPaint = Paint()..color = const Color(0xFFA81D18);
    canvas.drawPath(tarboushPath, tarboushPaint);

    // Golden crown band on Tarboush
    final bandPaint = Paint()..color = const Color(0xFFE5B94E);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, cy - r * 0.28),
          width: r * 1.30,
          height: r * 0.22,
        ),
        const Radius.circular(3),
      ),
      bandPaint,
    );

    // Tiny crimson heart jewel in center of crown band
    final jewelPaint = Paint()..color = const Color(0xFFB3251E);
    canvas.drawCircle(Offset(cx, cy - r * 0.28), r * 0.08, jewelPaint);

    // 4. Expressive white eyebrows
    final hairPaint = Paint()
      ..color = const Color(0xFFFDFBF7)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (r * 0.14).clamp(1.6, 3.2);
    canvas.drawLine(
      Offset(cx - r * 0.38, cy - r * 0.03),
      Offset(cx - r * 0.14, cy - r * 0.08),
      hairPaint,
    );
    canvas.drawLine(
      Offset(cx + r * 0.14, cy - r * 0.08),
      Offset(cx + r * 0.38, cy - r * 0.03),
      hairPaint,
    );

    // 5. Eyes
    final eyePaint = Paint()..color = const Color(0xFF28180E);
    canvas.drawCircle(Offset(cx - r * 0.25, cy + r * 0.10), r * 0.09, eyePaint);
    canvas.drawCircle(Offset(cx + r * 0.25, cy + r * 0.10), r * 0.09, eyePaint);

    // 6. Grand white Egyptian handlebar mustache ("شنب المعلم الشايب")
    final mustachePath = Path()
      ..moveTo(cx, cy + r * 0.34)
      ..quadraticBezierTo(
        cx - r * 0.35,
        cy + r * 0.22,
        cx - r * 0.68,
        cy + r * 0.42,
      )
      ..quadraticBezierTo(
        cx - r * 0.35,
        cy + r * 0.56,
        cx,
        cy + r * 0.45,
      )
      ..quadraticBezierTo(
        cx + r * 0.35,
        cy + r * 0.56,
        cx + r * 0.68,
        cy + r * 0.42,
      )
      ..quadraticBezierTo(
        cx + r * 0.35,
        cy + r * 0.22,
        cx,
        cy + r * 0.34,
      )
      ..close();
    final mustacheFill = Paint()..color = const Color(0xFFFDFBF7);
    canvas.drawPath(mustachePath, mustacheFill);

    final mustacheStroke = Paint()
      ..color = const Color(0xFFB7AA98)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    canvas.drawPath(mustachePath, mustacheStroke);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _EgyptianCardBackPainter extends CustomPainter {
  const _EgyptianCardBackPainter({required this.highlight});
  final bool highlight;

  @override
  void paint(Canvas canvas, Size size) {
    // Ivory card paper margin matching Figma card backs
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFF6ECD6));

    final margin = size.width < 32 ? 2.0 : 3.8;
    final panelRect = Rect.fromLTWH(
      margin,
      margin,
      math.max(4.0, size.width - margin * 2),
      math.max(4.0, size.height - margin * 2),
    );
    final panelRRect = RRect.fromRectAndRadius(
      panelRect,
      Radius.circular(size.width < 32 ? 3 : 5),
    );

    canvas.save();
    canvas.clipRRect(panelRRect);

    // Rich forest-green base
    canvas.drawRect(
      panelRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: highlight
              ? const [Color(0xFF1E5D4D), Color(0xFF133E33)]
              : const [Color(0xFF174B3E), Color(0xFF10342A)],
        ).createShader(panelRect),
    );

    // Khayamiya diamond mosaic tiles in crimson & forest green
    final cell = (size.width / 3.4).clamp(6.0, 22.0);
    final cols = (panelRect.width / cell).ceil() + 1;
    final rows = (panelRect.height / cell).ceil() + 1;
    final crimsonFill = Paint()..color = const Color(0xFF8E1E1B);
    final creamLattice = Paint()
      ..color = const Color(0xFFEBD9B3).withValues(alpha: 0.48)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width < 32 ? 0.65 : 1.05;

    for (int r = -1; r < rows; r++) {
      for (int c = -1; c < cols; c++) {
        final cx = panelRect.left + (c + 0.5) * cell;
        final cy = panelRect.top + (r + 0.5) * cell;
        final diamond = Path()
          ..moveTo(cx, cy - cell * 0.48)
          ..lineTo(cx + cell * 0.48, cy)
          ..lineTo(cx, cy + cell * 0.48)
          ..lineTo(cx - cell * 0.48, cy)
          ..close();
        if ((r + c).isEven) {
          canvas.drawPath(diamond, crimsonFill);
        }
        canvas.drawPath(diamond, creamLattice);
      }
    }

    // Interlocking golden medallions centered on the card back
    final center = panelRect.center;
    final ringR = math.min(panelRect.width, panelRect.height) * 0.25;
    final goldRing = Paint()
      ..color = highlight
          ? const Color(0xFFFFD873)
          : const Color(0xFFE2B455).withValues(alpha: 0.92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width < 32 ? 1.1 : 1.8;

    canvas.drawCircle(center + Offset(-ringR * 0.34, -ringR * 0.22), ringR, goldRing);
    canvas.drawCircle(center + Offset(ringR * 0.34, ringR * 0.22), ringR, goldRing);
    canvas.drawCircle(
      center,
      ringR * 0.48,
      Paint()..color = const Color(0xFF184A3D).withValues(alpha: 0.85),
    );
    canvas.drawCircle(center, ringR * 0.48, goldRing);

    canvas.restore();

    // Crisp espresso & gold outline framing the Khayamiya panel
    canvas.drawRRect(
      panelRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width < 32 ? 0.8 : 1.25
        ..color = highlight
            ? const Color(0xFFFFD873)
            : const Color(0xFF241108),
    );
  }

  @override
  bool shouldRepaint(covariant _EgyptianCardBackPainter oldDelegate) =>
      oldDelegate.highlight != highlight;
}

/// Crisp geometric vector checkmark badge (no emojis) shown on matched pairs.
class _VectorMatchCheckmarkPainter extends CustomPainter {
  const _VectorMatchCheckmarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    canvas.drawCircle(
      center + const Offset(0, 1.2),
      radius,
      Paint()..color = Colors.black.withValues(alpha: 0.35),
    );
    canvas.drawCircle(
      center,
      radius - 0.5,
      Paint()..color = const Color(0xFF15803D),
    );
    canvas.drawCircle(
      center,
      radius - 0.5,
      Paint()
        ..color = const Color(0xFFF3D587)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    final tick = Path()
      ..moveTo(size.width * 0.28, size.height * 0.52)
      ..lineTo(size.width * 0.44, size.height * 0.68)
      ..lineTo(size.width * 0.74, size.height * 0.34);
    canvas.drawPath(
      tick,
      Paint()
        ..color = const Color(0xFFFFFDF7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
