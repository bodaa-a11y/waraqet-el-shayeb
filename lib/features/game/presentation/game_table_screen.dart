import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/sound/sound_service.dart';
import '../../../localization/ar_eg_strings.dart';
import '../../cards/domain/playing_card.dart';
import '../../cards/presentation/playing_card_widget.dart';
import '../animations/card_dealing_animation.dart';
import '../animations/card_draw_animation.dart';
import '../animations/card_pair_animation.dart';
import '../animations/card_shuffling_animation.dart';
import '../animations/game_animation_coordinator.dart';
import '../animations/player_reaction_animation.dart';
import '../animations/table_ambient_animation.dart';
import '../animations/theme_transition_animation.dart';
import '../animations/turn_highlight_animation.dart';
import '../application/game_controller.dart';
import '../application/game_visual_theme_provider.dart';
import '../domain/dart_rules_engine.dart';
import '../domain/game_visual_theme.dart';
import '../domain/room_models.dart';
import 'widgets/animated_card_fan.dart';
import 'widgets/cinematic_table_surface.dart';
import 'widgets/egyptian_scene_background.dart';
import 'widgets/player_seat_layout.dart';
import 'widgets/theme_switcher.dart';

/// Full Cinematic Multiplayer Game Table Screen.
/// Driven by `GameAnimationCoordinator` over authoritative state transitions.
class GameTableScreen extends ConsumerStatefulWidget {
  const GameTableScreen({
    super.key,
    required this.onOpenChat,
    required this.onLeaveMatch,
  });

  final VoidCallback onOpenChat;
  final VoidCallback onLeaveMatch;

  @override
  ConsumerState<GameTableScreen> createState() => _GameTableScreenState();
}

class _GameTableScreenState extends ConsumerState<GameTableScreen> {
  final GameAnimationCoordinator _coordinator = GameAnimationCoordinator();
  int? _selectedTargetCardIndex;
  final List<String> _selectedCardIds = <String>[];
  Set<String> _discardingCardIds = <String>{};
  String? _pairWarning;
  bool _isAnimatingDiscard = false;
  Timer? _countdownTimer;
  int _remainingSeconds = 45;
  String? _claimedTimeoutKey;

  // Active non-blocking visual overlays triggered by authoritative events
  bool _showShuffleOverlay = false;
  bool _showDealingOverlay = false;
  bool _showDrawFlightOverlay = false;
  int _activePairAnimationCount = 0;

