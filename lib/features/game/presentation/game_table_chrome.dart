part of 'game_table_screen.dart';

class _GameTopBar extends StatelessWidget {
  const _GameTopBar({
    required this.room,
    required this.theme,
    required this.remainingSecondsListenable,
    required this.hasTimer,
    required this.soundEnabled,
    required this.onToggleSound,
    required this.onLeave,
    required this.onChat,
    this.latencyMs,
  });

  final RoomStateModel room;
  final GameVisualTheme theme;
  final ValueListenable<int> remainingSecondsListenable;
  final bool hasTimer;
  final bool soundEnabled;
  final VoidCallback onToggleSound;
  final VoidCallback onLeave;
  final VoidCallback onChat;
  final int? latencyMs;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 5, 12, 6),
      child: Row(
        children: [
          ArtAction(
              label: 'سيب القعدة',
              art: CafeArt.back,
              dark: true,
              onTap: onLeave),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(room.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Cafe.text(15,
                        color: Cafe.cream, weight: FontWeight.w800)),
                Text('الجولة ${room.roundNumber} من ${room.totalRounds}',
                    style: Cafe.text(11, color: Cafe.lightMuted)),
              ],
            ),
          ),
          if (latencyMs != null)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: Cafe.panel,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: Cafe.copper.withValues(alpha: 0.45),
                ),
              ),
              child: Text(
                '${latencyMs}ms',
                textDirection: TextDirection.ltr,
                style: Cafe.text(
                  10.5,
                  color: Cafe.copper,
                  weight: FontWeight.w700,
                ),
              ),
            ),
          if (hasTimer)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: ValueListenableBuilder<int>(
                valueListenable: remainingSecondsListenable,
                builder: (_, secs, __) => Text(
                  '${secs}s',
                  textDirection: TextDirection.ltr,
                  style: Cafe.text(
                    12,
                    color: theme.goldColor,
                    weight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ArtAction(
              label: 'طريقة اللعب',
              art: CafeArt.help,
              dark: true,
              onTap: () {
                showCafeSheet(context, 'طريقة اللعب',
                    'نزّل الأزواج من نفس الرتبة. لما ييجي دورك، اسحب ورقة من اللاعب المحدد. لو ظهر زوج بعد السحب نزّله قبل ما الدور يعدّي.');
              }),
          const SizedBox(width: 3),
          ArtAction(
              label: soundEnabled ? 'كتم الصوت' : 'تشغيل الصوت',
              art: CafeArt.sound,
              dark: true,
              onTap: onToggleSound),
          const SizedBox(width: 3),
          ArtAction(
              label: 'شات القعدة',
              art: CafeArt.reaction,
              dark: true,
              onTap: onChat),
        ],
      ),
    );
  }
}

class _GameBanner extends StatelessWidget {
  const _GameBanner({required this.text, required this.onClose});
  final String text;
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        color: const Color(0xDE3D2A1B),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFE7BE70),
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
            InkWell(
              onTap: onClose,
              child: const Icon(Icons.close, color: Colors.white70, size: 17),
            ),
          ],
        ),
      );
}

class _GameBottomTipBar extends StatelessWidget {
  const _GameBottomTipBar({required this.theme});
  final GameVisualTheme theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF150903),
        border: Border(
          top: BorderSide(color: theme.goldColor.withValues(alpha: 0.25)),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 13,
            color: theme.goldColor.withValues(alpha: 0.78),
          ),
          const SizedBox(width: 6),
          const Flexible(
            child: Text(
              'كوّن أزواج من نفس الرقم، ومتخليش ورقة الشايب تفضل معاك!',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xB8F1DFC0),
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PracticeGuide extends StatelessWidget {
  const _PracticeGuide({required this.text, required this.onClose});

  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
              color: Cafe.panel, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              const CafeImage(CafeArt.hint, size: 28),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(text, style: Cafe.text(12, color: Cafe.cream))),
              TextButton(onPressed: onClose, child: const Text('إخفاء')),
            ],
          ),
        ),
      );
}
