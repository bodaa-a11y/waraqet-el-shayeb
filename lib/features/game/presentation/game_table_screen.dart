import '../../platform/transient_game_event.dart';
import 'dart:async';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/music/qada_music_controller.dart';
import '../../../core/sound/sound_service.dart';
import '../../../core/voice/voice_controller.dart';
import '../../../core/voice/voice_controls.dart';
import '../../music/presentation/qada_music_player.dart';
import '../../../localization/ar_eg_strings.dart';
import '../../../theme/cafe_style.dart';
import '../../cards/presentation/cafe_card_face.dart';
import '../../cards/domain/playing_card.dart';
import '../animations/card_dealing_animation.dart';
import '../animations/card_draw_animation.dart';
import '../animations/card_pair_animation.dart';
import '../animations/card_shuffling_animation.dart';
import '../animations/game_animation_coordinator.dart';
import '../animations/player_reaction_animation.dart';
import '../animations/theme_transition_animation.dart';
import '../application/game_controller.dart';
import '../application/game_visual_theme_provider.dart';
import '../domain/bot_behavior.dart';
import '../domain/dart_rules_engine.dart';
import '../domain/game_visual_theme.dart';
import '../domain/pair_hint_service.dart';
import '../domain/room_models.dart';
import 'widgets/animated_card_fan.dart';
import 'widgets/player_seat_layout.dart';

part 'game_table_chrome.dart';
part 'game_table_board.dart';
part 'game_table_bot_cue.dart';
part 'game_table_hand.dart';

/// Full Cinematic Multiplayer Game Table Screen.
/// Driven by `GameAnimationCoordinator` over authoritative state transitions.
class GameTableScreen extends ConsumerStatefulWidget {
  const GameTableScreen({
    super.key,
    required this.onOpenChat,
    required this.onLeaveMatch,
    this.guidedPractice = false,
  });

  final VoidCallback onOpenChat;
  final VoidCallback onLeaveMatch;
  final bool guidedPractice;

  @override
  ConsumerState<GameTableScreen> createState() => _GameTableScreenState();
}

class _GameTableScreenState extends ConsumerState<GameTableScreen> {
  final GameAnimationCoordinator _coordinator = GameAnimationCoordinator();
  int? _selectedTargetCardIndex;
  bool _showGuide = true;
  final List<String> _selectedCardIds = <String>[];
  Set<String> _discardingCardIds = <String>{};
  String? _pairWarning;
  bool _isAnimatingDiscard = false;
  Timer? _countdownTimer;
  final ValueNotifier<int> _remainingSecondsNotifier = ValueNotifier<int>(45);
  String? _claimedTimeoutKey;

