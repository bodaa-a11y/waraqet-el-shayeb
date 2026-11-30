import 'dart:async';

import 'package:flutter/material.dart';

import '../../../localization/ar_eg_strings.dart';
import '../../../theme/cafe_style.dart';

class CreativeSplashScreen extends StatefulWidget {
  const CreativeSplashScreen({
    super.key,
    required this.onCompleted,
    this.reducedMotion = false,
    this.minimumDuration = const Duration(milliseconds: 900),
  });

  final VoidCallback onCompleted;
  final bool reducedMotion;
  final Duration minimumDuration;

  @override
  State<CreativeSplashScreen> createState() => _CreativeSplashScreenState();
}

class _CreativeSplashScreenState extends State<CreativeSplashScreen> {
  Timer? _finish;

  @override
  void initState() {
    super.initState();
    _finish = Timer(
      widget.minimumDuration,
      widget.onCompleted,
    );
  }

  @override
  void dispose() {
    _finish?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Cafe.night,
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TweenAnimationBuilder<double>(
                  duration: widget.reducedMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 240),
                  tween: Tween(begin: .92, end: 1),
                  curve: Curves.easeOutCubic,
                  builder: (context, scale, child) =>
                      Transform.scale(scale: scale, child: child),
                  child: const BrandLogoBadge(size: 150),
                ),
                const SizedBox(height: 14),
                const Text(ArEgStrings.gameTitle,
                    style: TextStyle(
                      fontFamily: 'ArefRuqaa',
                      color: Cafe.cream,
                      fontSize: 47,
                      fontWeight: FontWeight.w700,
                    )),
                const SizedBox(height: 15),
                const SizedBox(
                  width: 27,
                  height: 27,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Cafe.copper,
                    semanticsLabel: 'بنجهز القعدة',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class BrandLogoBadge extends StatelessWidget {
  const BrandLogoBadge({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Transform.rotate(
                angle: -.21,
                child: SizedBox(
                  width: size * .57,
                  height: size * .84,
                  child: const CafeImage(CafeArt.cardBack),
                )),
            Transform.translate(
              offset: Offset(size * .16, -size * .03),
              child: Transform.rotate(
                  angle: .17,
                  child: SizedBox(
                    width: size * .59,
                    height: size * .85,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Cafe.paper,
                        borderRadius: BorderRadius.circular(size * .055),
                        border: Border.all(color: Cafe.copper),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: CafeImage(CafeArt.shayeb),
                      ),
                    ),
                  )),
            ),
          ],
        ),
      );
}
