import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../cards/domain/playing_card.dart';
import '../../cards/presentation/cafe_card_face.dart';
import '../../music/presentation/qada_music_player.dart';
import '../../../theme/cafe_style.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.onCreateRoom,
    required this.onJoinByCode,
    required this.onBrowsePublicRooms,
    required this.onStartQuickPractice,
    required this.onOpenHowToPlay,
    required this.onOpenChallenges,
    required this.onOpenSettings,
    required this.onEditProfile,
    this.onGameSelection,
  });

  final VoidCallback onCreateRoom;
  final VoidCallback onJoinByCode;
  final VoidCallback onBrowsePublicRooms;
  final VoidCallback onStartQuickPractice;
  final VoidCallback onOpenHowToPlay;
  final VoidCallback onOpenChallenges;
  final VoidCallback onOpenSettings;
  final VoidCallback onEditProfile;
  final VoidCallback? onGameSelection;

  void _openOnlineMenu(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Cafe.cream,
      showDragHandle: true,
      builder: (sheetContext) {
        void go(VoidCallback action) {
          Navigator.pop(sheetContext);
          action();
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ModeTile(
                    art: CafeArt.rooms,
                    title: 'اعمل غرفة',
                    subtitle: 'اختار قواعد القعدة وابعث الكود',
                    primary: true,
                    onTap: () => go(onCreateRoom)),
                const SizedBox(height: 8),
                _ModeTile(
                    art: CafeArt.friends,
                    title: 'ادخل بكود',
                    subtitle: 'انضم لقعدة صاحبك',
                    onTap: () => go(onJoinByCode)),
                const SizedBox(height: 8),
                _ModeTile(
                    art: CafeArt.link,
                    title: 'القعدات المفتوحة',
                    subtitle: 'شوف الغرف المتاحة',
                    onTap: () => go(onBrowsePublicRooms)),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Cafe.cream,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 550),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
                  child: Row(
                    children: [
                      const CafeMark(),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'ورقة الشايب',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Cafe.text(
                            19,
                            weight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (onGameSelection case final select?)
                        ArtAction(
                            label: 'اختيار الألعاب',
                            art: CafeArt.cards,
                            onTap: select),
                      ArtAction(
                        label: 'راديو القعدة',
                        art: CafeArt.radio,
                        onTap: () => showQadaMusicSheet(context),
                      ),
                      const SizedBox(width: 6),
                      ArtAction(
                        label: 'الإعدادات',
                        art: CafeArt.settings,
                        onTap: onOpenSettings,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                    children: [
                      const _HomeHero(),
                      const SizedBox(height: 21),
                      Text('اختار القعدة',
                          style: Cafe.text(
                            19,
                            weight: FontWeight.w800,
                          )),
                      const SizedBox(height: 10),
                      _ModeTile(
                        art: CafeArt.rooms,
                        title: 'العب أونلاين',
                        subtitle: 'اعمل غرفة أو ادخل بكود',
                        primary: true,
                        onTap: () => _openOnlineMenu(context),
                      ),
                      const SizedBox(height: 10),
                      _ModeTile(
                        art: CafeArt.cards,
                        title: 'تمرّن مع الكمبيوتر',
                        subtitle: 'اتدرّب على تنزيل الأزواج',
                        onTap: onStartQuickPractice,
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          onPressed: onOpenHowToPlay,
                          style:
                              TextButton.styleFrom(foregroundColor: Cafe.wine),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CafeImage(CafeArt.help, size: 25),
                              SizedBox(width: 7),
                              Text('اتعلّم اللعب'),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                _HomeNav(
                  onOpen: (label) {
                    switch (label) {
                      case 'الغرف':
                        _openOnlineMenu(context);
                      case 'التحديات':
                        onOpenChallenges();
                      case 'حسابي':
                        onEditProfile();
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeHero extends StatelessWidget {
  const _HomeHero();

  @override
  Widget build(BuildContext context) {
    final roomy = MediaQuery.sizeOf(context).height >= 780;
    final inset = roomy ? 41.0 : 25.0;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Cafe.deep,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFF8A5662)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 340;
          return Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: _HeroInlay()),
                ),
              ),
              Positioned(
                left: compact ? 5 : 10,
                top: 25,
                bottom: 25,
                width: compact ? 143 : 161,
                child: const ExcludeSemantics(child: _HeroCards()),
              ),
              Padding(
                padding:
                    EdgeInsets.fromLTRB(compact ? 137 : 157, inset, 19, inset),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('لعبة الكوتشينة المصرية',
                        style: Cafe.text(
                          compact ? 10 : 11,
                          color: Cafe.copper,
                          weight: FontWeight.w700,
                        )),
                    const SizedBox(height: 8),
                    Text('ورقة\nالشايب',
                        style: TextStyle(
                          fontFamily: 'ArefRuqaa',
                          color: Cafe.cream,
                          fontWeight: FontWeight.w700,
                          fontSize: compact ? 45 : (roomy ? 58 : 53),
                          height: 1.02,
                        )),
                    const SizedBox(height: 14),
                    Text('نزّل الأزواج وسيب\nالشايب لغيرك.',
                        style: Cafe.text(
                          13,
                          color: Cafe.lightMuted,
                          height: 1.55,
                        )),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _HeroCards extends StatelessWidget {
  const _HeroCards();

  @override
  Widget build(BuildContext context) => Center(
        child: FittedBox(
          child: SizedBox(
            width: 155,
            height: 174,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  left: 10,
                  top: 18,
                  child: Transform.rotate(
                    angle: -math.pi / 9,
                    child: const SizedBox(
                      width: 83,
                      height: 122,
                      child: CafeImage(CafeArt.cardBack),
                    ),
                  ),
                ),
                Positioned(
                  left: 52,
                  top: 16,
                  child: Transform.rotate(
                    angle: math.pi / 13,
                    child: const CafeCardFace(
                      width: 88,
                      card: PlayingCardModel(
                          id: 'K:hearts', rank: 'K', suit: CardSuit.hearts),
                      elevation: true,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _HeroInlay extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(8),
      const Radius.circular(18),
    );
    final stroke = Paint()
      ..color = const Color(0xFF9A6568)
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;
    canvas.drawRRect(frame, stroke);
    final center = Offset(size.width * .25, size.height * .52);
    for (final radius in [54.0, 76.0, 98.0]) {
      canvas.drawCircle(
          center, radius, stroke..color = const Color(0xFF714657));
    }
    for (final point in [const Offset(21, 24), Offset(21, size.height - 25)]) {
      canvas.drawPath(
        Path()
          ..moveTo(point.dx, point.dy - 4)
          ..lineTo(point.dx + 4, point.dy)
          ..lineTo(point.dx, point.dy + 4)
          ..lineTo(point.dx - 4, point.dy)
          ..close(),
        Paint()..color = Cafe.copper,
      );
    }
  }

  @override
  bool shouldRepaint(_HeroInlay oldDelegate) => false;
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    required this.art,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.primary = false,
  });

  final CafeArt art;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) => Material(
        color: primary ? Cafe.wine : Cafe.paper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(17),
          side:
              BorderSide(color: primary ? const Color(0xFF85465A) : Cafe.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(17),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            child: Row(
              children: [
                Container(
                  height: 46,
                  width: 46,
                  decoration: BoxDecoration(
                    color: primary ? Cafe.deep : Cafe.cream,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(child: CafeImage(art, size: 34)),
                ),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: Cafe.text(16,
                            color: primary ? Cafe.cream : Cafe.ink,
                            weight: FontWeight.w800)),
                    Text(subtitle,
                        style: Cafe.text(12,
                            color: primary ? Cafe.lightMuted : Cafe.muted)),
                  ],
                )),
                const RotatedBox(
                    quarterTurns: 2, child: CafeImage(CafeArt.back, size: 24)),
              ],
            ),
          ),
        ),
      );
}

class _HomeNav extends StatelessWidget {
  const _HomeNav({required this.onOpen});

  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    const items = [
      (CafeArt.coffee, 'القعدة'),
      (CafeArt.rooms, 'الغرف'),
      (CafeArt.trophy, 'التحديات'),
      (CafeArt.profile, 'حسابي'),
    ];

    return Container(
      decoration: const BoxDecoration(
        color: Cafe.paper,
        border: Border(top: BorderSide(color: Cafe.line)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
      child: Row(
        children: [
          for (final (art, label) in items)
            Expanded(
              child: Semantics(
                selected: art == CafeArt.coffee,
                button: true,
                child: InkWell(
                  onTap: () {
                    if (art != CafeArt.coffee) onOpen(label);
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 42,
                          height: 30,
                          decoration: BoxDecoration(
                            color: art == CafeArt.coffee
                                ? Cafe.deep
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Center(child: CafeImage(art, size: 24)),
                        ),
                        const SizedBox(height: 3),
                        Text(label,
                            style: Cafe.text(11,
                                color: Cafe.wine,
                                weight: art == CafeArt.coffee
                                    ? FontWeight.w800
                                    : FontWeight.w500)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
