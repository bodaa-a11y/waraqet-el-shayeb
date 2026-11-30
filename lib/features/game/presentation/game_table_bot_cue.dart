part of 'game_table_screen.dart';

class _BotMoveStatus extends StatelessWidget {
  const _BotMoveStatus({required this.cue, required this.reducedMotion});

  final BotCue cue;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CafeAvatar(cue.actor.id, size: 32),
            const SizedBox(width: 7),
            Flexible(
              child: Text('${cue.actor.name} ${cue.stage.label}',
                  style: Cafe.text(13,
                      color: Cafe.cream, weight: FontWeight.w700)),
            ),
            if (cue.stage == BotStage.hesitating) ...[
              const SizedBox(width: 8),
              TweenAnimationBuilder<double>(
                key: ValueKey(cue.actor.id),
                duration: reducedMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 500),
                tween: Tween(begin: 0, end: 1),
                builder: (context, value, child) {
                  final sway = (value < .5 ? value : 1 - value) * .28;
                  return Transform.rotate(angle: sway, child: child);
                },
                child: const SizedBox(
                    width: 19, height: 30, child: CafeImage(CafeArt.cardBack)),
              ),
            ],
          ],
        ),
      );
}

class _BotCardFlight extends StatelessWidget {
  const _BotCardFlight({
    super.key,
    required this.start,
    required this.end,
    required this.discarding,
  });

  final Alignment start;
  final Alignment end;
  final bool discarding;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: TweenAnimationBuilder<double>(
          duration: discarding ? botDiscardDuration : botDrawDuration,
          tween: Tween(begin: 0, end: 1),
          curve: Curves.easeInOutCubic,
          builder: (context, progress, child) => Opacity(
            opacity: (4 - 3.3 * progress).clamp(0.0, 1.0),
            child: Align(
              alignment: Alignment.lerp(start, end, progress)!,
              child: Transform.translate(
                offset: Offset(0, -48 * progress * (1 - progress)),
                child:
                    Transform.rotate(angle: .20 * (1 - progress), child: child),
              ),
            ),
          ),
          child: SizedBox(
            width: discarding ? 64 : 46,
            height: 65,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (discarding)
                  Transform.translate(
                      offset: const Offset(12, 2),
                      child: Transform.rotate(angle: .14, child: _back)),
                _back,
              ],
            ),
          ),
        ),
      );

  static const _back =
      SizedBox(width: 43, height: 60, child: CafeImage(CafeArt.cardBack));
}