  @override
  void initState() {
    super.initState();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final session = ref.read(activeGameSessionProvider);
      final pub = session.publicRound;
      final room = session.room;
      if (room == null || pub == null || pub.status != 'playing') return;
      final deadline = pub.turnDeadlineMs;
      if (deadline == null) return;
      final seconds =
          ((deadline - DateTime.now().millisecondsSinceEpoch) / 1000).ceil();
      final remaining = seconds.clamp(0, 120).toInt();
      if (_remainingSeconds != remaining) {
        setState(() => _remainingSeconds = remaining);
      }
      final key = '${room.roomId}:${room.roundNumber}:${pub.version}';
      if (seconds <= 0 &&
          session.isOnlineFirebase &&
          _claimedTimeoutKey != key) {
        _claimedTimeoutKey = key;
        unawaited(_claimTimeout(room.roomId, pub.version));
      }
    });
  }

  Future<void> _claimTimeout(String roomId, int expectedVersion) async {
    try {
      await ref.read(activeGameSessionProvider.notifier).bridge.claimTurnTimeout(
            roomId: roomId,
            expectedVersion: expectedVersion,
          );
    } catch (_) {}
  }

  void _processNewAnimationEvents(
    RoomStateModel room,
    PublicRoundModel pub,
    PlayerProfile profile,
    GameEffectsQuality quality,
  ) {
    final newEvents = _coordinator.deriveNewEvents(
      room: room,
      publicRound: pub,
      localPlayerUid: profile.uid,
    );
    if (newEvents.isEmpty || quality.isMinimal) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final ev in newEvents) {
        switch (ev.type) {
          case GameAnimationEventType.roundShuffleAndDeal:
            setState(() {
              _showShuffleOverlay = true;
              _showDealingOverlay = false;
            });
            break;
          case GameAnimationEventType.cardDrawn:
            setState(() => _showDrawFlightOverlay = true);
            break;
          case GameAnimationEventType.pairMatched:
            setState(() => _activePairAnimationCount = ev.pairsRemoved);
            break;
          default:
            break;
        }
      }
    });
  }

  Future<void> _leaveAfterConfirmation() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('هتسيب القعدة؟'),
        content: const Text(
          'ممكن ترجع للصفحة الرئيسية، بس القعدة هتكمل حسب قوانينها.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('لا، هكمل'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('أسيب القعدة'),
          ),
        ],
      ),
    );
    if (leave != true || !mounted) return;
    await ref.read(activeGameSessionProvider.notifier).leaveCurrentRoom();
    if (mounted) widget.onLeaveMatch();
  }

  void _reconcileSelection(List<PlayingCardModel> ownHand) {
    final validIds = {for (final c in ownHand) c.id};
    _selectedCardIds.removeWhere((id) => !validIds.contains(id));
  }

  ({PlayingCardModel a, PlayingCardModel b})? _resolveSelectedPair(
    List<PlayingCardModel> ownHand,
  ) {
    if (_selectedCardIds.length != 2) return null;
    final byId = {for (final c in ownHand) c.id: c};
    final a = byId[_selectedCardIds[0]];
    final b = byId[_selectedCardIds[1]];
    if (a == null || b == null) return null;
    if (!ShayebDartRulesEngine.isValidManualPair(a, b)) return null;
    return (a: a, b: b);
  }

  void _onOwnCardTapped(
    int index,
    List<PlayingCardModel> ownHand,
    PublicRoundModel pub,
  ) {
    if (_isAnimatingDiscard || index < 0 || index >= ownHand.length) return;
    final tapped = ownHand[index];
    setState(() {
      if (_selectedCardIds.contains(tapped.id)) {
        _selectedCardIds.remove(tapped.id);
        _pairWarning = null;
        return;
      }
      if (_selectedCardIds.length >= 2) {
        _selectedCardIds
          ..clear()
          ..add(tapped.id);
        _pairWarning = null;
        return;
      }
      _selectedCardIds.add(tapped.id);
      if (_selectedCardIds.length == 2) {
        final byId = {for (final c in ownHand) c.id: c};
        final a = byId[_selectedCardIds[0]];
        final b = byId[_selectedCardIds[1]];
        if (a != null && b != null) {
          if (a.isElShayeb || b.isElShayeb) {
            _pairWarning = 'ورقة الشايب مالهاش جوز ومينفعش تنزل!';
          } else if (a.rank != b.rank) {
            _pairWarning = 'الورقتين مش نفس الرقم — اختار ورقتين متطابقتين';
          } else {
            _pairWarning = null;
          }
        }
      } else {
        _pairWarning = null;
      }
    });
  }

  Future<void> _discardSelectedPair(
    List<PlayingCardModel> ownHand,
    GameEffectsQuality quality,
  ) async {
    if (_isAnimatingDiscard) return;
    final pair = _resolveSelectedPair(ownHand);
    if (pair == null) return;
    setState(() {
      _isAnimatingDiscard = true;
      _discardingCardIds = {pair.a.id, pair.b.id};
      _pairWarning = null;
    });
    try {
      if (!quality.isMinimal) {
        await Future<void>.delayed(const Duration(milliseconds: 220));
      }
      if (!mounted) return;
      final ok = await ref
          .read(activeGameSessionProvider.notifier)
          .discardPair(pair.a.id, pair.b.id);
      if (mounted && ok) {
        setState(() {
          _selectedCardIds.clear();
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _discardingCardIds = <String>{};
          _isAnimatingDiscard = false;
        });
      }
    }
  }

  Future<void> _draw(int cardIndex) async {
    final session = ref.read(activeGameSessionProvider);
    if (session.isActionPending) return;
    final pub = session.publicRound;
    if (pub == null || !pub.isWaitingForDraw) return;
    setState(() => _selectedTargetCardIndex = cardIndex);
    try {
      await ref
          .read(activeGameSessionProvider.notifier)
          .drawCardFromTarget(cardIndex);
    } finally {
      if (mounted) setState(() => _selectedTargetCardIndex = null);
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(activeGameSessionProvider);
    final profile = ref.watch(playerProfileProvider);
    final theme = ref.watch(currentGameVisualThemeProvider);
    final room = session.room;
    final pub = session.publicRound;
    if (room == null || pub == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final quality = GameEffectsQuality.fromKey(
      profile.effectsQualityKey,
      reducedMotion: profile.reducedMotion,
    );
    _processNewAnimationEvents(room, pub, profile, quality);
    _reconcileSelection(session.ownHand);

    final canDiscardPairs = pub.status == 'playing' &&
        ((pub.isInitialPairsPhase && !pub.isInitialPairsConfirmed(profile.uid)) ||
            (pub.isResolvingPostDrawPair &&
                pub.pendingPairPlayerId == profile.uid));
    final hasRemainingPairs =
        ShayebDartRulesEngine.hasResolvablePair(session.ownHand);
    final validPairSelected = _resolveSelectedPair(session.ownHand) != null;

    final isMyDrawTurn =
        pub.isWaitingForDraw && pub.currentPlayerId == profile.uid;
    final isMyTurn = isMyDrawTurn ||
        (pub.isResolvingPostDrawPair && pub.pendingPairPlayerId == profile.uid);
    final targetCount = (!pub.isWaitingForDraw || pub.drawTargetId == null)
        ? 0
        : (pub.handCounts[pub.drawTargetId] ?? 0);
    final order = pub.playerOrder;
    final myIndex = order.indexOf(profile.uid);
    final opponents = <String>[];
    if (myIndex >= 0) {
      for (int i = 1; i < order.length; i++) {
        opponents.add(order[(myIndex + i) % order.length]);
      }
    } else {
      opponents.addAll(order.where((uid) => uid != profile.uid));
    }

    final totalTimerSecs = room.turnTimerSeconds > 0 ? room.turnTimerSeconds : 45;
    final turnProgress = pub.turnDeadlineMs != null
        ? (_remainingSeconds / totalTimerSecs).clamp(0.0, 1.0)
        : null;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: ThemeTransitionAnimation(
        theme: theme,
        quality: quality,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: LayoutBuilder(
            builder: (context, viewport) {
              final roomy =
                  viewport.maxWidth >= 760 && viewport.maxHeight >= 560;
              return Stack(
                fit: StackFit.expand,
                children: [
                  EgyptianSceneBackground(theme: theme),
                  Positioned.fill(
                    child: TableAmbientAnimation(
                      theme: theme,
                      quality: quality,
                    ),
                  ),
                  SafeArea(
                    child: Column(
                      children: [
                        _GameTopBar(
                          room: room,
                          theme: theme,
                          remainingSeconds: _remainingSeconds,
                          hasTimer: pub.turnDeadlineMs != null &&
                              pub.status == 'playing',
                          soundEnabled: profile.soundEnabled,
                          onToggleSound: () => ref
                              .read(playerProfileProvider.notifier)
                              .updateProfile(
                                soundEnabled: !profile.soundEnabled,
                              ),
                          onLeave: _leaveAfterConfirmation,
                          onChat: widget.onOpenChat,
                        ),
                        if (session.bannerNotification != null)
                          _GameBanner(
                            text: session.bannerNotification!,
                            onClose: () => ref
                                .read(activeGameSessionProvider.notifier)
                                .clearBanner(),
                          ),
                        if (!roomy)
                          SizedBox(
                            height: 100,
                            child: ListView.separated(
                              key: const Key('mobile_opponent_strip'),
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              itemCount: opponents.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (context, i) => _buildSeat(
                                room: room,
                                round: pub,
                                uid: opponents[i],
                                theme: theme,
                                isMyTurn: isMyTurn,
                                quality: quality,
                                turnProgress: turnProgress,
                                reaction: session.activeReactions[opponents[i]],
                                compact: true,
                              ),
                            ),
                          ),
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              roomy ? 28 : 8,
                              4,
                              roomy ? 28 : 8,
                              4,
                            ),
                            child: CinematicTableSurface(
                              theme: theme,
                              highlightTurn: isMyTurn,
                              reducedMotion: quality.isMinimal,
                              child: LayoutBuilder(
                                builder: (context, board) => Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    if (roomy)
                                      ..._buildSeatRing(
                                        opponents,
                                        room,
                                        pub,
                                        theme,
                                        isMyTurn,
                                        quality,
                                        turnProgress,
                                        session.activeReactions,
                                      ),
                                    Center(
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 440,
                                        ),
                                        child: SingleChildScrollView(
                                          child: Padding(
                                            padding: EdgeInsets.only(
                                              top: roomy ? 53 : 0,
                                              bottom: 31,
                                            ),
                                            child: _ActiveTableContent(
                                              room: room,
                                              pub: pub,
                                              localUid: profile.uid,
                                              isMyTurn: isMyTurn,
                                              targetCount: targetCount,
                                              pending: session.isActionPending,
                                              selectedTargetCardIndex:
                                                  _selectedTargetCardIndex,
                                              reducedMotion: quality.isMinimal,
                                              quality: quality,
                                              remainingSeconds:
                                                  pub.turnDeadlineMs != null
                                                      ? _remainingSeconds
                                                      : null,
                                              onDraw: _draw,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Non-blocking Cinematic Shuffle Overlay
                                    if (_showShuffleOverlay)
                                      IgnorePointer(
                                        child: Center(
                                          child: CardShufflingAnimation(
                                            quality: quality,
                                            onCompleted: () {
                                              if (!mounted) return;
                                              setState(() {
                                                _showShuffleOverlay = false;
                                                _showDealingOverlay = true;
                                              });
                                            },
                                          ),
                                        ),
                                      ),
                                    // Non-blocking Batched Dealing Flight Overlay
                                    if (_showDealingOverlay)
                                      Positioned.fill(
                                        child: IgnorePointer(
                                          child: CardDealingAnimation(
                                            playerCount:
                                                pub.playerOrder.length,
                                            quality: quality,
                                            onCardPacketDealt: () {
                                              ref
                                                  .read(soundServiceProvider)
                                                  .trigger(
                                                    ShayebSoundEvent.cardDeal,
                                                  );
                                            },
                                            onCompleted: () {
                                              if (!mounted) return;
                                              setState(
                                                () =>
                                                    _showDealingOverlay = false,
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                    // Non-blocking Bezier Draw Flight Overlay
                                    if (_showDrawFlightOverlay)
                                      Positioned.fill(
                                        child: IgnorePointer(
                                          child: CardDrawAnimation(
                                            quality: quality,
                                            revealedForAuthorizedOwner:
                                                pub.lastMoveActorId ==
                                                            profile.uid &&
                                                        session
                                                            .ownHand.isNotEmpty
                                                    ? session.ownHand.last
                                                    : null,
                                            onCompleted: () {
                                              if (!mounted) return;
                                              setState(
                                                () => _showDrawFlightOverlay =
                                                    false,
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                    // Non-blocking Pair Match Sparkle Overlay
                                    if (_activePairAnimationCount > 0)
                                      IgnorePointer(
                                        child: Center(
                                          child: CardPairAnimation(
                                            pairsCount:
                                                _activePairAnimationCount,
                                            quality: quality,
                                            onCompleted: () {
                                              if (!mounted) return;
                                              setState(
                                                () =>
                                                    _activePairAnimationCount =
                                                        0,
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                    Positioned(
                                      bottom: 0,
                                      left: 0,
                                      right: 0,
                                      child: _QuickReactions(
                                        onSend: (emoji) => ref
                                            .read(
                                              activeGameSessionProvider
                                                  .notifier,
                                            )
                                            .sendChatMessage(
                                              emoji,
                                              type: 'reaction',
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        _OwnPlayerHandPanel(
                          theme: theme,
                          nickname: profile.nickname,
                          avatarId: profile.avatarId,
                          avatarState:
                              GameAnimationCoordinator.resolveAvatarState(
                            room: room,
                            publicRound: pub,
                            playerUid: profile.uid,
                            isCurrentlyDrawing: session.isActionPending,
                          ),
                          isMyTurn: isMyTurn,
                          turnProgress: isMyTurn ? turnProgress : null,
                          quality: quality,
                          score: room.scores[profile.uid] ?? 0,
                          reaction: session.activeReactions[profile.uid],
                          ownHand: session.ownHand,
                          selectedCardIds: _selectedCardIds.toSet(),
                          isMatchingPairSelected: validPairSelected,
                          discardingCardIds: _discardingCardIds,
                          canDiscardPairs: canDiscardPairs,
                          isInitialPhase: pub.isInitialPairsPhase,
                          isInitialConfirmed:
                              pub.isInitialPairsConfirmed(profile.uid),
                          isResolvingPostDrawPair:
                              pub.isResolvingPostDrawPair &&
                                  pub.pendingPairPlayerId == profile.uid,
                          hasRemainingPairs: hasRemainingPairs,
                          pairWarning: _pairWarning ?? session.errorMessage,
                          pending:
                              session.isActionPending || _isAnimatingDiscard,
                          reducedMotion: quality.isMinimal,
                          onSelected: (index) =>
                              _onOwnCardTapped(index, session.ownHand, pub),
                          onDiscardPair: () =>
                              _discardSelectedPair(session.ownHand, quality),
                          onConfirmInitialPairs: () => ref
                              .read(activeGameSessionProvider.notifier)
                              .confirmInitialPairs(),
                          onSort: () => ref
                              .read(activeGameSessionProvider.notifier)
                              .reorderOwnHand(sortByRank: true),
                          onShuffle: () => ref
                              .read(activeGameSessionProvider.notifier)
                              .reorderOwnHand(sortByRank: false),
                        ),
                        _GameBottomTipBar(theme: theme),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildSeat({
    required RoomStateModel room,
    required PublicRoundModel round,
    required String uid,
    required GameVisualTheme theme,
    required bool isMyTurn,
    required GameEffectsQuality quality,
    required double? turnProgress,
    required String? reaction,
    bool compact = false,
  }) {
    final count = round.handCounts[uid] ?? 0;
    final avatarState = GameAnimationCoordinator.resolveAvatarState(
      room: room,
      publicRound: round,
      playerUid: uid,
    );
    return _OpponentSeat(
      nickname: room.nicknameOf(uid),
      avatarId: room.avatarOf(uid),
      avatarState: avatarState,
      quality: quality,
      turnProgress: round.currentPlayerId == uid ? turnProgress : null,
      count: count,
      score: room.scores[uid] ?? 0,
      isCurrent: round.currentPlayerId == uid,
      isDrawTarget:
          round.isWaitingForDraw && isMyTurn && round.drawTargetId == uid,
      hasEscaped: count == 0 && round.finishOrder.contains(uid),
      isInitialPhase: round.isInitialPairsPhase,
      isInitialReady: round.isInitialPairsConfirmed(uid),
      reaction: reaction,
      gold: theme.goldColor,
      compact: compact,
    );
  }

  List<Widget> _buildSeatRing(
    List<String> opponents,
    RoomStateModel room,
    PublicRoundModel round,
    GameVisualTheme theme,
    bool isMyTurn,
    GameEffectsQuality quality,
    double? turnProgress,
    Map<String, String> reactions,
  ) {
    final positions = PlayerSeatLayout.positions(opponents.length);
    return [
      for (int i = 0; i < opponents.length && i < positions.length; i++)
        Align(
          alignment: positions[i],
          child: _buildSeat(
            room: room,
            round: round,
            uid: opponents[i],
            theme: theme,
            isMyTurn: isMyTurn,
            quality: quality,
            turnProgress: turnProgress,
            reaction: reactions[opponents[i]],
          ),
        ),
    ];
  }
}

class _GameTopBar extends StatelessWidget {
  const _GameTopBar({
    required this.room,
    required this.theme,
    required this.remainingSeconds,
    required this.hasTimer,
    required this.soundEnabled,
    required this.onToggleSound,
    required this.onLeave,
    required this.onChat,
  });
  final RoomStateModel room;
  final GameVisualTheme theme;
  final int remainingSeconds;
  final bool hasTimer;
  final bool soundEnabled;
  final VoidCallback onToggleSound;
  final VoidCallback onLeave;
  final VoidCallback onChat;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 60,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xF51A0C05), Color(0xF5251208), Color(0xF51A0C05)],
        ),
        border: Border(
          bottom: BorderSide(color: theme.goldColor.withValues(alpha: 0.45)),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 640;
          final isCompactPhone = constraints.maxWidth < 430;
          return Row(
            children: [
              // Brand Crest + Title (matches Figma top-right RTL badge)
              Container(
                width: isCompactPhone ? 28 : 32,
                height: isCompactPhone ? 28 : 32,
                decoration: BoxDecoration(
                  color: const Color(0xFFB3251E),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: theme.goldColor, width: 1.4),
                  boxShadow: const [
                    BoxShadow(color: Colors.black54, blurRadius: 4),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6.5),
                  child: Image.asset(
                    'assets/images/logo/waraqet_el_shayeb_logo.png',
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Center(
                      child: Text(
                        'ش',
                        style: TextStyle(
                          color: const Color(0xFFFDF2D8),
                          fontWeight: FontWeight.w900,
                          fontSize: isCompactPhone ? 14 : 16,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      ArEgStrings.gameTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: theme.goldColor,
                        fontSize: isCompactPhone ? 12.5 : 14,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (isWide)
                      const Text(
                        'اللعبة المصرية الأصلية',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white60,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              // Center Figma Café Pill ("قعدة المعلمين | الجولة (1)")
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: isCompactPhone ? 7 : 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF2B150A),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: theme.goldColor.withValues(alpha: 0.55),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isWide) ...[
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 120),
                        child: Text(
                          room.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFEBD2A0),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Container(
                          width: 1,
                          height: 12,
                          color: theme.goldColor.withValues(alpha: 0.35),
                        ),
                      ),
                    ],
                    Text(
                      'الجولة ${room.roundNumber}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFF6E7C8),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Container(
                      width: 20,
                      height: 20,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: theme.goldColor,
                      ),
                      child: Text(
                        '${room.totalRounds}',
                        style: const TextStyle(
                          color: Color(0xFF231006),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    if (hasTimer && constraints.maxWidth >= 500) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: remainingSeconds <= 10
                              ? const Color(0xFF9B3434)
                              : Colors.black45,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '⏱ $remainingSeconds',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: isCompactPhone ? 104 : 136),
                child: const ThemeSwitcherWidget(),
              ),
              const SizedBox(width: 3),
              _RoundAction(
                icon: Icons.chat_bubble_outline_rounded,
                tooltip: 'شات القعدة',
                color: theme.goldColor,
                compact: isCompactPhone,
                onTap: onChat,
              ),
              if (constraints.maxWidth >= 380) ...[
                const SizedBox(width: 2),
                _RoundAction(
                  icon: soundEnabled
                      ? Icons.volume_up_outlined
                      : Icons.volume_off_outlined,
                  tooltip: soundEnabled ? 'كتم الصوت' : 'تشغيل الصوت',
                  color: theme.goldColor,
                  compact: isCompactPhone,
                  onTap: onToggleSound,
                ),
              ],
              const SizedBox(width: 2),
              _RoundAction(
                icon: Icons.logout_rounded,
                tooltip: 'سيب القعدة',
                color: theme.goldColor,
                compact: isCompactPhone,
                onTap: onLeave,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
    this.compact = false,
  });
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final hit = compact ? 30.0 : 34.0;
    final circle = compact ? 28.0 : 31.0;
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      padding: EdgeInsets.zero,
      constraints: BoxConstraints.tightFor(width: hit, height: hit),
      visualDensity: VisualDensity.compact,
      icon: Container(
        width: circle,
        height: circle,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF281308),
          border: Border.all(
            color: color.withValues(alpha: 0.72),
            width: 1.15,
          ),
        ),
        child: Icon(icon, size: compact ? 15 : 17, color: color),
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

class _OpponentSeat extends StatelessWidget {
  const _OpponentSeat({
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
    if (hasEscaped) return 'فلت منها ✨';
    if (isInitialPhase) {
      return isInitialReady ? 'خلص تنزيل ✓' : 'بيصفّي أجوازه...';
    }
    if (isDrawTarget) return 'اسحب منه!';
    if (isCurrent) return 'بيفكر...';
    return '$score نقطة • جاهز';
  }

  @override
  Widget build(BuildContext context) {
    final visibleCards = count.clamp(0, 4);
    final cardW = compact ? 16.0 : 20.0;
    final cardH = compact ? 24.0 : 30.0;
    final fanWidth = visibleCards == 0 ? 0.0 : cardW + (visibleCards - 1) * 9.0;

    return Semantics(
      label:
          '$nickname، $count ورقة، $score نقطة${isDrawTarget ? '، اسحب منه' : ''}',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        constraints: BoxConstraints(
          minWidth: compact ? 132 : 162,
          maxWidth: compact ? 168 : 210,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 7 : 10,
          vertical: compact ? 5 : 7,
        ),
        decoration: BoxDecoration(
          color: isDrawTarget
              ? const Color(0xEB3B1F0E)
              : const Color(0xEA231108),
          border: Border.all(
            color: hasEscaped
                ? Colors.greenAccent
                : (isDrawTarget || isCurrent
                    ? gold
                    : gold.withValues(alpha: 0.45)),
            width: isDrawTarget || isCurrent ? 2.1 : 1.1,
          ),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: isDrawTarget
                  ? gold.withValues(alpha: 0.42)
                  : Colors.black.withValues(alpha: 0.45),
              blurRadius: isDrawTarget ? 14 : 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedEgyptianCharacterAvatar(
                  avatarId: avatarId,
                  state: avatarState,
                  size: compact ? 32 : 38,
                  goldColor: gold,
                  quality: quality,
                  turnProgress: turnProgress,
                ),
                Positioned(
                  bottom: -3,
                  right: -4,
                  child: Container(
                    constraints: const BoxConstraints(
                      minWidth: 17,
                      minHeight: 17,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: hasEscaped ? Colors.greenAccent : gold,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFF1F0E06),
                        width: 1.2,
                      ),
                    ),
                    child: Text(
                      hasEscaped ? '✓' : '$count',
                      style: const TextStyle(
                        color: Color(0xFF1F0E06),
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          nickname,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFFFF4DC),
                          ),
                        ),
                      ),
                      if (reaction != null) ...[
                        const SizedBox(width: 4),
                        Text(reaction!, style: const TextStyle(fontSize: 12)),
                      ],
                    ],
                  ),
                  Text(
                    _statusLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: isDrawTarget
                          ? gold
                          : Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ),
            ),
            if (visibleCards > 0) ...[
              const SizedBox(width: 7),
              SizedBox(
                width: fanWidth,
                height: cardH,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (int i = 0; i < visibleCards; i++)
                      Positioned(
                        left: i * 9.0,
                        child: IgnorePointer(
                          child: PlayingCardWidget(
                            faceDown: true,
                            width: cardW,
                            height: cardH,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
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
    required this.quality,
    required this.onDraw,
    this.remainingSeconds,
  });
  final RoomStateModel room;
  final PublicRoundModel pub;
  final String localUid;
  final bool isMyTurn;
  final int targetCount;
  final bool pending;
  final int? selectedTargetCardIndex;
  final bool reducedMotion;
  final GameEffectsQuality quality;
  final int? remainingSeconds;
  final ValueChanged<int> onDraw;

  @override
  Widget build(BuildContext context) {
    final isInitial = pub.isInitialPairsPhase;
    final isPostDrawPair = pub.isResolvingPostDrawPair;
    final canPickTarget = pub.isWaitingForDraw && isMyTurn && targetCount > 0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Figma Center Stacked Deck + Discard Counter Pill
        Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Transform.rotate(
              angle: -0.09,
              child: const IgnorePointer(
                child: PlayingCardWidget(
                  faceDown: true,
                  width: 44,
                  height: 64,
                ),
              ),
            ),
            Transform.translate(
              offset: const Offset(3, 1),
              child: Transform.rotate(
                angle: 0.08,
                child: const IgnorePointer(
                  child: PlayingCardWidget(
                    faceDown: true,
                    width: 44,
                    height: 64,
                  ),
                ),
              ),
            ),
            const IgnorePointer(
              child: PlayingCardWidget(
                faceDown: true,
                width: 44,
                height: 64,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xD8211007),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0x88E0B45A)),
          ),
          child: AnimatedSwitcher(
            duration: reducedMotion
                ? Duration.zero
                : const Duration(milliseconds: 360),
            transitionBuilder: (child, animation) =>
                ScaleTransition(scale: animation, child: child),
            child: Text(
              '${ArEgStrings.discardPileLabel}: ${pub.discardCount ~/ 2} جوز',
              key: ValueKey(pub.discardCount),
              style: const TextStyle(
                color: Color(0xFFF3D79B),
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        const SizedBox(height: 7),
        if (isInitial)
          _PhaseStatusCard(
            headline: '🃏 مرحلة تصفية الأجواز بإيدك',
            subline:
                '${pub.initialPairsDone.length} / ${pub.playerOrder.length} خلّصوا تنزيل • السحب يبدأ بعدها',
          )
        else if (isPostDrawPair)
          _PhaseStatusCard(
            headline: pub.pendingPairPlayerId == localUid
                ? '🎯 اتكوّن معاك جوز جديد!'
                : '⏳ ${room.nicknameOf(pub.pendingPairPlayerId)} بينزّل جوز...',
            subline: pub.pendingPairPlayerId == localUid
                ? 'اختار الورقتين من إيدك واضغط «نزّل الزوج»'
                : 'الدور هيكمل بعد ما ينزّل الجوز',
            highlight: pub.pendingPairPlayerId == localUid,
          )
        else
          CinematicTurnIndicator(
            isMyTurn: isMyTurn,
            activePlayerName: room.nicknameOf(pub.currentPlayerId),
            targetPlayerName: room.nicknameOf(pub.drawTargetId),
            remainingSeconds: remainingSeconds,
            quality: quality,
          ),
        const SizedBox(height: 7),
        // Figma Recessed Dark-Wood Card Tray framing the draw fan
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xEE1F0E06), Color(0xEE2D170B)],
            ),
            borderRadius: BorderRadius.circular(36),
            border: Border.all(
              color: canPickTarget
                  ? const Color(0xCCDFB35B)
                  : const Color(0x669E6B38),
              width: canPickTarget ? 1.5 : 1.0,
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black54,
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: canPickTarget
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'اختار ورقة مقلوبة من اللي قدامك',
                      style: TextStyle(
                        color: Color(0xFFFFEAC6),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    SizedBox(
                      height: 112,
                      child: AnimatedTargetFan(
                        count: targetCount,
                        pending: pending,
                        selectedIndex: selectedTargetCardIndex,
                        reducedMotion: reducedMotion,
                        onPick: onDraw,
                      ),
                    ),
                  ],
                )
              : SizedBox(
                  height: 68,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (!isInitial && !isPostDrawPair)
                        for (int i = 0; i < targetCount.clamp(0, 4); i++)
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 2.5),
                            child: PlayingCardWidget(
                              faceDown: true,
                              width: 40,
                              height: 60,
                            ),
                          ),
                      if (isInitial)
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            '✋ صفّي أجوازك من ورقك الأول',
                            style: TextStyle(
                              color: Color(0xFFF3D79B),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      else if (isPostDrawPair || targetCount == 0)
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            '☕ القعدة مكملة',
                            style: TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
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
        color: highlight ? const Color(0xEE4A2D12) : const Color(0xD8201007),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: highlight
              ? const Color(0xFFE0B45A)
              : const Color(0x70E0B45A),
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
                  child: Text(emoji, style: const TextStyle(fontSize: 17)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _OwnPlayerHandPanel extends StatelessWidget {
  const _OwnPlayerHandPanel({
    required this.theme,
    required this.nickname,
    required this.avatarId,
    required this.avatarState,
    required this.isMyTurn,
    required this.quality,
    required this.score,
    required this.reaction,
    required this.ownHand,
    required this.selectedCardIds,
    required this.isMatchingPairSelected,
    required this.discardingCardIds,
    required this.canDiscardPairs,
    required this.isInitialPhase,
    required this.isInitialConfirmed,
    required this.isResolvingPostDrawPair,
    required this.hasRemainingPairs,
    required this.pending,
    required this.reducedMotion,
    required this.onSelected,
    required this.onDiscardPair,
    required this.onConfirmInitialPairs,
    required this.onSort,
    required this.onShuffle,
    this.pairWarning,
    this.turnProgress,
  });

  final GameVisualTheme theme;
  final String nickname;
  final String avatarId;
  final AvatarMotionState avatarState;
  final bool isMyTurn;
  final GameEffectsQuality quality;
  final double? turnProgress;
  final int score;
  final String? reaction;
  final List<PlayingCardModel> ownHand;
  final Set<String> selectedCardIds;
  final bool isMatchingPairSelected;
  final Set<String> discardingCardIds;
  final bool canDiscardPairs;
  final bool isInitialPhase;
  final bool isInitialConfirmed;
  final bool isResolvingPostDrawPair;
  final bool hasRemainingPairs;
  final String? pairWarning;
  final bool pending;
  final bool reducedMotion;
  final ValueChanged<int> onSelected;
  final VoidCallback onDiscardPair;
  final VoidCallback onConfirmInitialPairs;
  final VoidCallback onSort;
  final VoidCallback onShuffle;

  @override
  Widget build(BuildContext context) {
    final showDiscardButton = canDiscardPairs && isMatchingPairSelected;
    final showConfirmDoneButton =
        isInitialPhase && !isInitialConfirmed && !hasRemainingPairs;

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 162),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xD8211007), Color(0xF5190B04)],
        ),
        border: Border(
          top: BorderSide(
            color: theme.goldColor.withValues(alpha: 0.7),
            width: 1.5,
          ),
        ),
        boxShadow: const [
          BoxShadow(color: Colors.black87, blurRadius: 14, offset: Offset(0, -3)),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(9, 5, 9, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              // Figma-inspired Local Player Floating Pill ("إنت / دورك يا بطل")
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xEB261208),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isMyTurn || canDiscardPairs
                          ? theme.goldColor
                          : theme.goldColor.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          AnimatedEgyptianCharacterAvatar(
                            avatarId: avatarId,
                            state: avatarState,
                            size: 28,
                            goldColor: theme.goldColor,
                            quality: quality,
                            turnProgress: turnProgress,
                          ),
                          Positioned(
                            bottom: -2,
                            right: -3,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              constraints: const BoxConstraints(
                                minWidth: 16,
                                minHeight: 16,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: theme.goldColor,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xFF1E0D05),
                                  width: 1.1,
                                ),
                              ),
                              child: Text(
                                '${ownHand.length}',
                                style: const TextStyle(
                                  color: Color(0xFF1E0D05),
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$nickname ${reaction ?? ''}'.trim(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: theme.goldColor,
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              isResolvingPostDrawPair
                                  ? 'نزّل الجوز اللي معاك!'
                                  : (isInitialPhase
                                      ? (isInitialConfirmed
                                          ? 'خلصت تنزيل ✓'
                                          : 'صفّي أجوازك • ${ownHand.length} ورقة')
                                      : (isMyTurn
                                          ? 'دورك يا بطل • ${ownHand.length} ورقة'
                                          : '$score نقطة • ${ownHand.length} ورقة')),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFE7D6B6),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 5),
              IconButton(
                tooltip: 'رتب ورقك',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                onPressed: ownHand.length > 1 ? onSort : null,
                icon: Icon(
                  Icons.sort_by_alpha_rounded,
                  size: 18,
                  color: ownHand.length > 1 ? theme.goldColor : Colors.white24,
                ),
              ),
              IconButton(
                tooltip: 'لخبط ترتيب الورق',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                onPressed: ownHand.length > 1 ? onShuffle : null,
                icon: Icon(
                  Icons.shuffle_rounded,
                  size: 18,
                  color: ownHand.length > 1 ? theme.goldColor : Colors.white24,
                ),
              ),
            ],
          ),
          if (showDiscardButton ||
              showConfirmDoneButton ||
              pairWarning != null ||
              canDiscardPairs) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (showDiscardButton)
                  ElevatedButton.icon(
                    key: const Key('btn_discard_pair'),
                    onPressed: pending ? null : onDiscardPair,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 32),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(color: theme.goldColor, width: 1.2),
                      ),
                    ),
                    icon: const Icon(Icons.check_circle_outline_rounded, size: 16),
                    label: const Text(
                      ArEgStrings.discardPairBtn,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900),
                    ),
                  ),
                if (showConfirmDoneButton)
                  ElevatedButton.icon(
                    key: const Key('btn_confirm_initial_pairs'),
                    onPressed: pending ? null : onConfirmInitialPairs,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.goldColor,
                      foregroundColor: const Color(0xFF1E0D05),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 32),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    icon: const Icon(Icons.done_all_rounded, size: 16),
                    label: const Text(
                      ArEgStrings.confirmInitialPairsBtn,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900),
                    ),
                  ),
                if (pairWarning != null)
                  Container(
                    key: const Key('pair_mismatch_warning'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xE85C1916),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFEF9A9A)),
                    ),
                    child: Text(
                      pairWarning!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFFFEBEE),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                else if (canDiscardPairs && !showDiscardButton && !showConfirmDoneButton)
                  Text(
                    isResolvingPostDrawPair
                        ? 'اختار الورقتين المتطابقتين لتنزيل الزوج'
                        : 'اضغط على ورقتين من نفس الرقم لتنزيلهم',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFF3D79B),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 2),
          if (ownHand.isEmpty)
            const Padding(
              padding: EdgeInsets.all(18),
              child: Text(
                '🎉 فلتّ من الشايب! اتفرج على اللي لسه بيلعبوا',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFFF1D39D), fontSize: 13),
              ),
            )
          else
            SizedBox(
              height: 122,
              child: AnimatedCardFan(
                cards: ownHand,
                selectedIndex: null,
                selectedCardIds: selectedCardIds,
                isMatchingPairSelected: isMatchingPairSelected,
                discardingCardIds: discardingCardIds,
                reducedMotion: reducedMotion,
                onCardSelected: onSelected,
              ),
            ),
        ],
      ),
    );
  }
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