  // Active non-blocking visual overlays triggered by authoritative events
  bool _showShuffleOverlay = false;
  bool _showDealingOverlay = false;
  bool _showDrawFlightOverlay = false;
  int _activePairAnimationCount = 0;
  bool _voiceStarted = false;
  late final VoiceController _voice = ref.read(voiceProvider.notifier);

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
      if (_remainingSecondsNotifier.value != remaining) {
        _remainingSecondsNotifier.value = remaining;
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
      await ref
          .read(activeGameSessionProvider.notifier)
          .bridge
          .claimTurnTimeout(
            roomId: roomId,
            expectedVersion: expectedVersion,
          );
    } catch (_) {}
  }

  void _processNewAnimationEvents(
    RoomStateModel room,
    PublicRoundModel pub,
    PlayerProfile profile,
    GameEffectsQuality quality, {
    required bool botMove,
  }) {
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
            if (!botMove) setState(() => _showDrawFlightOverlay = true);
            break;
          case GameAnimationEventType.pairMatched:
            if (!botMove) {
              setState(() => _activePairAnimationCount = ev.pairsRemoved);
            }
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
    if (ref.read(activeGameSessionProvider).errorMessage != null) {
      ref.read(activeGameSessionProvider.notifier).clearError();
    }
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
    if (_voiceStarted) unawaited(_voice.leave());
    _countdownTimer?.cancel();
    _remainingSecondsNotifier.dispose();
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
    if (!_voiceStarted && session.isOnlineFirebase && !widget.guidedPractice) {
      _voiceStarted = true;
      final roomId = room.roomId;
      final members = room.players.map((p) => p.uid).toList();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Voice failures are stored in voice state and never reach gameplay.
        _voice.setMembers(members);
        unawaited(_voice.join(roomId).catchError((_) {}));
      });
    }

    final quality = GameEffectsQuality.fromKey(
      profile.effectsQualityKey,
      reducedMotion:
          profile.reducedMotion || MediaQuery.disableAnimationsOf(context),
    );
    _processNewAnimationEvents(room, pub, profile, quality,
        botMove: !session.isOnlineFirebase &&
            BotPersonality.forPlayer(pub.lastMoveActorId) != null);
    _reconcileSelection(session.ownHand);

    final canDiscardPairs = pub.status == 'playing' &&
        ((pub.isInitialPairsPhase &&
                !pub.isInitialPairsConfirmed(profile.uid)) ||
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

    final totalTimerSecs =
        room.turnTimerSeconds > 0 ? room.turnTimerSeconds : 45;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: ThemeTransitionAnimation(
        theme: theme,
        quality: quality,
        child: Scaffold(
          backgroundColor: Cafe.night,
          body: LayoutBuilder(
            builder: (context, viewport) {
              final roomy =
                  viewport.maxWidth >= 760 && viewport.maxHeight >= 560;
              return Stack(
                fit: StackFit.expand,
                children: [
                  SafeArea(
                    child: Column(
                      children: [
                        _GameTopBar(
                          room: room,
                          theme: theme,
                          remainingSecondsListenable: _remainingSecondsNotifier,
                          hasTimer: pub.turnDeadlineMs != null &&
                              pub.status == 'playing',
                          latencyMs: session.isOnlineFirebase
                              ? session.lastLatencyMs
                              : null,
                          soundEnabled: profile.soundEnabled,
                          onToggleSound: () => ref
                              .read(playerProfileProvider.notifier)
                              .updateProfile(
                                soundEnabled: !profile.soundEnabled,
                              ),
                          onLeave: _leaveAfterConfirmation,
                          onChat: widget.onOpenChat,
                        ),
                        const QadaMusicCompactBar(),
                        TransientGameEvent(
                          event: (pub.id, pub.version),
                          label: switch (pub.lastMoveAction) {
                            'draw' =>
                              '${room.nicknameOf(pub.lastMoveActorId)} سحب ورقة',
                            'discard_pair' =>
                              '${room.nicknameOf(pub.lastMoveActorId)} نزّل زوج',
                            _ => null,
                          },
                        ),
                        if (session.bannerNotification != null)
                          _GameBanner(
                            text: session.bannerNotification!,
                            onClose: () => ref
                                .read(activeGameSessionProvider.notifier)
                                .clearBanner(),
                          ),
                        if (widget.guidedPractice && _showGuide)
                          _PracticeGuide(
                            text: pub.isInitialPairsPhase
                                ? pub.isInitialPairsConfirmed(profile.uid)
                                    ? 'استنى الكمبيوتر يخلص. بعدها دور السحب هيبدأ.'
                                    : hasRemainingPairs
                                        ? 'جرّب تختار ورقتين عليهم نفس علامة الزوج. نزّلهم بإيدك.'
                                        : 'خلصت الأزواج. اضغط خلصت تنزيل عشان تبدأ السحب.'
                                : pub.isResolvingPostDrawPair && isMyTurn
                                    ? 'ظهر زوج جديد. نزّله عشان الدور يعدّي.'
                                    : isMyDrawTurn
                                        ? 'اضغط على أي ورقة مقلوبة من اللاعب اللي ظاهر اسمه.'
                                        : 'راقب صاحب الدور. السحب هيكمل لحد ما الشايب يفضل لوحده.',
                            onClose: () => setState(() => _showGuide = false),
                          ),
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              roomy ? 28 : 8,
                              4,
                              roomy ? 28 : 8,
                              4,
                            ),
                            child: _CafeBoard(
                              child: LayoutBuilder(
                                builder: (context, board) => Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    ..._buildSeatRing(
                                      opponents,
                                      room,
                                      pub,
                                      theme,
                                      isMyTurn,
                                      quality,
                                      _remainingSecondsNotifier,
                                      totalTimerSecs,
                                      session.activeReactions,
                                      compact: !roomy,
                                    ),
                                    Center(
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 440,
                                        ),
                                        child: SingleChildScrollView(
                                          child: Padding(
                                            padding: EdgeInsets.only(
                                              top: roomy ? 53 : 84,
                                              bottom: 14,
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
                                              onDraw: _draw,
                                              botCue: session.botCue,
                                              awaitingLocalReveal:
                                                  session.awaitingLocalReveal,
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
                                            playerCount: pub.playerOrder.length,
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
                                    if (session.botCue case final cue?
                                        when !quality.isMinimal &&
                                            (cue.stage == BotStage.drawing ||
                                                cue.stage ==
                                                    BotStage.discarding))
                                      Positioned.fill(
                                        child: _BotCardFlight(
                                          key: ValueKey(
                                              (cue.actor.id, cue.stage)),
                                          start: _botSeatAlignment(
                                            cue.stage == BotStage.drawing
                                                ? pub.drawTargetId
                                                : cue.actor.id,
                                            opponents,
                                            roomy,
                                          ),
                                          end: cue.stage == BotStage.drawing
                                              ? _botSeatAlignment(cue.actor.id,
                                                  opponents, roomy)
                                              : Alignment.center,
                                          discarding:
                                              cue.stage == BotStage.discarding,
                                        ),
                                      ),
                                    // Non-blocking Bezier Draw Flight Overlay
                                    if (_showDrawFlightOverlay)
                                      Positioned.fill(
                                        child: IgnorePointer(
                                          child: CardDrawAnimation(
                                            quality: quality,
                                            revealedForAuthorizedOwner: pub
                                                            .lastMoveActorId ==
                                                        profile.uid &&
                                                    session.ownHand.isNotEmpty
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
                                    if (_voiceStarted)
                                      const Positioned(
                                        bottom: 40,
                                        right: 8,
                                        child: VoiceMicButton(),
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
                                    if (ref.watch(qadaMusicProvider
                                        .select((m) => m.isExpanded)))
                                      Positioned(
                                        top: 6,
                                        left: 8,
                                        right: 8,
                                        child: Center(
                                          child: QadaMusicDrawer(
                                            onClose: () => ref
                                                .read(
                                                    qadaMusicProvider.notifier)
                                                .setExpanded(false),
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
                          isMyTurn: isMyTurn,
                          score: room.scores[profile.uid] ?? 0,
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
                              _discardSelectedPair(session.ownHand),
                          onConfirmInitialPairs: () => ref
                              .read(activeGameSessionProvider.notifier)
                              .confirmInitialPairs(),
                          onSort: () => ref
                              .read(activeGameSessionProvider.notifier)
                              .reorderOwnHand(sortByRank: true),
                        ),
                        if (roomy) _GameBottomTipBar(theme: theme),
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
    required ValueListenable<int> remainingSecondsListenable,
    required int totalTimerSecs,
    required String? reaction,
    bool compact = false,
  }) {
    final count = round.handCounts[uid] ?? 0;
    final avatarState = GameAnimationCoordinator.resolveAvatarState(
      room: room,
      publicRound: round,
      playerUid: uid,
    );
    final isCurrent = round.currentPlayerId == uid;
    final isDrawTarget =
        round.isWaitingForDraw && isMyTurn && round.drawTargetId == uid;
    final hasEscaped = count == 0 && round.finishOrder.contains(uid);
    final nickname = room.nicknameOf(uid);
    final avatarId = room.avatarOf(uid);
    final score = room.scores[uid] ?? 0;

    if (isCurrent && round.turnDeadlineMs != null) {
      return ValueListenableBuilder<int>(
        valueListenable: remainingSecondsListenable,
        builder: (_, secs, __) => _OpponentSeat(
          uid: uid,
          nickname: nickname,
          avatarId: avatarId,
          avatarState: avatarState,
          quality: quality,
          turnProgress: (secs / totalTimerSecs).clamp(0.0, 1.0),
          count: count,
          score: score,
          isCurrent: true,
          isDrawTarget: isDrawTarget,
          hasEscaped: hasEscaped,
          isInitialPhase: round.isInitialPairsPhase,
          isInitialReady: round.isInitialPairsConfirmed(uid),
          reaction: reaction,
          gold: theme.goldColor,
          compact: compact,
        ),
      );
    }

    return _OpponentSeat(
      uid: uid,
      nickname: nickname,
      avatarId: avatarId,
      avatarState: avatarState,
      quality: quality,
      turnProgress: null,
      count: count,
      score: score,
      isCurrent: isCurrent,
      isDrawTarget: isDrawTarget,
      hasEscaped: hasEscaped,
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
    ValueListenable<int> remainingSecondsListenable,
    int totalTimerSecs,
    Map<String, String> reactions, {
    required bool compact,
  }) {
    final positions = compact
        ? _compactSeatPositions(opponents.length)
        : PlayerSeatLayout.positions(opponents.length);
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
            remainingSecondsListenable: remainingSecondsListenable,
            totalTimerSecs: totalTimerSecs,
            reaction: reactions[opponents[i]],
            compact: compact,
          ),
        ),
    ];
  }

  Alignment _botSeatAlignment(String? uid, List<String> opponents, bool roomy) {
    final index = opponents.indexWhere((player) => player == uid);
    if (index < 0) return const Alignment(0, .88);
    final seats = roomy
        ? PlayerSeatLayout.positions(opponents.length)
        : _compactSeatPositions(opponents.length);
    return seats[index];
  }

  List<Alignment> _compactSeatPositions(int count) => switch (count) {
        1 => const [Alignment(0, -.99)],
        2 => const [Alignment(.54, -.98), Alignment(-.54, -.98)],
        3 => const [
            Alignment(.96, -.73),
            Alignment(0, -.99),
            Alignment(-.96, -.73)
          ],
        4 => const [
            Alignment(.98, -.73),
            Alignment(.35, -.98),
            Alignment(-.35, -.98),
            Alignment(-.98, -.73)
          ],
        5 => const [
            Alignment(.99, -.65),
            Alignment(.51, -.89),
            Alignment(0, -.99),
            Alignment(-.51, -.89),
            Alignment(-.99, -.65)
          ],
        _ => const [],
      };
}
