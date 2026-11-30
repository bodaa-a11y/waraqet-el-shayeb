part of 'game_table_screen.dart';

class _BotMoveStatus extends StatelessWidget {
  const _BotMoveStatus({required this.cue, required this.reducedMotion});

  final BotCue cue;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    final cardCount = switch (cue.stage) {
      BotStage.hesitating || BotStage.drawing => 1,
      BotStage.discarding => 2,
      _ => 0,
    };
    final duration = switch (cue.stage) {
      BotStage.drawing => const Duration(milliseconds: 600),
      BotStage.discarding => const Duration(milliseconds: 800),
      _ => const Duration(milliseconds: 500),
    };
    return Semantics(
      liveRegion: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CafeAvatar(cue.actor.id, size: 32),
          const SizedBox(width: 7),
          Flexible(
            child: Text('${cue.actor.name} ${cue.stage.label}',
                style:
                    Cafe.text(13, color: Cafe.cream, weight: FontWeight.w700)),
          ),
          if (cardCount > 0) ...[
            const SizedBox(width: 8),
            TweenAnimationBuilder<double>(
              key: ValueKey((cue.actor.id, cue.stage)),
              duration: reducedMotion ? Duration.zero : duration,
              tween: Tween(begin: reducedMotion ? 1 : 0, end: 1),
              curve: Curves.easeInOutCubic,
              builder: (context, value, child) {
                final angle = cue.stage == BotStage.hesitating
                    ? (value < .5 ? value : 1 - value) * .24
                    : (1 - value) * -.2;
                return Transform.translate(
                  offset: Offset((1 - value) * (cardCount == 2 ? 18 : -12), 0),
                  child: Transform.rotate(angle: angle, child: child),
                );
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < cardCount; i++)
                    const SizedBox(
                        width: 19,
                        height: 30,
                        child: CafeImage(CafeArt.cardBack)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
