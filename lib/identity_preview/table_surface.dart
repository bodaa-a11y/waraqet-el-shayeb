import 'package:flutter/material.dart';

import 'style.dart';

typedef PreviewSeat = ({String name, int count, bool ready, bool target});

class IdentityTableSurface extends StatelessWidget {
  const IdentityTableSurface({
    super.key,
    required this.players,
    required this.pairCount,
    required this.onDraw,
    required this.compact,
    this.drawCount,
    this.drawnIndex,
  });

  /// Seats receive counts and readiness only. Opponent cards always use the same back.
  final List<PreviewSeat> players;
  final int pairCount;
  final int? drawCount;
  final int? drawnIndex;
  final ValueChanged<int> onDraw;
  final bool compact;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: compact ? 294 : 390,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final height = constraints.maxHeight;
            const seatWidth = 77.0;
            final seats = switch (players.length) {
              1 => [const Alignment(0, -.98)],
              2 => [const Alignment(.86, -.62), const Alignment(-.86, -.62)],
              3 => [
                  const Alignment(0, -.98),
                  const Alignment(.95, -.36),
                  const Alignment(-.95, -.36)
                ],
              4 => [
                  const Alignment(.49, -.97),
                  const Alignment(-.49, -.97),
                  const Alignment(.96, -.15),
                  const Alignment(-.96, -.15)
                ],
              _ => [
                  const Alignment(0, -.98),
                  const Alignment(.67, -.73),
                  const Alignment(-.67, -.73),
                  const Alignment(.96, 0),
                  const Alignment(-.96, 0)
                ],
            };
            return Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                const Positioned.fill(
                  top: 30,
                  bottom: 9,
                  child: CafeImage(CafeArt.table, fit: BoxFit.fill),
                ),
                Positioned(
                  top: height * (drawCount == null ? .48 : .54),
                  child: drawCount != null
                      ? _DrawCards(count: drawCount!, onDraw: onDraw)
                      : _PairPile(
                          pairCount: pairCount, hasDrawn: drawnIndex != null),
                ),
                for (final (index, player) in players.indexed)
                  Align(
                      alignment: seats[index],
                      child: SizedBox(
                        width: seatWidth,
                        child: _Seat(player: player),
                      )),
                Positioned(
                  bottom: 5,
                  child: _StatusCapsule(
                    text: drawCount == null && drawnIndex == null
                        ? '${players.where((player) => player.ready).length} من ${players.length + 1} جاهزين'
                        : 'مع اتجاه الساعة',
                  ),
                ),
              ],
            );
          },
        ),
      );
}

class _Seat extends StatelessWidget {
  const _Seat({required this.player});

  final PreviewSeat player;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '${player.name}، ${player.count} ورقة'
            '${player.target ? '، اسحب من هنا' : player.ready ? '، جاهز' : '، بينزّل'}',
        container: true,
        excludeSemantics: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: player.target ? Cafe.wine : Cafe.panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: player.target ? Cafe.copper : const Color(0xFF72505B),
              width: player.target ? 1.6 : 1,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CafeImage(
                    player.name == 'كريم' ? CafeArt.friends : CafeArt.profile,
                    size: 24),
                Text(player.name,
                    style: Cafe.text(12,
                        color: Cafe.cream, weight: FontWeight.w800)),
                Text('${player.count} ورقة',
                    style: Cafe.text(10, color: Cafe.lightMuted)),
                Text(
                    player.target
                        ? 'اسحب منه'
                        : player.ready
                            ? 'جاهز'
                            : 'بينزّل',
                    style: Cafe.text(9,
                        color: Cafe.copper, weight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      );
}

class _DrawCards extends StatelessWidget {
  const _DrawCards({required this.count, required this.onDraw});

  final int count;
  final ValueChanged<int> onDraw;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var index = 0; index < count; index++)
                Semantics(
                  button: true,
                  label: 'اسحب الورقة ${index + 1}',
                  child: InkWell(
                    onTap: () => onDraw(index),
                    borderRadius: BorderRadius.circular(6),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 2),
                      child: SizedBox(
                          width: 44,
                          height: 61,
                          child: CafeImage(CafeArt.cardBack)),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text('ورق كريم',
              style: Cafe.text(11, color: Cafe.cream, weight: FontWeight.w700)),
        ],
      );
}

class _PairPile extends StatelessWidget {
  const _PairPile({required this.pairCount, required this.hasDrawn});

  final int pairCount;
  final bool hasDrawn;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 88,
            height: 52,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Transform.rotate(
                  angle: -.21,
                  child: Container(
                    width: 43,
                    height: 49,
                    transform: Matrix4.translationValues(-8, 0, 0),
                    child: const CafeImage(CafeArt.cardBack),
                  ),
                ),
                Transform.rotate(
                  angle: .18,
                  child: Container(
                    width: 43,
                    height: 49,
                    transform: Matrix4.translationValues(8, 0, 0),
                    child: const CafeImage(CafeArt.cardBack),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(hasDrawn ? 'تم السحب' : 'كومة الأزواج',
              style: Cafe.text(
                12,
                color: Cafe.cream,
                weight: FontWeight.w700,
              )),
          if (!hasDrawn)
            Text('$pairCount أزواج نزلت',
                style: Cafe.text(10, color: Cafe.lightMuted)),
        ],
      );
}

class _StatusCapsule extends StatelessWidget {
  const _StatusCapsule({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        decoration: BoxDecoration(
          color: Cafe.panel,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFF76545D)),
        ),
        child: Text(text,
            style:
                Cafe.text(11, color: Cafe.lightMuted, weight: FontWeight.w700)),
      );
}
