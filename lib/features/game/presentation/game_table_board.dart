part of 'game_table_screen.dart';

class _OpponentSeat extends StatelessWidget {
  const _OpponentSeat({
    this.uid,
    required this.nickname,
    required this.avatarId,
    required this.avatarState,
    required this.quality,
    required this.count,
    required this.score,
    required this.isCurrent,
    required this.isDrawTarget,
    required this.hasEscaped,
    required this.gold,
    this.isInitialPhase = false,
    this.isInitialReady = false,
    this.turnProgress,
    this.reaction,
    this.compact = false,
  });

  final String? uid;
  final String nickname;
  final String avatarId;
  final AvatarMotionState avatarState;
  final GameEffectsQuality quality;
  final double? turnProgress;
  final int count;
  final int score;
  final bool isCurrent;
  final bool isDrawTarget;
  final bool hasEscaped;
  final bool isInitialPhase;
  final bool isInitialReady;
  final String? reaction;
  final Color gold;
  final bool compact;

  String get _statusLabel {
    if (hasEscaped) return 'خلص ورقه';
    if (isDrawTarget) return 'اسحب منه';
    if (reaction != null) return CafeReaction.labelFor(reaction!);
    if (isInitialPhase) return isInitialReady ? 'جاهز' : 'بينزّل';
    if (isCurrent) return 'صاحب الدور';
    return '$score نقطة';
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$nickname، $count ورقة، $_statusLabel',
      excludeSemantics: true,
      child: AnimatedContainer(
        width: compact ? 64 : 117,
        duration: quality.isMinimal
            ? Duration.zero
            : const Duration(milliseconds: 170),
        padding: const EdgeInsets.fromLTRB(3, 3, 3, 4),
        decoration: BoxDecoration(
          color: isDrawTarget ? Cafe.wine : Cafe.panel,
          border: Border.all(
            color: isDrawTarget
                ? gold
                : isCurrent
                    ? const Color(0xFF9A657A)
                    : const Color(0xFF684A58),
            width: isDrawTarget ? 1.5 : 1,
          ),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (reaction case final value?)
              CafeReaction(value, size: compact ? 23 : 32)
            else
              uid == null
                  ? AnimatedEgyptianCharacterAvatar(
                      avatarId: avatarId,
                      state: avatarState,
                      size: compact ? 23 : 33,
                      quality: quality,
                      goldColor: gold,
                      turnProgress: turnProgress,
                    )
                  : SpeakingRing(
                      userId: uid!,
                      child: AnimatedEgyptianCharacterAvatar(
                        avatarId: avatarId,
                        state: avatarState,
                        size: compact ? 23 : 33,
                        quality: quality,
                        goldColor: gold,
                        turnProgress: turnProgress,
                      ),
                    ),
            Text(nickname,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Cafe.text(compact ? 10 : 12,
                    color: Cafe.cream, weight: FontWeight.w800)),
            Text('$count ورقة', style: Cafe.text(9, color: Cafe.lightMuted)),
            Text(_statusLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    Cafe.text(9, color: Cafe.copper, weight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}

class _ActiveTableContent extends StatelessWidget {
  const _ActiveTableContent({
    required this.room,
    required this.pub,
    required this.localUid,
    required this.isMyTurn,
    required this.targetCount,
    required this.pending,
    required this.selectedTargetCardIndex,
    required this.reducedMotion,
    required this.onDraw,
    required this.botCue,
    required this.awaitingLocalReveal,
  });
  final RoomStateModel room;
  final PublicRoundModel pub;
  final String localUid;
  final bool isMyTurn;
  final int targetCount;
  final bool pending;
  final int? selectedTargetCardIndex;
  final bool reducedMotion;
  final ValueChanged<int> onDraw;
  final BotCue? botCue;
  final bool awaitingLocalReveal;

  @override
  Widget build(BuildContext context) {
    final isInitial = pub.isInitialPairsPhase;
    final isPostDrawPair = pub.isResolvingPostDrawPair;
    final canPickTarget = pub.isWaitingForDraw && isMyTurn && targetCount > 0;

    final active = room.nicknameOf(pub.currentPlayerId);
    final target = room.nicknameOf(pub.drawTargetId);
    final mine = pub.pendingPairPlayerId == localUid;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (awaitingLocalReveal)
          const _PhaseStatusCard(
              headline: 'مين معاه الشايب؟', subline: 'الورق خلص، لحظة ونكشفه')
        else if (isInitial)
          _PhaseStatusCard(
            headline: 'نزّل الأزواج الأولى',
            subline:
                '${pub.initialPairsDone.length} من ${pub.playerOrder.length} جاهزين',
          )
        else if (isPostDrawPair)
          _PhaseStatusCard(
            headline: mine
                ? 'ظهر زوج جديد'
                : '${room.nicknameOf(pub.pendingPairPlayerId)} بينزّل زوج',
            subline: mine
                ? 'اختار الورقتين من إيدك ونزّلهما'
                : 'الدور هيكمل بعد تنزيل الزوج',
            highlight: mine,
          )
        else
          _PhaseStatusCard(
            headline: canPickTarget ? 'دورك تسحب' : 'دور $active',
            subline: canPickTarget
                ? 'اختار ورقة مقلوبة من إيد $target'
                : 'مستنيين السحب',
            highlight: canPickTarget,
          ),
        const SizedBox(height: 8),
        if (botCue case final cue?)
          _BotMoveStatus(cue: cue, reducedMotion: reducedMotion)
        else if (canPickTarget && !awaitingLocalReveal)
          SizedBox(
            height: 92,
            child: AnimatedTargetFan(
              count: targetCount,
              pending: pending,
              selectedIndex: selectedTargetCardIndex,
              reducedMotion: reducedMotion,
              onPick: onDraw,
            ),
          )
        else
          const SizedBox(
            width: 49,
            height: 64,
            child: IgnorePointer(child: CafeImage(CafeArt.cardBack)),
          ),
        const SizedBox(height: 3),
        Text('الأزواج اللي نزلت · ${pub.discardCount ~/ 2}',
            style:
                Cafe.text(11, color: Cafe.lightMuted, weight: FontWeight.w700)),
      ],
    );
  }
}

class _PhaseStatusCard extends StatelessWidget {
  const _PhaseStatusCard({
    required this.headline,
    required this.subline,
    this.highlight = false,
  });
  final String headline;
  final String subline;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: highlight ? Cafe.wine : Cafe.panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: highlight ? Cafe.copper : const Color(0xFF72505C),
          width: highlight ? 1.6 : 1.0,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            headline,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFFEBD089),
              fontSize: 13.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subline,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFFFFEAC6),
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickReactions extends StatelessWidget {
  const _QuickReactions({required this.onSend});
  final ValueChanged<String> onSend;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 32,
      child: ListView(
        shrinkWrap: true,
        scrollDirection: Axis.horizontal,
        children: [
          for (final emoji in ArEgStrings.quickReactions)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => onSend(emoji),
                child: Container(
                  alignment: Alignment.center,
                  width: 31,
                  decoration: BoxDecoration(
                    color: const Color(0xC820110C),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0x60E7BE70)),
                  ),
                  child: CafeReaction(emoji, size: 22),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
