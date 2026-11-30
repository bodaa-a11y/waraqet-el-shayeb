import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../domain/game_visual_theme.dart';

/// A fully opaque, illustrated playable surface matching the Figma wooden
/// Egyptian café tabletop ("قهوة البلد") and emerald oval felt ("ليالي النيل").
class CinematicTableSurface extends StatelessWidget {
  const CinematicTableSurface({
    super.key,
    required this.theme,
    required this.child,
    this.highlightTurn = false,
    this.reducedMotion = false,
  });

  final GameVisualTheme theme;
  final Widget child;
  final bool highlightTurn;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    final outerRadius = theme.isFelt ? 110.0 : 24.0;
    return AnimatedContainer(
      key: const Key('cinematic_table'),
      duration:
          reducedMotion ? Duration.zero : const Duration(milliseconds: 400),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(outerRadius),
        boxShadow: [
          BoxShadow(
            blurRadius: highlightTurn ? 34 : 22,
            spreadRadius: highlightTurn ? 4 : 1,
            color: highlightTurn
                ? theme.goldColor.withValues(alpha: 0.36)
                : Colors.black87,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(outerRadius),
        child: CustomPaint(
          painter: _TablePainting(theme: theme, highlightTurn: highlightTurn),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _TablePainting extends CustomPainter {
  _TablePainting({required this.theme, required this.highlightTurn});
  final GameVisualTheme theme;
  final bool highlightTurn;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;

    if (theme.isFelt) {
      _paintNileFeltTable(canvas, size, rect);
      _drawTeaGlass(
        canvas,
        Offset(size.width * 0.12, size.height * 0.78),
        math.min(size.width, size.height) * 0.095,
      );
      return;
    }

    _paintFigmaCafeWoodTable(canvas, size, rect);
  }

  void _paintNileFeltTable(Canvas canvas, Size size, Rect rect) {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF9E6838), Color(0xFF563019), Color(0xFF27170E)],
          stops: [0.0, 0.55, 1.0],
        ).createShader(rect),
    );
    _drawWoodGrain(canvas, size, plankSpacing: 0);

    final rim = Rect.fromLTWH(12, 11, size.width - 24, size.height - 22);
    canvas.drawOval(rim, Paint()..color = const Color(0xFF1B120E));
    final feltRect = rim.deflate(10);
    canvas.drawOval(
      feltRect,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFF793e52), Color(0xFF4c2839), Color(0xFF4c2839)],
          stops: [0, 0.6, 1],
        ).createShader(feltRect),
    );
    canvas.drawOval(
      feltRect.deflate(2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = highlightTurn ? 3.2 : 2.3
        ..color = theme.goldColor.withValues(alpha: highlightTurn ? 1 : 0.82),
    );
    canvas.drawOval(
      feltRect.deflate(7),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = theme.goldColor.withValues(alpha: 0.35),
    );
    _drawSeal(canvas, size, 0.12);
  }

  void _paintFigmaCafeWoodTable(Canvas canvas, Size size, Rect rect) {
    // 1. Dark espresso café outer wooden frame (#261108)
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2C150A), Color(0xFF1E0D05), Color(0xFF281207)],
        ).createShader(rect),
    );

    // Outer crisp thin gold border
    final outerBorderRect =
        RRect.fromRectAndRadius(rect.deflate(1.2), const Radius.circular(23));
    canvas.drawRRect(
      outerBorderRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = highlightTurn ? 2.4 : 1.5
        ..color = theme.goldColor.withValues(alpha: highlightTurn ? 1.0 : 0.78),
    );

    // 2. Inner warm wooden café tabletop inset by 8px
    final tableRect = rect.deflate(8);
    final innerRRect =
        RRect.fromRectAndRadius(tableRect, const Radius.circular(18));

    canvas.save();
    canvas.clipRRect(innerRRect);

    // Radial warm wooden spotlight shading matching Figma
    canvas.drawRect(
      tableRect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0.0, -0.05),
          radius: 0.95,
          colors: [
            Color(0xFF8B4C23),
            Color(0xFF723A19),
            Color(0xFF562910),
          ],
          stops: [0.0, 0.56, 1.0],
        ).createShader(tableRect),
    );

    // Horizontal plank seams every ~22px + subtle grain
    _drawWoodGrain(canvas, size, plankSpacing: 22.0, originRect: tableRect);

    // Subtle inner etched rectangle outline (Figma inlay detail)
    if (tableRect.width > 200 && tableRect.height > 140) {
      final inlayRect = Rect.fromLTRB(
        tableRect.left + tableRect.width * 0.16,
        tableRect.top + tableRect.height * 0.15,
        tableRect.right - tableRect.width * 0.16,
        tableRect.bottom - tableRect.height * 0.15,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(inlayRect, const Radius.circular(8)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..color = const Color(0xFFF6DFB0).withValues(alpha: 0.10),
      );
    }

    // Center faint geometric seal
    _drawSeal(canvas, size, 0.055);

    // Scalloped triangle trim along top & bottom inner edges
    _drawScallopTrim(canvas, tableRect);

    // Khayamiya geometric corner strips (Top-Right & Bottom-Left)
    if (tableRect.width >= 180 && tableRect.height >= 130) {
      final stripW = math.min(tableRect.width * 0.15, 118.0);
      final stripH = math.min(tableRect.height * 0.085, 34.0);
      if (stripW >= 42 && stripH >= 14) {
        _drawKhayamiyaStrip(
          canvas,
          Rect.fromLTWH(
            tableRect.right - stripW - 14,
            tableRect.top + 8,
            stripW,
            stripH,
          ),
        );
        _drawKhayamiyaStrip(
          canvas,
          Rect.fromLTWH(
            tableRect.left + 14,
            tableRect.bottom - stripH - 8,
            stripW,
            stripH,
          ),
        );
      }
    }

    // Bottom-left classic Egyptian tea glass & bottom-right Domino tiles
    if (tableRect.width >= 240 && tableRect.height >= 170) {
      final propScale = math.min(tableRect.width, tableRect.height) * 0.092;
      _drawTeaGlass(
        canvas,
        Offset(
          tableRect.left + tableRect.width * 0.115,
          tableRect.bottom - tableRect.height * 0.21,
        ),
        propScale.clamp(12.0, 28.0),
      );
      _drawDominoPair(
        canvas,
        Offset(
          tableRect.right - tableRect.width * 0.105,
          tableRect.bottom - tableRect.height * 0.175,
        ),
        (propScale * 0.85).clamp(11.0, 24.0),
      );
    }

    canvas.restore();

    // Inner thin gold border matching Figma double-line trim
    canvas.drawRRect(
      innerRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = highlightTurn ? 2.0 : 1.25
        ..color =
            theme.goldColor.withValues(alpha: highlightTurn ? 0.96 : 0.82),
    );
  }

  void _drawWoodGrain(
    Canvas canvas,
    Size s, {
    required double plankSpacing,
    Rect? originRect,
  }) {
    final bounds = originRect ?? (Offset.zero & s);

    if (plankSpacing > 0) {
      final seamShadow = Paint()
        ..color = const Color(0xFF1A0902).withValues(alpha: 0.26)
        ..strokeWidth = 1.0;
      final seamHighlight = Paint()
        ..color = const Color(0xFFFFD49A).withValues(alpha: 0.085)
        ..strokeWidth = 0.7;

      for (double y = bounds.top + plankSpacing;
          y < bounds.bottom - 4;
          y += plankSpacing) {
        canvas.drawLine(
          Offset(bounds.left, y),
          Offset(bounds.right, y),
          seamShadow,
        );
        canvas.drawLine(
          Offset(bounds.left, y + 1.1),
          Offset(bounds.right, y + 1.1),
          seamHighlight,
        );
      }
    }

    // Subtle organic wood fiber waves (deterministic)
    for (int i = 0; i < 48; i++) {
      final y = bounds.top + ((i * 37.3) % 100) / 100 * bounds.height;
      final amp = (i % 6 + 1.5) * 0.8;
      final path = Path()..moveTo(bounds.left, y);
      path.cubicTo(
        bounds.left + bounds.width * 0.28,
        y + amp,
        bounds.left + bounds.width * 0.72,
        y - amp,
        bounds.right,
        y + amp * 0.4,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = (i.isEven ? Colors.black : const Color(0xFFFFCB7D))
              .withValues(alpha: i.isEven ? 0.065 : 0.032)
          ..strokeWidth = i % 4 == 0 ? 1.5 : 0.65
          ..style = PaintingStyle.stroke,
      );
    }
  }

  void _drawScallopTrim(Canvas canvas, Rect tableRect) {
    final triPaint = Paint()
      ..color = const Color(0xFF9B5322).withValues(alpha: 0.52)
      ..style = PaintingStyle.fill;
    const step = 18.0;
    const triW = 7.0;
    const triH = 6.0;

    for (double x = tableRect.left + 20; x < tableRect.right - 20; x += step) {
      final topTri = Path()
        ..moveTo(x - triW / 2, tableRect.top + 3)
        ..lineTo(x + triW / 2, tableRect.top + 3)
        ..lineTo(x, tableRect.top + 3 + triH)
        ..close();
      canvas.drawPath(topTri, triPaint);

      final bottomTri = Path()
        ..moveTo(x - triW / 2, tableRect.bottom - 3)
        ..lineTo(x + triW / 2, tableRect.bottom - 3)
        ..lineTo(x, tableRect.bottom - 3 - triH)
        ..close();
      canvas.drawPath(bottomTri, triPaint);
    }
  }

  void _drawKhayamiyaStrip(Canvas canvas, Rect stripRect) {
    // Drop shadow behind corner Khayamiya fabric ribbon
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          stripRect.shift(const Offset(0, 2)), const Radius.circular(3)),
      Paint()..color = Colors.black.withValues(alpha: 0.35),
    );

    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(stripRect, const Radius.circular(3)),
    );

    // Base warm crimson fabric
    canvas.drawRect(stripRect, Paint()..color = const Color(0xFF9A221E));

    final tileCount = math.max(3, (stripRect.width / stripRect.height).round());
    final tileW = stripRect.width / tileCount;
    final tileH = stripRect.height;

    final tealPaint = Paint()..color = const Color(0xFF793e52);
    final creamPaint = Paint()..color = const Color(0xFFF4E6C4);
    final crimsonPaint = Paint()..color = const Color(0xFF9A221E);
    final goldStroke = Paint()
      ..color = const Color(0xFFE2B455)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25;

    for (int i = 0; i < tileCount; i++) {
      final cx = stripRect.left + (i + 0.5) * tileW;
      final cy = stripRect.center.dy;
      final hw = tileW * 0.48;
      final hh = tileH * 0.46;

      // Outer cream diamond
      final outer = Path()
        ..moveTo(cx, cy - hh)
        ..lineTo(cx + hw, cy)
        ..lineTo(cx, cy + hh)
        ..lineTo(cx - hw, cy)
        ..close();
      canvas.drawPath(outer, creamPaint);

      // Inner alternating teal / crimson diamond
      final inner = Path()
        ..moveTo(cx, cy - hh * 0.68)
        ..lineTo(cx + hw * 0.68, cy)
        ..lineTo(cx, cy + hh * 0.68)
        ..lineTo(cx - hw * 0.68, cy)
        ..close();
      canvas.drawPath(inner, i.isEven ? tealPaint : crimsonPaint);

      // Center golden rosette dot
      canvas.drawCircle(
        Offset(cx, cy),
        math.min(hw, hh) * 0.36,
        Paint()..color = const Color(0xFF201008),
      );
      canvas.drawCircle(
        Offset(cx, cy),
        math.min(hw, hh) * 0.36,
        goldStroke,
      );
    }

    canvas.restore();

    // Fine gold & dark fabric trim
    canvas.drawRRect(
      RRect.fromRectAndRadius(stripRect, const Radius.circular(3)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = const Color(0xFFE2B455).withValues(alpha: 0.72),
    );
  }

  void _drawSeal(Canvas canvas, Size s, double opacity) {
    final center = Offset(s.width / 2, s.height / 2);
    final paint = Paint()
      ..color = theme.goldColor.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final size = math.min(s.width, s.height);
    canvas.drawCircle(center, size * 0.2, paint);
    canvas.drawCircle(center, size * 0.17, paint);
    final path = Path();
    for (var i = 0; i < 16; i++) {
      final angle = i * math.pi / 8 - math.pi / 2;
      final radius = i.isEven ? size * 0.16 : size * 0.08;
      final point = center + Offset(math.cos(angle), math.sin(angle)) * radius;
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  void _drawTeaGlass(Canvas canvas, Offset center, double radius) {
    if (radius < 8) return;
    // Soft table shadow under saucer
    canvas.drawOval(
      Rect.fromCenter(
        center: center + Offset(0, radius * 1.06),
        width: radius * 3.0,
        height: radius * 0.72,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.34),
    );
    // Golden café saucer with concentric rim
    canvas.drawOval(
      Rect.fromCenter(
        center: center + Offset(0, radius * 0.92),
        width: radius * 2.85,
        height: radius * 0.65,
      ),
      Paint()..color = const Color(0xFFD9AE62),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: center + Offset(0, radius * 0.90),
        width: radius * 2.15,
        height: radius * 0.44,
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xFF9E6E27),
    );

    // Glass silhouette + deep amber tea
    final glass = Path()
      ..moveTo(center.dx - radius * 0.78, center.dy - radius * 0.96)
      ..lineTo(center.dx - radius * 0.52, center.dy + radius * 0.74)
      ..quadraticBezierTo(
        center.dx,
        center.dy + radius * 0.96,
        center.dx + radius * 0.52,
        center.dy + radius * 0.74,
      )
      ..lineTo(center.dx + radius * 0.78, center.dy - radius * 0.96)
      ..close();
    canvas.drawPath(glass, Paint()..color = const Color(0xDD7E1F14));

    // Angled metal tea spoon resting inside
    canvas.drawLine(
      Offset(center.dx + radius * 0.12, center.dy + radius * 0.55),
      Offset(center.dx + radius * 0.85, center.dy - radius * 1.25),
      Paint()
        ..color = const Color(0xFFE5DFD3)
        ..strokeWidth = (radius * 0.14).clamp(1.5, 3.0)
        ..strokeCap = StrokeCap.round,
    );

    // Glass rim + specular highlight streak
    canvas.drawPath(
      glass,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = const Color(0xE0FFF4DA),
    );
    canvas.drawLine(
      Offset(center.dx - radius * 0.54, center.dy - radius * 0.72),
      Offset(center.dx - radius * 0.36, center.dy + radius * 0.52),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.42)
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: center + Offset(0, -radius * 0.96),
        width: radius * 1.56,
        height: radius * 0.30,
      ),
      Paint()..color = const Color(0xB8F0CFA0),
    );
  }

  void _drawDominoPair(Canvas canvas, Offset center, double scale) {
    if (scale < 8) return;
    final tileW = scale * 0.82;
    final tileH = scale * 1.68;

    void paintTile(Offset pos, double angle, int topPips, int bottomPips) {
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(angle);

      final rect = Rect.fromCenter(
        center: Offset.zero,
        width: tileW,
        height: tileH,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            rect.shift(const Offset(1.5, 2.5)), const Radius.circular(3)),
        Paint()..color = Colors.black.withValues(alpha: 0.36),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()..color = const Color(0xFFF5EBD4),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..color = const Color(0xFFCBB894),
      );

      // Center divider line
      canvas.drawLine(
        Offset(-tileW * 0.36, 0),
        Offset(tileW * 0.36, 0),
        Paint()
          ..color = const Color(0xFF472D1B)
          ..strokeWidth = 0.9,
      );

      final pipPaint = Paint()..color = const Color(0xFF28160C);
      final pipR = (tileW * 0.11).clamp(1.0, 2.1);

      void drawPips(double yMid, int count) {
        if (count == 1 || count == 3) {
          canvas.drawCircle(Offset(0, yMid), pipR, pipPaint);
        }
        if (count >= 2) {
          canvas.drawCircle(
            Offset(-tileW * 0.22, yMid - tileH * 0.11),
            pipR,
            pipPaint,
          );
          canvas.drawCircle(
            Offset(tileW * 0.22, yMid + tileH * 0.11),
            pipR,
            pipPaint,
          );
        }
      }

      drawPips(-tileH * 0.24, topPips);
      drawPips(tileH * 0.24, bottomPips);
      canvas.restore();
    }

    paintTile(center + Offset(-tileW * 0.55, 1), -0.56, 2, 1);
    paintTile(center + Offset(tileW * 0.52, -2), 0.28, 3, 2);
  }

  @override
  bool shouldRepaint(covariant _TablePainting old) =>
      old.theme != theme || old.highlightTurn != highlightTurn;
}
