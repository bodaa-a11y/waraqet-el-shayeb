import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' show ClientException;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/sound/sound_service.dart';
import '../../../localization/ar_eg_strings.dart';
import '../../../shayeb_game_bridge.dart';
import '../../cards/domain/playing_card.dart';
import '../../challenges/domain/challenge_model.dart';
import '../domain/bot_behavior.dart';
import '../domain/dart_rules_engine.dart';
import '../domain/room_models.dart';

final soundServiceProvider = Provider<ShayebSoundService>((ref) {
  final service = ShayebSoundService();
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});

final playerProfileProvider =
    StateNotifierProvider<PlayerProfileNotifier, PlayerProfile>((ref) {
  return PlayerProfileNotifier(ref);
});

class PlayerProfileNotifier extends StateNotifier<PlayerProfile> {
  PlayerProfileNotifier(this._ref)
      : super(
          const PlayerProfile(
            uid: 'local_player',
            nickname: 'معلم القهوة',
            avatarId: 'avatar_1',
          ),
        );

  final Ref _ref;

  Future<void> loadSavedPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final uid = prefs.getString('shayeb_uid') ??
          'player_${100000 + Random().nextInt(899999)}';
      await prefs.setString('shayeb_uid', uid);
      final nickname = prefs.getString('shayeb_nickname') ?? 'معلم القهوة';
      final avatarId = prefs.getString('shayeb_avatar') ?? 'avatar_1';
      final sound = prefs.getBool('shayeb_sound') ?? true;
      var soundVolume = prefs.getDouble('shayeb_sound_volume') ??
          ShayebSoundService.defaultVolume;
      final volSchema = prefs.getInt('shayeb_sound_vol_schema') ?? 1;
      if (volSchema < 2) {
        if (soundVolume >= 0.50) {
          soundVolume = ShayebSoundService.defaultVolume;
          await prefs.setDouble('shayeb_sound_volume', soundVolume);
        }
        await prefs.setInt('shayeb_sound_vol_schema', 2);
      }
      final haptics = prefs.getBool('shayeb_haptics') ?? true;
      final reducedMotion = prefs.getBool('shayeb_reduced_motion') ?? false;
      final effectsQualityKey =
          prefs.getString('shayeb_effects_quality') ?? 'full';

      state = PlayerProfile(
        uid: uid,
        nickname: nickname,
        avatarId: avatarId,
        soundEnabled: sound,
        soundVolume: soundVolume,
        hapticsEnabled: haptics,
        reducedMotion: reducedMotion,
        effectsQualityKey: effectsQualityKey,
      );
      final soundSvc = _ref.read(soundServiceProvider);
      soundSvc.soundEnabled = sound;
      soundSvc.volume = soundVolume;
      soundSvc.hapticsEnabled = haptics;
    } catch (_) {
      // Fallback for test environments without platform channels
    }
  }

  Future<void> updateProfile({
    String? uid,
    String? nickname,
    String? avatarId,
    bool? soundEnabled,
    double? soundVolume,
    bool? hapticsEnabled,
    bool? reducedMotion,
    String? effectsQualityKey,
  }) async {
    state = state.copyWith(
      uid: uid,
      nickname: nickname,
      avatarId: avatarId,
      soundEnabled: soundEnabled,
      soundVolume: soundVolume,
      hapticsEnabled: hapticsEnabled,
      reducedMotion: reducedMotion,
      effectsQualityKey: effectsQualityKey,
    );
    final soundSvc = _ref.read(soundServiceProvider);
    soundSvc.soundEnabled = state.soundEnabled;
    soundSvc.volume = state.soundVolume;
    soundSvc.hapticsEnabled = state.hapticsEnabled;

    try {
      final prefs = await SharedPreferences.getInstance();
      if (uid != null) await prefs.setString('shayeb_uid', uid);
      if (nickname != null) await prefs.setString('shayeb_nickname', nickname);
      if (avatarId != null) await prefs.setString('shayeb_avatar', avatarId);
      if (soundEnabled != null) {
        await prefs.setBool('shayeb_sound', soundEnabled);
      }
      if (soundVolume != null) {
        await prefs.setDouble('shayeb_sound_volume', soundVolume);
      }
      if (hapticsEnabled != null) {
        await prefs.setBool('shayeb_haptics', hapticsEnabled);
      }
      if (reducedMotion != null) {
        await prefs.setBool('shayeb_reduced_motion', reducedMotion);
      }
      if (effectsQualityKey != null) {
        await prefs.setString('shayeb_effects_quality', effectsQualityKey);
      }
    } catch (_) {}
  }

  Future<void> resetPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();
    } catch (_) {}
    await updateProfile(
      nickname: 'معلم القهوة',
      avatarId: 'avatar_1',
      soundEnabled: true,
      soundVolume: ShayebSoundService.defaultVolume,
      hapticsEnabled: true,
      reducedMotion: false,
      effectsQualityKey: 'full',
    );
  }
}

/// Active multiplayer session state combining Room, PublicRound, PrivateHand, and Chat.
enum RoomConnection { idle, connecting, connected, reconnecting }

class ActiveGameSessionState {
  const ActiveGameSessionState({
    this.isOnlineFirebase = true,
    this.isConnecting = false,
    this.isActionPending = false,
    this.errorMessage,
    this.bannerNotification,
    this.room,
    this.publicRound,
    this.ownHand = const [],
    this.messages = const [],
    this.activeReactions = const {},
    this.connection = RoomConnection.idle,
    this.botDifficulty = BotDifficulty.medium,
    this.botCue,
    this.awaitingLocalReveal = false,
    this.lastLatencyMs,
    this.averageLatencyMs,
    this.reconnectCount = 0,
  });

  final bool isOnlineFirebase;
  final bool isConnecting;
  final bool isActionPending;
  final String? errorMessage;
  final String? bannerNotification;
  final RoomStateModel? room;
  final PublicRoundModel? publicRound;
  final List<PlayingCardModel> ownHand;
  final List<ChatMessageModel> messages;
  final Map<String, String> activeReactions;
  final RoomConnection connection;
  final BotDifficulty botDifficulty;
  final BotCue? botCue;
  final bool awaitingLocalReveal;
  final int? lastLatencyMs;
  final int? averageLatencyMs;
  final int reconnectCount;

  ActiveGameSessionState copyWith({
    bool? isOnlineFirebase,
    bool? isConnecting,
    bool? isActionPending,
    String? errorMessage,
    bool clearError = false,
    String? bannerNotification,
    bool clearBanner = false,
    RoomStateModel? room,
    PublicRoundModel? publicRound,
    bool clearPublicRound = false,
    List<PlayingCardModel>? ownHand,
    List<ChatMessageModel>? messages,
    Map<String, String>? activeReactions,
    RoomConnection? connection,
    BotCue? botCue,
    bool clearBotCue = false,
    bool? awaitingLocalReveal,
    int? lastLatencyMs,
    int? averageLatencyMs,
    int? reconnectCount,
  }) {
    return ActiveGameSessionState(
      isOnlineFirebase: isOnlineFirebase ?? this.isOnlineFirebase,
      isConnecting: isConnecting ?? this.isConnecting,
      isActionPending: isActionPending ?? this.isActionPending,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      bannerNotification:
          clearBanner ? null : (bannerNotification ?? this.bannerNotification),
      room: room ?? this.room,
      publicRound: clearPublicRound ? null : (publicRound ?? this.publicRound),
      ownHand: ownHand ?? this.ownHand,
      messages: messages ?? this.messages,
      activeReactions: activeReactions ?? this.activeReactions,
      connection: connection ?? this.connection,
      botDifficulty: botDifficulty,
      botCue: clearBotCue ? null : (botCue ?? this.botCue),
      awaitingLocalReveal: awaitingLocalReveal ?? this.awaitingLocalReveal,
      lastLatencyMs: lastLatencyMs ?? this.lastLatencyMs,
      averageLatencyMs: averageLatencyMs ?? this.averageLatencyMs,
      reconnectCount: reconnectCount ?? this.reconnectCount,
    );
  }
}

final activeGameSessionProvider =
    StateNotifierProvider<ActiveGameSessionController, ActiveGameSessionState>(
        (ref) {
  return ActiveGameSessionController(ref);
});

final gameBridgeProvider =
    Provider<ShayebGameBridge>((ref) => ShayebGameBridge());

class ActiveGameSessionController
    extends StateNotifier<ActiveGameSessionState> {
  ActiveGameSessionController(this._ref)
      : super(const ActiveGameSessionState());

  final Ref _ref;
  StreamSubscription<dynamic>? _roomSub;
  StreamSubscription<dynamic>? _roundSub;
  StreamSubscription<dynamic>? _broadcastSub;
  StreamSubscription<dynamic>? _handSub;
  StreamSubscription<dynamic>? _chatSub;
  Timer? _botTimer;
  final _botPolicy = BotDecisionPolicy(Random());
  final _botPreviousSlots = <(String, String), int>{};
  Timer? _reconnectTimer;
  Timer? _syncTimeout;
  Timer? _handRescueTimer;
  final _reactionTimers = <String, Timer>{};
  String? _onlineRoomId;
  int _streamGeneration = 0;
  int _reconnectAttempt = 0;
  String? _inFlightActionKey;
  final List<int> _latencySamplesMs = [];
  String? _lastSoundedRoundKey;
  int? _lastConfirmedHandVersion;

  // Authoritative secret state used ONLY when in explicit Local Practice / Widget Test mode
  Map<String, List<PlayingCardModel>> _localSecretHands = {};
  List<PlayingCardModel> _localDiscarded = [];
  final Set<String> _localUsedChallenges = {};

  ShayebGameBridge get bridge => _ref.read(gameBridgeProvider);

  PlayerProfile get _profile => _ref.read(playerProfileProvider);

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  void clearBanner() {
    state = state.copyWith(clearBanner: true);
  }

  /// Creates a Supabase room or starts the explicitly selected local practice mode.
  Future<String?> createRoom({
    required String title,
    required int maxPlayers,
    required int totalRounds,
    required String direction,
    required String visibility,
    required String challengeMode,
    required int turnTimerSeconds,
    bool localPracticeMode = false,
    BotDifficulty botDifficulty = BotDifficulty.medium,
    String? challengeLevel,
    List<Map<String, dynamic>> customChallenges = const [],
  }) async {
    state = state.copyWith(isConnecting: true, clearError: true);
    await _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.buttonTap);

    if (localPracticeMode) {
      return _createLocalPracticeRoom(
        title: title,
        maxPlayers: maxPlayers,
        totalRounds: totalRounds,
        direction: direction,
        visibility: visibility,
        challengeMode: challengeMode,
        turnTimerSeconds: turnTimerSeconds,
        botDifficulty: botDifficulty,
      );
    }

    try {
      final uid = await bridge.ensureAnonymousLogin();
      await _ref.read(playerProfileProvider.notifier).updateProfile(uid: uid);
      final response = await bridge.createRoom(
        nickname: _profile.nickname,
        avatarId: _profile.avatarId,
        title: title,
        maxPlayers: maxPlayers,
        totalRounds: totalRounds,
        direction: direction,
        visibility: visibility,
        challengeMode: challengeMode,
        challengeLevel: challengeLevel,
        customChallenges: customChallenges,
        turnTimerSeconds: turnTimerSeconds,
      );
      final roomId = response['roomId'] as String;
      _subscribeToRoom(roomId);
      state = state.copyWith(isConnecting: false, isOnlineFirebase: true);
      return roomId;
    } catch (error) {
      state = state.copyWith(
        isConnecting: false,
        errorMessage: _admissionError(error, 'تعذّر إنشاء الغرفة. جرّب تاني.'),
      );
      return null;
    }
  }

  /// Joins an online room by 6-char code or roomId.
  Future<String?> joinOnlineRoom({String? code, String? roomId}) async {
    state = state.copyWith(isConnecting: true, clearError: true);
    await _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.buttonTap);

    try {
      final uid = await bridge.ensureAnonymousLogin();
      await _ref.read(playerProfileProvider.notifier).updateProfile(uid: uid);
      final joinedRoomId = await bridge.joinRoom(
        code: code,
        roomId: roomId,
        nickname: _profile.nickname,
        avatarId: _profile.avatarId,
      );
      _subscribeToRoom(joinedRoomId);
      state = state.copyWith(isConnecting: false, isOnlineFirebase: true);
      return joinedRoomId;
    } catch (error) {
      state = state.copyWith(
        isConnecting: false,
        errorMessage:
            _admissionError(error, 'تعذّر دخول الغرفة. راجع الكود وجرّب تاني.'),
      );
      return null;
    }
  }

  String _admissionError(Object error, String fallback) {
    if (error is AuthException && error.code == 'anonymous_provider_disabled') {
      return 'تسجيل دخول الضيوف غير متاح على سيرفر اللعبة حاليًا.';
    }
    if (error is FunctionException && error.status == 404) {
      return 'خدمة اللعب الأونلاين غير متاحة على السيرفر حاليًا.';
    }
    if (error is ClientException ||
        error is TimeoutException ||
        error is AuthRetryableFetchException) {
      return 'الاتصال بسيرفر اللعبة اتقطع. راجع الإنترنت وجرّب تاني.';
    }
    return error is StateError ? error.message : fallback;
  }

  void _subscribeToRoom(String roomId) {
    _stopRoomWatch();
    _onlineRoomId = roomId;
    _reconnectAttempt = 0;
    state = const ActiveGameSessionState(connection: RoomConnection.connecting);
    _openRoomStreams(roomId);
  }

  void retryRoomConnection() {
    final roomId = _onlineRoomId;
    if (roomId == null || state.connection == RoomConnection.connected) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _cancelSubscriptions();
    _openRoomStreams(roomId);
  }

  ({int last, int average}) _recordLatency(int elapsedMs) {
    final safe = elapsedMs.clamp(1, 30000);
    _latencySamplesMs.add(safe);
    if (_latencySamplesMs.length > 12) {
      _latencySamplesMs.removeAt(0);
    }
    final total = _latencySamplesMs.fold<int>(0, (sum, value) => sum + value);
    return (last: safe, average: (total / _latencySamplesMs.length).round());
  }

  void _triggerRoundSounds(PublicRoundModel? previous, PublicRoundModel pub) {
    final key = '${pub.id}:${pub.version}';
    if (previous == null ||
        previous.version == pub.version ||
        _lastSoundedRoundKey == key) {
      return;
    }
    _lastSoundedRoundKey = key;
    if (pub.lastMovePairsRemoved > 0) {
      _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.pairMatched);
    } else if (pub.lastMoveAction == 'draw' ||
        (pub.lastMoveAction == null && pub.lastMoveTargetId != null)) {
      _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.cardDraw);
    }
    if (pub.status == 'playing' &&
        pub.isWaitingForDraw &&
        pub.currentPlayerId == _profile.uid) {
      _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.yourTurn);
    }
  }

  PublicRoundModel _copyPublicRound(
    PublicRoundModel pub, {
    Map<String, int>? handCounts,
    List<String>? initialPairsDone,
    int? discardCount,
  }) {
    return PublicRoundModel(
      id: pub.id,
      playerOrder: pub.playerOrder,
      direction: pub.direction,
      handCounts: handCounts ?? pub.handCounts,
      finishOrder: pub.finishOrder,
      initialPairsDone: initialPairsDone ?? pub.initialPairsDone,
      pendingPairPlayerId: pub.pendingPairPlayerId,
      currentPlayerId: pub.currentPlayerId,
      drawTargetId: pub.drawTargetId,
      turnNumber: pub.turnNumber,
      version: pub.version,
      status: pub.status,
      phase: pub.phase,
      loserId: pub.loserId,
      discardCount: discardCount ?? pub.discardCount,
      turnDeadlineMs: pub.turnDeadlineMs,
      lastMovePairsRemoved: pub.lastMovePairsRemoved,
      lastMoveActorId: pub.lastMoveActorId,
      lastMoveTargetId: pub.lastMoveTargetId,
      lastMoveAction: pub.lastMoveAction,
    );
  }

  void _applyServerResponse(Map<String, dynamic> resp) {
    if (!mounted) return;
    final rawRound = resp['publicRound'];
    final previous = state.publicRound;
    PublicRoundModel? nextRound;
    if (rawRound is Map) {
      final candidate =
          PublicRoundModel.fromMap(Map<String, dynamic>.from(rawRound));
      if (previous == null ||
          candidate.id != previous.id ||
          candidate.version >= previous.version) {
        nextRound = candidate;
      }
    }

    final rawHand = resp['ownHand'];
    List<PlayingCardModel>? nextHand;
    int? confirmedHandVer;
    if (rawHand is List) {
      final respVersion = (resp['version'] as num?)?.toInt() ??
          nextRound?.version ??
          previous?.version;
      final currentVersion = previous?.version ?? -1;
      if (respVersion == null || respVersion >= currentVersion) {
        nextHand = rawHand
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => PlayingCardModel.fromMap(Map<String, dynamic>.from(m)))
            .toList();
        confirmedHandVer = respVersion;
      }
    }

    if (nextRound != null || nextHand != null) {
      if (confirmedHandVer != null) {
        _lastConfirmedHandVersion = confirmedHandVer;
      }
      _handRescueTimer?.cancel();
      state = state.copyWith(
        publicRound: nextRound,
        ownHand: nextHand,
      );
      if (nextRound != null) {
        _triggerRoundSounds(previous, nextRound);
      }
    }
  }

  void _openRoomStreams(String roomId) {
    final generation = ++_streamGeneration;
    _lastConfirmedHandVersion = null;
    bool current() => mounted && generation == _streamGeneration;
    void disconnected([Object? error, StackTrace? stack]) {
      if (!current()) return;
      _cancelSubscriptions();
      state = state.copyWith(
        connection: RoomConnection.reconnecting,
        reconnectCount: state.reconnectCount + 1,
      );
      final delay =
          Duration(seconds: min(30, 1 << min(_reconnectAttempt++, 5)));
      _reconnectTimer = Timer(delay, () {
        _reconnectTimer = null;
        if (mounted && _onlineRoomId == roomId) _openRoomStreams(roomId);
      });
    }

    RoomStateModel? fetchedRoom;
    PublicRoundModel? fetchedRound;
    List<PlayingCardModel>? fetchedHand;
    String? handRoundId;
    int? handVersion;
    List<ChatMessageModel>? fetchedMessages;
    var receivedRound = false;
    var ready = false;

    void publishFreshState() {
      if (ready ||
          fetchedRoom == null ||
          !receivedRound ||
          fetchedHand == null ||
          fetchedMessages == null) {
        return;
      }
      if (fetchedRoom!.status == 'playing' &&
          (fetchedRound == null ||
              fetchedRound!.id != handRoundId ||
              fetchedRound!.version != handVersion ||
              fetchedRound!.handCounts[_profile.uid] != fetchedHand!.length)) {
        return;
      }
      ready = true;
      _syncTimeout?.cancel();
      _handRescueTimer?.cancel();
      _reconnectAttempt = 0;
      state = state.copyWith(
        room: fetchedRoom,
        publicRound: fetchedRound,
        clearPublicRound: fetchedRound == null,
        ownHand: fetchedHand,
        messages: fetchedMessages,
        connection: RoomConnection.connected,
        clearError: true,
      );
    }

    void scheduleHandRescue(PublicRoundModel pub) {
      if (pub.status != 'playing' ||
          handVersion == pub.version ||
          _lastConfirmedHandVersion == pub.version) {
        _handRescueTimer?.cancel();
        return;
      }
      _handRescueTimer?.cancel();
      _handRescueTimer = Timer(const Duration(milliseconds: 1500), () async {
        if (!current()) return;
        try {
          final snap = await bridge.fetchOwnHandDirect(roomId);
          if (!current() || !snap.exists || snap.data() == null) return;
          final data = snap.data()!;
          final rescuedVersion = (data['version'] as num?)?.toInt();
          final rescuedRoundId = data['roundId']?.toString();
          if (rescuedVersion != null &&
              (handVersion == null || rescuedVersion >= handVersion!)) {
            final rawCards = (data['cards'] as List<dynamic>? ?? [])
                .whereType<Map<dynamic, dynamic>>()
                .map((m) =>
                    PlayingCardModel.fromMap(Map<String, dynamic>.from(m)))
                .toList();
            fetchedHand = rawCards;
            handRoundId = rescuedRoundId;
            handVersion = rescuedVersion;
            _lastConfirmedHandVersion = rescuedVersion;
            if (ready) {
              state = state.copyWith(ownHand: rawCards);
            } else {
              publishFreshState();
            }
          }
        } catch (_) {}
      });
    }

    void handlePublicRound(PublicRoundModel? pub) {
      receivedRound = true;
      if (pub != null &&
          fetchedRound != null &&
          pub.id == fetchedRound!.id &&
          pub.version < fetchedRound!.version) {
        return;
      }
      fetchedRound = pub;
      if (!ready) {
        if (pub != null) scheduleHandRescue(pub);
        publishFreshState();
        return;
      }
      if (pub == null) {
        state = state.copyWith(clearPublicRound: true);
        return;
      }
      final previous = state.publicRound;
      if (previous?.id == pub.id && pub.version < previous!.version) return;
      state = state.copyWith(publicRound: pub);
      _triggerRoundSounds(previous, pub);
      scheduleHandRescue(pub);
    }

    void applyRoomBundlePayload(Map<String, dynamic> data) {
      final room = RoomStateModel.fromMap(roomId, data);
      fetchedRoom = room;
      if (!ready) {
        if (data.containsKey('publicRound') && !receivedRound) {
          receivedRound = true;
          final rawPub = data['publicRound'];
          fetchedRound = rawPub is Map
              ? PublicRoundModel.fromMap(Map<String, dynamic>.from(rawPub))
              : null;
        }
        if (data.containsKey('ownHand')) {
          final bundleHandVersion = (data['handVersion'] as num?)?.toInt();
          if (handVersion == null ||
              (bundleHandVersion != null && bundleHandVersion >= handVersion!)) {
            final rawCards = (data['ownHand'] as List<dynamic>? ?? [])
                .whereType<Map<dynamic, dynamic>>()
                .map((m) =>
                    PlayingCardModel.fromMap(Map<String, dynamic>.from(m)))
                .toList();
            fetchedHand = rawCards;
            handRoundId = data['handRoundId']?.toString();
            handVersion = bundleHandVersion;
            if (bundleHandVersion != null) {
              _lastConfirmedHandVersion = bundleHandVersion;
            }
          }
        }
        if (data.containsKey('messages') && fetchedMessages == null) {
          fetchedMessages = (data['messages'] as List<dynamic>? ?? [])
              .whereType<Map<dynamic, dynamic>>()
              .map(
                  (m) => ChatMessageModel.fromMap(Map<String, dynamic>.from(m)))
              .toList();
        }
        if (fetchedRound != null) {
          scheduleHandRescue(fetchedRound!);
        }
      } else {
        state = state.copyWith(room: room);
      }
      publishFreshState();
    }

    _syncTimeout = Timer(const Duration(seconds: 22), disconnected);

    // Parallel single-roundtrip bootstrap via fast bundle RPC (if supported by bridge).
    unawaited(() async {
      try {
        final bundle = await bridge.fetchFastRoomBundle(roomId);
        if (!current() || ready) return;
        applyRoomBundlePayload(bundle);
      } catch (_) {
        // Test doubles / offline mocks only expose stream APIs.
      }
    }());

    _roomSub = bridge.watchRoom(roomId).listen(
      (snap) {
        if (!current() || !snap.exists || snap.data() == null) return;
        applyRoomBundlePayload(snap.data()!);
      },
      onError: disconnected,
      onDone: disconnected,
    );

    _roundSub = bridge.watchPublicRound(roomId).listen((snap) {
      if (!current()) return;
      final pub = snap.exists && snap.data() != null
          ? PublicRoundModel.fromMap(snap.data()!)
          : null;
      handlePublicRound(pub);
    }, onError: disconnected, onDone: disconnected);

    try {
      _broadcastSub = bridge.watchRoundDeltaBroadcast(roomId).listen((snap) {
        if (!current() || !snap.exists || snap.data() == null) return;
        handlePublicRound(PublicRoundModel.fromMap(snap.data()!));
      }, onError: (_) {});
    } catch (_) {
      _broadcastSub = null;
    }

    _handSub = bridge.watchOwnHand(roomId).listen((snap) {
      if (!current()) return;
      final data = snap.data();
      final rawCards = (data?['cards'] as List<dynamic>? ?? [])
          .whereType<Map<dynamic, dynamic>>()
          .map((m) => PlayingCardModel.fromMap(Map<String, dynamic>.from(m)))
          .toList();
      final nextHandVersion = (data?['version'] as num?)?.toInt();
      fetchedHand = rawCards;
      handRoundId = data?['roundId'] as String?;
      handVersion = nextHandVersion;
      if (nextHandVersion != null) {
        _lastConfirmedHandVersion = nextHandVersion;
      }
      if (fetchedRound != null && handVersion == fetchedRound!.version) {
        _handRescueTimer?.cancel();
      }
      if (ready) state = state.copyWith(ownHand: rawCards);
      publishFreshState();
    }, onError: disconnected, onDone: disconnected);

    _chatSub = bridge.watchRoomMessages(roomId).listen((snap) {
      if (!current()) return;
      final msgs = snap.docs
          .where((d) => d.data() != null)
          .map((d) => ChatMessageModel.fromMap(d.data()!))
          .toList();
      fetchedMessages = msgs;
      if (ready) {
        final knownIds = state.messages.map((message) => message.id).toSet();
        state = state.copyWith(messages: msgs);
        for (final message in msgs) {
          if (message.type == 'reaction' &&
              message.senderUid != _profile.uid &&
              !knownIds.contains(message.id)) {
            _showReaction(message.senderUid, message.text);
          }
        }
      }
      publishFreshState();
    }, onError: disconnected, onDone: disconnected);
  }

  /// Creates an explicit local café room with realistic Egyptian friends so the full
  /// 2–6 player loop can be tested offline or in automated widget tests.
  String _createLocalPracticeRoom({
    required String title,
    required int maxPlayers,
    required int totalRounds,
    required String direction,
    required String visibility,
    required String challengeMode,
    required int turnTimerSeconds,
    required BotDifficulty botDifficulty,
  }) {
    _stopRoomWatch();
    _botTimer?.cancel();
    _botPreviousSlots.clear();
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = Random();
    final code =
        List.generate(6, (_) => alphabet[rng.nextInt(alphabet.length)]).join();
    final roomId = 'local_room_${DateTime.now().millisecondsSinceEpoch}';

    final players = <RoomPlayerModel>[
      RoomPlayerModel(
        uid: _profile.uid,
        nickname: _profile.nickname,
        avatarId: _profile.avatarId,
        seat: 0,
        ready: true,
      ),
    ];

    final bots = BotPersonality.values.take(maxPlayers - 1);
    for (final bot in bots) {
      players.add(
        RoomPlayerModel(
          uid: bot.id,
          nickname: bot.name,
          avatarId: bot.id,
          seat: players.length,
          ready: true,
        ),
      );
    }

    final scores = {for (final p in players) p.uid: 0};
    final losses = {for (final p in players) p.uid: 0};
    final firsts = {for (final p in players) p.uid: 0};

    final room = RoomStateModel(
      roomId: roomId,
      code: code,
      title: title.trim().isEmpty ? 'قعدة ${_profile.nickname}' : title.trim(),
      hostId: _profile.uid,
      visibility: visibility,
      maxPlayers: maxPlayers,
      totalRounds: totalRounds,
      direction: direction,
      challengeMode: challengeMode,
      turnTimerSeconds: turnTimerSeconds,
      status: 'waiting',
      roundNumber: 0,
      players: players,
      scores: scores,
      losses: losses,
      firstFinishes: firsts,
    );

    state = ActiveGameSessionState(
      isOnlineFirebase: false,
      isConnecting: false,
      botDifficulty: botDifficulty,
      room: room,
      messages: [
        ChatMessageModel(
          id: 'sys_welcome',
          senderUid: 'system',
          senderNickname: 'قهوة الشايب',
          senderAvatar: 'system',
          type: 'system',
          text:
              '${_profile.nickname} فتح القعدة! الشلة كلها جاهزة على الترابيزة ',
        ),
      ],
    );
    return roomId;
  }

  Future<void> toggleReady() async {
    final room = state.room;
    if (room == null) return;
    final me = room.players.firstWhere(
      (p) => p.uid == _profile.uid,
      orElse: () => room.players.first,
    );
    final nextReady = !me.ready;
    await _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.buttonTap);

    if (state.isOnlineFirebase) {
      try {
        await bridge.setReady(room.roomId, nextReady);
      } catch (e) {
        state = state.copyWith(errorMessage: 'تعذر تحديث الجاهزية: $e');
      }
      return;
    }

    final updatedPlayers = room.players
        .map((p) => p.uid == me.uid
            ? RoomPlayerModel(
                uid: p.uid,
                nickname: p.nickname,
                avatarId: p.avatarId,
                seat: p.seat,
                ready: nextReady,
                isConnected: p.isConnected,
                temporaryTitle: p.temporaryTitle,
              )
            : p)
        .toList();

    state = state.copyWith(
      room: _copyRoom(room, players: updatedPlayers),
    );
  }

  Future<void> startMatch() async {
    final room = state.room;
    if (room == null) return;
    await _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.cardShuffle);

    if (state.isOnlineFirebase) {
      if (_inFlightActionKey != null || state.isActionPending) return;
      _inFlightActionKey = 'start:${room.roomId}:${room.roundNumber}';
      final sw = Stopwatch()..start();
      try {
        state = state.copyWith(isActionPending: true, clearError: true);
        final resp = await bridge.startMatch(room.roomId);
        sw.stop();
        final lat = _recordLatency(sw.elapsedMilliseconds);
        state = state.copyWith(
          lastLatencyMs: lat.last,
          averageLatencyMs: lat.average,
        );
        _applyServerResponse(resp);
      } catch (e) {
        state = state.copyWith(errorMessage: 'مش قادرين نبدأ الجولة: $e');
      } finally {
        _inFlightActionKey = null;
        state = state.copyWith(isActionPending: false);
      }
      return;
    }

    _startLocalRound(roundNumber: 1);
  }

  void _startLocalRound({required int roundNumber}) {
    final room = state.room;
    if (room == null) return;
    _botTimer?.cancel();

    final playerOrder = room.players.map((p) => p.uid).toList();
    final deck =
        ShayebDartRulesEngine.shuffleDeck(ShayebDartRulesEngine.makeDeck());

    _localSecretHands = {
      for (final pid in playerOrder) pid: <PlayingCardModel>[],
    };
    for (var i = 0; i < deck.length; i++) {
      _localSecretHands[playerOrder[i % playerOrder.length]]!.add(deck[i]);
    }
    _localDiscarded = [];

    // All 49 cards are dealt face-up to each owner with NO automatic pair removal.
    final pubRound = PublicRoundModel(
      id: 'round_$roundNumber',
      playerOrder: playerOrder,
      direction: room.direction,
      handCounts: {
        for (final pid in playerOrder) pid: _localSecretHands[pid]!.length,
      },
      finishOrder: const [],
      initialPairsDone: const [],
      pendingPairPlayerId: null,
      currentPlayerId: null,
      drawTargetId: null,
      turnNumber: 0,
      version: 0,
      status: 'playing',
      phase: 'RESOLVING_INITIAL_PAIRS',
      loserId: null,
      discardCount: 0,
      turnDeadlineMs: null,
    );

    final updatedRoom = _copyRoom(
      room,
      status: 'playing',
      roundNumber: roundNumber,
      clearChallenge: true,
    );

    state = state.copyWith(
      room: updatedRoom,
      publicRound: pubRound,
      ownHand: List<PlayingCardModel>.from(
          _localSecretHands[_profile.uid] ?? const []),
      bannerNotification: ArEgStrings.initialPairsBanner,
      clearError: true,
      messages: [
        ...state.messages,
        ChatMessageModel(
          id: 'sys_round_$roundNumber',
          senderUid: 'system',
          senderNickname: 'قهوة الشايب',
          senderAvatar: 'system',
          type: 'system',
          text:
              'بدأت الجولة $roundNumber من ${room.totalRounds}! ٤٩ ورقة اتوزعوا — كل لاعب يصفّي أجوازه بإيده الأول ',
        ),
      ],
    );

    _scheduleBotTurnIfNeeded();
  }

  /// Manually discards ONE selected matching pair (`cardIdA`, `cardIdB`) for the local player.
  Future<bool> discardPair(String cardIdA, String cardIdB) async {
    final room = state.room;
    final pub = state.publicRound;
    if (room == null ||
        pub == null ||
        state.isActionPending ||
        _inFlightActionKey != null) {
      return false;
    }
    if (pub.status != 'playing') return false;

    final allowed = (pub.isInitialPairsPhase &&
            !pub.isInitialPairsConfirmed(_profile.uid)) ||
        (pub.isResolvingPostDrawPair &&
            pub.pendingPairPlayerId == _profile.uid);
    if (!allowed) {
      state = state.copyWith(errorMessage: 'مش وقت تنزيل أجواز دلوقتي');
      return false;
    }

    PlayingCardModel? cardA;
    PlayingCardModel? cardB;
    for (final c in state.ownHand) {
      if (c.id == cardIdA) cardA = c;
      if (c.id == cardIdB) cardB = c;
    }
    if (cardA == null || cardB == null) {
      state = state.copyWith(errorMessage: 'الورق المختار مش في إيدك');
      return false;
    }
    if (cardA.isElShayeb || cardB.isElShayeb) {
      state = state.copyWith(
        errorMessage: 'ورقة الشايب مالهاش جوز ومينفعش تنزل!',
      );
      return false;
    }
    if (!ShayebDartRulesEngine.isValidManualPair(cardA, cardB)) {
      state = state.copyWith(
        errorMessage: 'الورقتين لازم يكونوا من نفس الرقم يا معلم',
      );
      return false;
    }

    if (state.isOnlineFirebase) {
      _inFlightActionKey = 'discard:${pub.id}:${pub.version}:$cardIdA:$cardIdB';
      final prevRound = pub;
      final prevHand = state.ownHand;
      final optimisticHand = prevHand
          .where((c) => c.id != cardIdA && c.id != cardIdB)
          .toList(growable: false);
      final updatedCounts = Map<String, int>.from(pub.handCounts);
      updatedCounts[_profile.uid] = optimisticHand.length;
      final optimisticRound = _copyPublicRound(
        pub,
        handCounts: updatedCounts,
        discardCount: pub.discardCount + 2,
      );
      state = state.copyWith(
        isActionPending: true,
        clearError: true,
        ownHand: optimisticHand,
        publicRound: optimisticRound,
      );
      final sw = Stopwatch()..start();
      try {
        final resp = await bridge.discardPair(
          roomId: room.roomId,
          cardIds: [cardIdA, cardIdB],
          expectedVersion: prevRound.version,
        );
        sw.stop();
        final lat = _recordLatency(sw.elapsedMilliseconds);
        state = state.copyWith(
          lastLatencyMs: lat.last,
          averageLatencyMs: lat.average,
        );
        _applyServerResponse(resp);
        return true;
      } catch (e) {
        if (mounted && state.publicRound?.version == prevRound.version) {
          state = state.copyWith(
            publicRound: prevRound,
            ownHand: prevHand,
            errorMessage: 'تعذر تنزيل الزوج: $e',
          );
        } else if (mounted) {
          state = state.copyWith(errorMessage: 'تعذر تنزيل الزوج: $e');
        }
        return false;
      } finally {
        _inFlightActionKey = null;
        if (mounted) {
          state = state.copyWith(isActionPending: false);
        }
      }
    }

    return _executeLocalDiscardPair(
      actorId: _profile.uid,
      cardIdA: cardIdA,
      cardIdB: cardIdB,
    );
  }

  /// Confirms the player has finished discarding all initial pairs ("خلصت تنزيل").
  Future<bool> confirmInitialPairs() async {
    final room = state.room;
    final pub = state.publicRound;
    if (room == null ||
        pub == null ||
        state.isActionPending ||
        _inFlightActionKey != null) {
      return false;
    }
    if (!pub.isInitialPairsPhase || pub.isInitialPairsConfirmed(_profile.uid)) {
      return false;
    }
    if (ShayebDartRulesEngine.hasResolvablePair(state.ownHand)) {
      state = state.copyWith(
        errorMessage: 'لسه معاك جوز متطابق في إيدك، نزّله الأول!',
      );
      return false;
    }

    unawaited(
        _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.buttonTap));

    if (state.isOnlineFirebase) {
      _inFlightActionKey = 'confirm:${pub.id}:${pub.version}';
      final prevRound = pub;
      final optimisticRound = _copyPublicRound(
        pub,
        initialPairsDone: [...pub.initialPairsDone, _profile.uid],
      );
      state = state.copyWith(
        isActionPending: true,
        clearError: true,
        publicRound: optimisticRound,
      );
      final sw = Stopwatch()..start();
      try {
        final resp = await bridge.confirmInitialPairs(
          roomId: room.roomId,
          expectedVersion: prevRound.version,
        );
        sw.stop();
        final lat = _recordLatency(sw.elapsedMilliseconds);
        state = state.copyWith(
          lastLatencyMs: lat.last,
          averageLatencyMs: lat.average,
        );
        _applyServerResponse(resp);
        return true;
      } catch (e) {
        if (mounted && state.publicRound?.version == prevRound.version) {
          state = state.copyWith(
            publicRound: prevRound,
            errorMessage: 'تعذر تأكيد التصفية: $e',
          );
        } else if (mounted) {
          state = state.copyWith(errorMessage: 'تعذر تأكيد التصفية: $e');
        }
        return false;
      } finally {
        _inFlightActionKey = null;
        if (mounted) {
          state = state.copyWith(isActionPending: false);
        }
      }
    }

    return _executeLocalConfirmInitialPairs(actorId: _profile.uid);
  }

  bool _executeLocalDiscardPair({
    required String actorId,
    required String cardIdA,
    required String cardIdB,
  }) {
    final room = state.room;
    final pub = state.publicRound;
    if (room == null || pub == null || pub.status != 'playing') return false;

    final actorHand = _localSecretHands[actorId] ?? const [];
    ({List<PlayingCardModel> hand, List<PlayingCardModel> discarded}) result;
    try {
      result =
          ShayebDartRulesEngine.removeSpecificPair(actorHand, cardIdA, cardIdB);
    } on ArgumentError catch (err) {
      if (actorId == _profile.uid) {
        state = state.copyWith(errorMessage: err.message.toString());
      }
      return false;
    }

    _localSecretHands[actorId] = result.hand;
    _localDiscarded.addAll(result.discarded);

    final finishOrder = List<String>.from(pub.finishOrder);
    final newlyFinished = <String>[];
    if (result.hand.isEmpty && !finishOrder.contains(actorId)) {
      finishOrder.add(actorId);
      newlyFinished.add(actorId);
    }

    final initialDone = List<String>.from(pub.initialPairsDone);
    if (pub.isInitialPairsPhase &&
        result.hand.isEmpty &&
        !initialDone.contains(actorId)) {
      initialDone.add(actorId);
    }

    _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.pairMatched);

    final messages = List<ChatMessageModel>.from(state.messages);
    final actorName = room.nicknameOf(actorId);
    messages.add(
      ChatMessageModel(
        id: 'sys_pair_${pub.version + 1}_$actorId',
        senderUid: 'system',
        senderNickname: 'قهوة الشايب',
        senderAvatar: 'system',
        type: 'system',
        text: '$actorName نزّل جوز بإيده ',
      ),
    );
    for (final escId in newlyFinished) {
      messages.add(
        ChatMessageModel(
          id: 'sys_esc_${pub.version + 1}_$escId',
          senderUid: 'system',
          senderNickname: 'قهوة الشايب',
          senderAvatar: 'system',
          type: 'system',
          text: '${room.nicknameOf(escId)} صفّى ورقه وفلت من الشايب! ',
        ),
      );
    }

    if (pub.isInitialPairsPhase) {
      if (initialDone.length >= pub.playerOrder.length) {
        _enterLocalDrawingOrFinish(
          room: room,
          pub: pub,
          finishOrder: finishOrder,
          initialDone: initialDone,
          messages: messages,
          lastMovePairsRemoved: 1,
          lastMoveActorId: actorId,
          lastMoveAction: 'discard_pair',
        );
        return true;
      }

      final nextPub = PublicRoundModel(
        id: pub.id,
        playerOrder: pub.playerOrder,
        direction: pub.direction,
        handCounts: {
          for (final pid in pub.playerOrder)
            pid: _localSecretHands[pid]!.length,
        },
        finishOrder: finishOrder,
        initialPairsDone: initialDone,
        pendingPairPlayerId: null,
        currentPlayerId: null,
        drawTargetId: null,
        turnNumber: pub.turnNumber,
        version: pub.version + 1,
        status: 'playing',
        phase: 'RESOLVING_INITIAL_PAIRS',
        loserId: null,
        discardCount: _localDiscarded.length,
        turnDeadlineMs: null,
        lastMovePairsRemoved: 1,
        lastMoveActorId: actorId,
        lastMoveTargetId: null,
        lastMoveAction: 'discard_pair',
      );

      final banner = actorId == _profile.uid
          ? (ShayebDartRulesEngine.hasResolvablePair(result.hand)
              ? ArEgStrings.pairRemoved
              : 'مفيش أجواز تانية معاك — اضغط «خلصت تنزيل»!')
          : state.bannerNotification;

      state = state.copyWith(
        publicRound: nextPub,
        ownHand: _syncLocalOwnHand(actorId),
        messages: messages,
        bannerNotification: banner,
        clearError: true,
      );
      _scheduleBotTurnIfNeeded();
      return true;
    }

    // Post-draw manual pair resolution (`RESOLVING_PAIRS`)
    final active = pub.playerOrder
        .where((pid) => _localSecretHands[pid]!.isNotEmpty)
        .toList();
    if (ShayebDartRulesEngine.hasResolvablePair(result.hand)) {
      final nextPub = PublicRoundModel(
        id: pub.id,
        playerOrder: pub.playerOrder,
        direction: pub.direction,
        handCounts: {
          for (final pid in pub.playerOrder)
            pid: _localSecretHands[pid]!.length,
        },
        finishOrder: finishOrder,
        initialPairsDone: initialDone,
        pendingPairPlayerId: actorId,
        currentPlayerId: actorId,
        drawTargetId: null,
        turnNumber: pub.turnNumber,
        version: pub.version + 1,
        status: 'playing',
        phase: 'RESOLVING_PAIRS',
        loserId: null,
        discardCount: _localDiscarded.length,
        turnDeadlineMs: room.turnTimerSeconds > 0
            ? DateTime.now().millisecondsSinceEpoch +
                room.turnTimerSeconds * 1000
            : null,
        lastMovePairsRemoved: 1,
        lastMoveActorId: actorId,
        lastMoveTargetId: null,
        lastMoveAction: 'discard_pair',
      );

      state = state.copyWith(
        publicRound: nextPub,
        ownHand: _syncLocalOwnHand(actorId),
        messages: messages,
        bannerNotification:
            actorId == _profile.uid ? ArEgStrings.postDrawPairBanner : null,
        clearError: true,
      );
      _scheduleBotTurnIfNeeded();
      return true;
    }

    if (active.length <= 1) {
      final loserId = active.isNotEmpty ? active.first : actorId;
      if (!finishOrder.contains(loserId)) finishOrder.add(loserId);
      _finishLocalRoundState(
        room: room,
        pub: pub,
        finishOrder: finishOrder,
        initialDone: initialDone,
        loserId: loserId,
        messages: messages,
        lastMovePairsRemoved: 1,
        lastMoveActorId: actorId,
        lastMoveTargetId: null,
        lastMoveAction: 'discard_pair',
        actorHandChanged: actorId == _profile.uid,
      );
      return true;
    }

    final nextTurn = ShayebDartRulesEngine.nextActiveNeighbor(
      playerOrder: pub.playerOrder,
      hands: _localSecretHands,
      fromPlayerId: actorId,
      direction: pub.direction,
    );
    final nextTarget = nextTurn == null
        ? null
        : ShayebDartRulesEngine.nextActiveNeighbor(
            playerOrder: pub.playerOrder,
            hands: _localSecretHands,
            fromPlayerId: nextTurn,
            direction: pub.direction,
          );

    final nextPub = PublicRoundModel(
      id: pub.id,
      playerOrder: pub.playerOrder,
      direction: pub.direction,
      handCounts: {
        for (final pid in pub.playerOrder) pid: _localSecretHands[pid]!.length,
      },
      finishOrder: finishOrder,
      initialPairsDone: initialDone,
      pendingPairPlayerId: null,
      currentPlayerId: nextTurn,
      drawTargetId: nextTarget,
      turnNumber: pub.turnNumber,
      version: pub.version + 1,
      status: 'playing',
      phase: 'WAITING_FOR_DRAW',
      loserId: null,
      discardCount: _localDiscarded.length,
      turnDeadlineMs: room.turnTimerSeconds > 0
          ? DateTime.now().millisecondsSinceEpoch + room.turnTimerSeconds * 1000
          : null,
      lastMovePairsRemoved: 1,
      lastMoveActorId: actorId,
      lastMoveTargetId: null,
      lastMoveAction: 'discard_pair',
    );

    if (nextTurn == _profile.uid) {
      _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.yourTurn);
    }

    state = state.copyWith(
      publicRound: nextPub,
      ownHand: _syncLocalOwnHand(actorId),
      messages: messages,
      bannerNotification: actorId == _profile.uid
          ? ArEgStrings.pairRemoved
          : (nextTurn == _profile.uid ? ArEgStrings.yourTurn : null),
      clearError: true,
    );
    _scheduleBotTurnIfNeeded();
    return true;
  }

  bool _executeLocalConfirmInitialPairs({required String actorId}) {
    final room = state.room;
    final pub = state.publicRound;
    if (room == null || pub == null || !pub.isInitialPairsPhase) return false;

    final actorHand = _localSecretHands[actorId] ?? const [];
    if (ShayebDartRulesEngine.hasResolvablePair(actorHand)) {
      if (actorId == _profile.uid) {
        state = state.copyWith(
          errorMessage: 'لسه معاك جوز متطابق في إيدك، نزّله الأول!',
        );
      }
      return false;
    }

    final initialDone = List<String>.from(pub.initialPairsDone);
    if (initialDone.contains(actorId)) return false;
    initialDone.add(actorId);

    final messages = List<ChatMessageModel>.from(state.messages);
    messages.add(
      ChatMessageModel(
        id: 'sys_done_${pub.version + 1}_$actorId',
        senderUid: 'system',
        senderNickname: 'قهوة الشايب',
        senderAvatar: 'system',
        type: 'system',
        text: '${room.nicknameOf(actorId)} خلص تنزيل أجوازه ',
      ),
    );

    if (initialDone.length >= pub.playerOrder.length) {
      _enterLocalDrawingOrFinish(
        room: room,
        pub: pub,
        finishOrder: List<String>.from(pub.finishOrder),
        initialDone: initialDone,
        messages: messages,
        lastMovePairsRemoved: 0,
        lastMoveActorId: actorId,
        lastMoveAction: 'confirm_initial_pairs',
      );
      return true;
    }

    final nextPub = PublicRoundModel(
      id: pub.id,
      playerOrder: pub.playerOrder,
      direction: pub.direction,
      handCounts: {
        for (final pid in pub.playerOrder) pid: _localSecretHands[pid]!.length,
      },
      finishOrder: pub.finishOrder,
      initialPairsDone: initialDone,
      pendingPairPlayerId: null,
      currentPlayerId: null,
      drawTargetId: null,
      turnNumber: pub.turnNumber,
      version: pub.version + 1,
      status: 'playing',
      phase: 'RESOLVING_INITIAL_PAIRS',
      loserId: null,
      discardCount: _localDiscarded.length,
      turnDeadlineMs: null,
      lastMovePairsRemoved: 0,
      lastMoveActorId: actorId,
      lastMoveTargetId: null,
      lastMoveAction: 'confirm_initial_pairs',
    );

    state = state.copyWith(
      publicRound: nextPub,
      messages: messages,
      bannerNotification: actorId == _profile.uid
          ? 'تمام! مستنيين باقي اللعيبة يخلّصوا تنزيل...'
          : state.bannerNotification,
      clearError: true,
    );
    _scheduleBotTurnIfNeeded();
    return true;
  }

  void _enterLocalDrawingOrFinish({
    required RoomStateModel room,
    required PublicRoundModel pub,
    required List<String> finishOrder,
    required List<String> initialDone,
    required List<ChatMessageModel> messages,
    required int lastMovePairsRemoved,
    required String lastMoveActorId,
    required String lastMoveAction,
  }) {
    final active = pub.playerOrder
        .where((pid) => _localSecretHands[pid]!.isNotEmpty)
        .toList();
    if (active.length <= 1) {
      final loserId = active.isNotEmpty ? active.first : pub.playerOrder.last;
      if (!finishOrder.contains(loserId)) finishOrder.add(loserId);
      _finishLocalRoundState(
        room: room,
        pub: pub,
        finishOrder: finishOrder,
        initialDone: initialDone,
        loserId: loserId,
        messages: messages,
        lastMovePairsRemoved: lastMovePairsRemoved,
        lastMoveActorId: lastMoveActorId,
        lastMoveTargetId: null,
        lastMoveAction: lastMoveAction,
        actorHandChanged: lastMoveActorId == _profile.uid,
      );
      return;
    }

    final startIdx = (max(0, room.roundNumber - 1)) % pub.playerOrder.length;
    var firstPlayer = active.first;
    for (var k = 0; k < pub.playerOrder.length; k++) {
      final candidate =
          pub.playerOrder[(startIdx + k) % pub.playerOrder.length];
      if (_localSecretHands[candidate]!.isNotEmpty) {
        firstPlayer = candidate;
        break;
      }
    }
    final drawTarget = ShayebDartRulesEngine.nextActiveNeighbor(
      playerOrder: pub.playerOrder,
      hands: _localSecretHands,
      fromPlayerId: firstPlayer,
      direction: pub.direction,
    );

    final firstName = room.nicknameOf(firstPlayer);
    messages.add(
      ChatMessageModel(
        id: 'sys_drawstart_${pub.version + 1}',
        senderUid: 'system',
        senderNickname: 'قهوة الشايب',
        senderAvatar: 'system',
        type: 'system',
        text: 'كل اللعيبة خلصوا تنزيل! دور $firstName يبدأ السحب ',
      ),
    );

    final nextPub = PublicRoundModel(
      id: pub.id,
      playerOrder: pub.playerOrder,
      direction: pub.direction,
      handCounts: {
        for (final pid in pub.playerOrder) pid: _localSecretHands[pid]!.length,
      },
      finishOrder: finishOrder,
      initialPairsDone: initialDone,
      pendingPairPlayerId: null,
      currentPlayerId: firstPlayer,
      drawTargetId: drawTarget,
      turnNumber: pub.turnNumber,
      version: pub.version + 1,
      status: 'playing',
      phase: 'WAITING_FOR_DRAW',
      loserId: null,
      discardCount: _localDiscarded.length,
      turnDeadlineMs: room.turnTimerSeconds > 0
          ? DateTime.now().millisecondsSinceEpoch + room.turnTimerSeconds * 1000
          : null,
      lastMovePairsRemoved: lastMovePairsRemoved,
      lastMoveActorId: lastMoveActorId,
      lastMoveTargetId: null,
      lastMoveAction: lastMoveAction,
    );

    if (firstPlayer == _profile.uid) {
      _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.yourTurn);
    }

    state = state.copyWith(
      publicRound: nextPub,
      ownHand: _syncLocalOwnHand(lastMoveActorId),
      messages: messages,
      bannerNotification: firstPlayer == _profile.uid
          ? ArEgStrings.yourTurn
          : 'بدأ السحب! دور $firstName',
      clearError: true,
    );
    _scheduleBotTurnIfNeeded();
  }

  List<PlayingCardModel> _syncLocalOwnHand(String actorId) {
    if (actorId == _profile.uid) {
      return List<PlayingCardModel>.from(
          _localSecretHands[_profile.uid] ?? const []);
    }
    final authSet = {
      for (final c
          in _localSecretHands[_profile.uid] ?? const <PlayingCardModel>[])
        c.id: c,
    };
    final preserved =
        state.ownHand.where((c) => authSet.containsKey(c.id)).toList();
    if (preserved.length == authSet.length) {
      return preserved;
    }
    return List<PlayingCardModel>.from(
        _localSecretHands[_profile.uid] ?? const []);
  }

  /// Draws a card from the legal target opponent.
  Future<void> drawCardFromTarget(int cardIndex) async {
    final room = state.room;
    final pub = state.publicRound;
    if (room == null ||
        pub == null ||
        state.isActionPending ||
        _inFlightActionKey != null) {
      return;
    }
    if (!pub.isWaitingForDraw || pub.currentPlayerId != _profile.uid) {
      if (pub.isInitialPairsPhase) {
        state = state.copyWith(
          errorMessage: 'استنى لما كل اللعيبة يخلّصوا تنزيل أجوازهم الأول!',
        );
      } else if (pub.isResolvingPostDrawPair &&
          pub.pendingPairPlayerId == _profile.uid) {
        state = state.copyWith(
          errorMessage: 'نزّل الجوز اللي معاك الأول قبل السحب الجاي!',
        );
      }
      return;
    }

    if (state.isOnlineFirebase) {
      _inFlightActionKey = 'draw:${pub.id}:${pub.version}:$cardIndex';
      final prevRound = pub;
      final updatedCounts = Map<String, int>.from(pub.handCounts);
      final targetId = pub.drawTargetId;
      if (targetId != null && (updatedCounts[targetId] ?? 0) > 0) {
        updatedCounts[targetId] = updatedCounts[targetId]! - 1;
        updatedCounts[_profile.uid] = (updatedCounts[_profile.uid] ?? 0) + 1;
      }
      state = state.copyWith(
        isActionPending: true,
        clearError: true,
        publicRound: _copyPublicRound(pub, handCounts: updatedCounts),
      );
      final sw = Stopwatch()..start();
      try {
        final resp = await bridge.drawCard(
          roomId: room.roomId,
          cardIndex: cardIndex,
          expectedVersion: prevRound.version,
        );
        sw.stop();
        final lat = _recordLatency(sw.elapsedMilliseconds);
        state = state.copyWith(
          lastLatencyMs: lat.last,
          averageLatencyMs: lat.average,
        );
        _applyServerResponse(resp);
      } catch (e) {
        if (mounted && state.publicRound?.version == prevRound.version) {
          state = state.copyWith(
            publicRound: prevRound,
            errorMessage: 'السحبة ما ظبطتش: $e',
          );
        } else if (mounted) {
          state = state.copyWith(errorMessage: 'السحبة ما ظبطتش: $e');
        }
      } finally {
        _inFlightActionKey = null;
        if (mounted) {
          state = state.copyWith(isActionPending: false);
        }
      }
      return;
    }

    _executeLocalDraw(actorId: _profile.uid, cardIndex: cardIndex);
  }

  void _executeLocalDraw({required String actorId, required int cardIndex}) {
    final room = state.room;
    final pub = state.publicRound;
    if (room == null || pub == null || !pub.isWaitingForDraw) return;
    if (pub.currentPlayerId != actorId) return;

    final targetId = ShayebDartRulesEngine.nextActiveNeighbor(
      playerOrder: pub.playerOrder,
      hands: _localSecretHands,
      fromPlayerId: actorId,
      direction: pub.direction,
    );
    if (targetId == null) return;

    final targetHand =
        List<PlayingCardModel>.from(_localSecretHands[targetId]!);
    if (cardIndex < 0 || cardIndex >= targetHand.length) return;

    final drawnCard = targetHand.removeAt(cardIndex);
    final actorHand = [..._localSecretHands[actorId]!, drawnCard];

    _localSecretHands[targetId] = targetHand;
    _localSecretHands[actorId] = actorHand;

    final finishOrder = List<String>.from(pub.finishOrder);
    final newlyFinished = <String>[];
    if (_localSecretHands[targetId]!.isEmpty &&
        !finishOrder.contains(targetId)) {
      finishOrder.add(targetId);
      newlyFinished.add(targetId);
    }

    final newMessages = List<ChatMessageModel>.from(state.messages);
    for (final escapedId in newlyFinished) {
      newMessages.add(
        ChatMessageModel(
          id: 'sys_esc_${pub.version + 1}_$escapedId',
          senderUid: 'system',
          senderNickname: 'قهوة الشايب',
          senderAvatar: 'system',
          type: 'system',
          text: '${room.nicknameOf(escapedId)} صفّى ورقه وفلت من الشايب! ',
        ),
      );
    }

    _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.cardDraw);

    final createdPair = ShayebDartRulesEngine.hasResolvablePair(actorHand);
    if (createdPair) {
      final nextPub = PublicRoundModel(
        id: pub.id,
        playerOrder: pub.playerOrder,
        direction: pub.direction,
        handCounts: {
          for (final pid in pub.playerOrder)
            pid: _localSecretHands[pid]!.length,
        },
        finishOrder: finishOrder,
        initialPairsDone: pub.initialPairsDone,
        pendingPairPlayerId: actorId,
        currentPlayerId: actorId,
        drawTargetId: null,
        turnNumber: pub.turnNumber + 1,
        version: pub.version + 1,
        status: 'playing',
        phase: 'RESOLVING_PAIRS',
        loserId: null,
        discardCount: _localDiscarded.length,
        turnDeadlineMs: room.turnTimerSeconds > 0
            ? DateTime.now().millisecondsSinceEpoch +
                room.turnTimerSeconds * 1000
            : null,
        lastMovePairsRemoved: 0,
        lastMoveActorId: actorId,
        lastMoveTargetId: targetId,
        lastMoveAction: 'draw',
      );

      final updatedOwn = actorId == _profile.uid
          ? [...state.ownHand, drawnCard]
          : _syncLocalOwnHand(actorId);
      state = state.copyWith(
        publicRound: nextPub,
        ownHand: updatedOwn,
        messages: newMessages,
        bannerNotification: actorId == _profile.uid
            ? ArEgStrings.postDrawPairBanner
            : '${room.nicknameOf(actorId)} سحب ورقة وبيجهز ينزّل جوز...',
        clearError: true,
      );
      _scheduleBotTurnIfNeeded();
      return;
    }

    final active = pub.playerOrder
        .where((pid) => _localSecretHands[pid]!.isNotEmpty)
        .toList();
    if (active.length == 1) {
      final loserId = active.first;
      if (!finishOrder.contains(loserId)) finishOrder.add(loserId);
      _finishLocalRoundState(
        room: room,
        pub: pub,
        finishOrder: finishOrder,
        initialDone: pub.initialPairsDone,
        loserId: loserId,
        messages: newMessages,
        lastMovePairsRemoved: 0,
        lastMoveActorId: actorId,
        lastMoveTargetId: targetId,
        lastMoveAction: 'draw',
        incrementTurn: true,
        actorHandChanged: actorId == _profile.uid,
        extraDrawnCardForLocal: actorId == _profile.uid ? drawnCard : null,
      );
      return;
    }

    final nextTurn = ShayebDartRulesEngine.nextActiveNeighbor(
      playerOrder: pub.playerOrder,
      hands: _localSecretHands,
      fromPlayerId: actorId,
      direction: pub.direction,
    );
    final nextTarget = nextTurn == null
        ? null
        : ShayebDartRulesEngine.nextActiveNeighbor(
            playerOrder: pub.playerOrder,
            hands: _localSecretHands,
            fromPlayerId: nextTurn,
            direction: pub.direction,
          );

    final nextPub = PublicRoundModel(
      id: pub.id,
      playerOrder: pub.playerOrder,
      direction: pub.direction,
      handCounts: {
        for (final pid in pub.playerOrder) pid: _localSecretHands[pid]!.length,
      },
      finishOrder: finishOrder,
      initialPairsDone: pub.initialPairsDone,
      pendingPairPlayerId: null,
      currentPlayerId: nextTurn,
      drawTargetId: nextTarget,
      turnNumber: pub.turnNumber + 1,
      version: pub.version + 1,
      status: 'playing',
      phase: 'WAITING_FOR_DRAW',
      loserId: null,
      discardCount: _localDiscarded.length,
      turnDeadlineMs: room.turnTimerSeconds > 0
          ? DateTime.now().millisecondsSinceEpoch + room.turnTimerSeconds * 1000
          : null,
      lastMovePairsRemoved: 0,
      lastMoveActorId: actorId,
      lastMoveTargetId: targetId,
      lastMoveAction: 'draw',
    );

    String? banner;
    if (actorId == _profile.uid && drawnCard.isElShayeb) {
      _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.kingReveal);
      banner = ArEgStrings.holdingShayebWarning;
    } else if (nextTurn == _profile.uid) {
      _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.yourTurn);
      banner = ArEgStrings.yourTurn;
    }

    final updatedOwn = actorId == _profile.uid
        ? [...state.ownHand, drawnCard]
        : _syncLocalOwnHand(actorId);

    state = state.copyWith(
      publicRound: nextPub,
      ownHand: updatedOwn,
      messages: newMessages,
      bannerNotification: banner,
      clearError: true,
    );

    _scheduleBotTurnIfNeeded();
  }

  void _finishLocalRoundState({
    required RoomStateModel room,
    required PublicRoundModel pub,
    required List<String> finishOrder,
    required List<String> initialDone,
    required String loserId,
    required List<ChatMessageModel> messages,
    required int lastMovePairsRemoved,
    required String lastMoveActorId,
    required String? lastMoveTargetId,
    required String lastMoveAction,
    bool incrementTurn = false,
    bool actorHandChanged = false,
    PlayingCardModel? extraDrawnCardForLocal,
  }) {
    _botTimer?.cancel();
    state = state.copyWith(
      isActionPending: true,
      awaitingLocalReveal: true,
      clearBotCue: true,
    );
    _botTimer = Timer(_botPolicy.variation(2000, 3000), () {
      if (!mounted ||
          state.isOnlineFirebase ||
          state.room?.roomId != room.roomId ||
          state.publicRound?.id != pub.id ||
          !state.awaitingLocalReveal) {
        return;
      }
      _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.roundLost);

      final pts = ShayebDartRulesEngine.roundPoints(finishOrder);
      final newScores = Map<String, int>.from(room.scores);
      final newLosses = Map<String, int>.from(room.losses);
      final newFirsts = Map<String, int>.from(room.firstFinishes);

      for (final p in room.players) {
        newScores[p.uid] = (newScores[p.uid] ?? 0) + (pts[p.uid] ?? 0);
      }
      newLosses[loserId] = (newLosses[loserId] ?? 0) + 1;
      if (finishOrder.isNotEmpty) {
        final firstUid = finishOrder.first;
        newFirsts[firstUid] = (newFirsts[firstUid] ?? 0) + 1;
      }

      final isMatchOver = room.roundNumber >= room.totalRounds;
      final shouldChallenge = room.challengeMode == 'every_round' ||
          (room.challengeMode == 'end_of_match' && isMatchOver);

      ActiveChallengeModel? assignedChallenge;
      if (shouldChallenge) {
        final candidates = kEgyptianChallengesCatalog
            .where((c) => !_localUsedChallenges.contains(c.id))
            .toList();
        final pool =
            candidates.isNotEmpty ? candidates : kEgyptianChallengesCatalog;
        final picked = pool[Random().nextInt(pool.length)];
        _localUsedChallenges.add(picked.id);
        assignedChallenge = ActiveChallengeModel(
          instanceId: 'ch_round_${room.roundNumber}',
          roundNumber: room.roundNumber,
          loserUid: loserId,
          loserNickname: room.nicknameOf(loserId),
          challenge: picked,
          status: 'pending',
          redrawCount: 0,
        );
      }

      final loserName = room.nicknameOf(loserId);
      messages.add(
        ChatMessageModel(
          id: 'sys_end_${room.roundNumber}',
          senderUid: 'system',
          senderNickname: 'قهوة الشايب',
          senderAvatar: 'system',
          type: 'system',
          text:
              'الشايب لبس في $loserName!  ${assignedChallenge != null ? "والحكم عليه: «${assignedChallenge.challenge.title}»" : ""}',
        ),
      );

      final nextPub = PublicRoundModel(
        id: pub.id,
        playerOrder: pub.playerOrder,
        direction: pub.direction,
        handCounts: {
          for (final pid in pub.playerOrder)
            pid: _localSecretHands[pid]!.length,
        },
        finishOrder: finishOrder,
        initialPairsDone: initialDone,
        pendingPairPlayerId: null,
        currentPlayerId: null,
        drawTargetId: null,
        turnNumber: incrementTurn ? pub.turnNumber + 1 : pub.turnNumber,
        version: pub.version + 1,
        status: 'finished',
        phase: 'ROUND_COMPLETED',
        loserId: loserId,
        discardCount: _localDiscarded.length,
        turnDeadlineMs: null,
        lastMovePairsRemoved: lastMovePairsRemoved,
        lastMoveActorId: lastMoveActorId,
        lastMoveTargetId: lastMoveTargetId,
        lastMoveAction: lastMoveAction,
      );

      final updatedRoom = _copyRoom(
        room,
        status: isMatchOver ? 'finished' : 'round_results',
        scores: newScores,
        losses: newLosses,
        firstFinishes: newFirsts,
        activeChallenge: assignedChallenge,
      );

      final nextOwn = extraDrawnCardForLocal != null
          ? [...state.ownHand, extraDrawnCardForLocal]
          : (actorHandChanged
              ? List<PlayingCardModel>.from(
                  _localSecretHands[_profile.uid] ?? const [])
              : _syncLocalOwnHand(lastMoveActorId));

      state = state.copyWith(
        room: updatedRoom,
        isActionPending: false,
        awaitingLocalReveal: false,
        publicRound: nextPub,
        ownHand: nextOwn,
        messages: messages,
        bannerNotification: 'الشايب لبس في $loserName! ',
        clearError: true,
      );
    });
  }

  BotPersonality? _botForPhase(PublicRoundModel round) {
    if (round.isInitialPairsPhase) {
      for (final uid in round.playerOrder) {
        final bot = BotPersonality.forPlayer(uid);
        if (bot != null && !round.initialPairsDone.contains(uid)) return bot;
      }
      return null;
    }
    return BotPersonality.forPlayer(round.isResolvingPostDrawPair
        ? round.pendingPairPlayerId
        : round.currentPlayerId);
  }

  void _scheduleBotTurnIfNeeded() {
    if (state.isOnlineFirebase) return;
    final round = state.publicRound;
    final bot = round == null ? null : _botForPhase(round);
    if (round == null || round.status != 'playing' || bot == null) {
      _botTimer?.cancel();
      if (state.botCue != null) state = state.copyWith(clearBotCue: true);
      return;
    }
    if (_botTimer?.isActive == true && state.botCue?.actor == bot) return;
    _botTimer?.cancel();
    if (round.isWaitingForDraw) {
      if (bot == BotPersonality.prince) {
        _queueBotStage(
            round,
            bot,
            BotStage.sorting,
            const Duration(milliseconds: 450),
            () => _prepareBotDraw(round, bot, alreadySpentMs: 450));
      } else {
        _prepareBotDraw(round, bot);
      }
    } else {
      _queueBotStage(round, bot, BotStage.checking,
          _botPolicy.variation(1000, 2000), () => _prepareBotPair(round, bot));
    }
  }

  void _queueBotStage(PublicRoundModel round, BotPersonality bot,
      BotStage stage, Duration duration, void Function() perform) {
    _botTimer = Timer(duration, () {
      if (!mounted || state.isOnlineFirebase) return;
      final current = state.publicRound;
      if (current == null ||
          current.id != round.id ||
          current.status != 'playing' ||
          current.phase != round.phase ||
          _botForPhase(current) != bot) {
        return;
      }
      perform();
    });
    state = state.copyWith(botCue: BotCue(bot, stage));
  }

  void _prepareBotDraw(PublicRoundModel round, BotPersonality bot,
      {int alreadySpentMs = 0}) {
    final duration =
        _botPolicy.think(bot) - Duration(milliseconds: alreadySpentMs);
    _queueBotStage(round, bot, BotStage.thinking, duration, () {
      _queueBotStage(round, bot, BotStage.hesitating, _botPolicy.pick(bot), () {
        _queueBotStage(round, bot, BotStage.drawing, botDrawDuration, () {
          _queueBotStage(
              round, bot, BotStage.placing, const Duration(seconds: 1), () {
            final target = state.publicRound?.drawTargetId;
            final visibleCount = state.publicRound?.handCounts[target] ?? 0;
            if (target == null || visibleCount < 1) {
              state = state.copyWith(clearBotCue: true);
              return;
            }
            final key = (bot.id, target);
            final selected = _botPolicy.selectFaceDownSlot(
              visibleCount: visibleCount,
              difficulty: state.botDifficulty,
              previousSlot: _botPreviousSlots[key],
            );
            _botPreviousSlots[key] = selected;
            state = state.copyWith(clearBotCue: true);
            _executeLocalDraw(actorId: bot.id, cardIndex: selected);
          });
        });
      });
    });
  }

  void _prepareBotPair(PublicRoundModel round, BotPersonality bot) {
    final ownHand = _localSecretHands[bot.id] ?? const [];
    final pair = _botPolicy.findPair(ownHand, state.botDifficulty, bot);
    if (pair == null) {
      state = state.copyWith(clearBotCue: true);
      if (round.isInitialPairsPhase) {
        _executeLocalConfirmInitialPairs(actorId: bot.id);
      }
      return;
    }
    void discard() {
      state = state.copyWith(clearBotCue: true);
      if (_executeLocalDiscardPair(
          actorId: bot.id, cardIdA: pair.$1, cardIdB: pair.$2)) {
        _showReaction(bot.id, bot.pairLine);
      }
    }

    _queueBotStage(round, bot, BotStage.discarding, botDiscardDuration, () {
      if (round.isResolvingPostDrawPair) {
        _queueBotStage(
            round, bot, BotStage.passing, const Duration(seconds: 1), discard);
      } else {
        discard();
      }
    });
  }

  /// Safe local sorting or shuffling of the player's own visual hand display.
  void reorderOwnHand({required bool sortByRank}) {
    final hand = List<PlayingCardModel>.from(state.ownHand);
    if (sortByRank) {
      hand.sort((a, b) =>
          ShayebDartRulesEngine.ranks.indexOf(a.rank) -
          ShayebDartRulesEngine.ranks.indexOf(b.rank));
    } else {
      hand.shuffle();
    }
    unawaited(
        _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.buttonTap));
    state = state.copyWith(ownHand: hand);
  }

  static String inferImageMimeType(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }

  /// Uploads an image (<= 2 MB) to private Supabase Storage and returns its durable mediaId.
  Future<String?> uploadRoomImage({
    required Uint8List bytes,
    required String fileName,
    String? contentType,
    String? challengeInstanceId,
  }) async {
    final room = state.room;
    if (room == null || !state.isOnlineFirebase) return null;
    if (bytes.isEmpty || bytes.length > 2097152) {
      state = state.copyWith(
          errorMessage: 'حجم الصورة لازم يكون أقل من ٢ ميجابايت');
      return null;
    }
    final resolvedMime = contentType ?? inferImageMimeType(fileName);
    try {
      return await bridge.uploadChallengeEvidence(
        roomId: room.roomId,
        challengeInstanceId: challengeInstanceId ?? '',
        bytes: bytes,
        fileName: fileName,
        contentType: resolvedMime,
      );
    } catch (e) {
      state = state.copyWith(errorMessage: 'تعذر رفع الصورة: $e');
      return null;
    }
  }

  Future<void> handleChallengeAction({
    required String action, // 'complete' | 'skip' | 'redraw'
    String? proofText,
    String? proofMediaId,
  }) async {
    final room = state.room;
    final current = room?.activeChallenge;
    if (room == null || current == null) return;
    await _ref
        .read(soundServiceProvider)
        .trigger(ShayebSoundEvent.challengeReveal);

    if (state.isOnlineFirebase) {
      try {
        await bridge.handleChallengeAction(
          roomId: room.roomId,
          action: action,
          proofText: proofText,
          proofMediaId: proofMediaId,
        );
      } catch (e) {
        state = state.copyWith(errorMessage: 'مش قادرين نحدث الحكم: $e');
      }
      return;
    }

    if (action == 'redraw') {
      if (current.redrawCount >= 2) {
        state = state.copyWith(
          errorMessage: 'استنفذت محاولات تغيير الحكم في الجولة دي!',
        );
        return;
      }
      final candidates = kEgyptianChallengesCatalog
          .where((c) => c.id != current.challenge.id)
          .toList();
      final picked = candidates[Random().nextInt(candidates.length)];
      final updatedChallenge = ActiveChallengeModel(
        instanceId: current.instanceId,
        roundNumber: current.roundNumber,
        loserUid: current.loserUid,
        loserNickname: current.loserNickname,
        challenge: picked,
        status: 'pending',
        redrawCount: current.redrawCount + 1,
      );
      state = state.copyWith(
        room: _copyRoom(room, activeChallenge: updatedChallenge),
      );
      return;
    }

    final updatedChallenge = ActiveChallengeModel(
      instanceId: current.instanceId,
      roundNumber: current.roundNumber,
      loserUid: current.loserUid,
      loserNickname: current.loserNickname,
      challenge: current.challenge,
      status: action == 'complete' ? 'completed' : 'skipped',
      redrawCount: current.redrawCount,
      proofText: proofText,
    );

    final msgText = action == 'complete'
        ? '${current.loserNickname} نفّذ الحكم «${current.challenge.title}» برجولة! ${proofText != null && proofText.trim().isNotEmpty ? "\n «${proofText.trim()}»" : ""}'
        : '${current.loserNickname} عدّى الحكم المرة دي ';

    state = state.copyWith(
      room: _copyRoom(room, activeChallenge: updatedChallenge),
      messages: [
        ...state.messages,
        ChatMessageModel(
          id: 'sys_ch_${DateTime.now().millisecondsSinceEpoch}',
          senderUid: 'system',
          senderNickname: 'قهوة الشايب',
          senderAvatar: 'system',
          type: 'system',
          text: msgText,
        ),
      ],
    );
  }

  Future<void> startNextRound() async {
    final room = state.room;
    if (room == null) return;
    await _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.cardShuffle);

    if (state.isOnlineFirebase) {
      try {
        await bridge.startNextRound(room.roomId);
      } catch (e) {
        state = state.copyWith(errorMessage: 'تعذر بدء الجولة الجديدة: $e');
      }
      return;
    }

    if (room.roundNumber < room.totalRounds) {
      _startLocalRound(roundNumber: room.roundNumber + 1);
    }
  }

  Future<void> rematch() async {
    final room = state.room;
    if (room == null) return;
    await _ref.read(soundServiceProvider).trigger(ShayebSoundEvent.buttonTap);

    if (state.isOnlineFirebase) {
      try {
        await bridge.rematchRoom(room.roomId);
      } catch (e) {
        state = state.copyWith(errorMessage: 'تعذر إعادة الماتش: $e');
      }
      return;
    }

    final zeroMap = {for (final p in room.players) p.uid: 0};
    state = state.copyWith(
      room: _copyRoom(
        room,
        status: 'waiting',
        roundNumber: 0,
        scores: zeroMap,
        losses: Map<String, int>.from(zeroMap),
        firstFinishes: Map<String, int>.from(zeroMap),
        clearChallenge: true,
      ),
    );
  }

  Future<void> sendChatMessage(String text, {String type = 'user'}) async {
    final room = state.room;
    if (room == null) return;
    final cleaned = text.replaceAll(RegExp(r'[<>]'), '').trim();
    if (cleaned.isEmpty) return;

    if (type == 'reaction') {
      _showReaction(_profile.uid, cleaned);
    }

    if (state.isOnlineFirebase) {
      try {
        await bridge.sendChatMessage(
          roomId: room.roomId,
          senderNickname: _profile.nickname,
          senderAvatar: _profile.avatarId,
          text: cleaned,
          type: type,
        );
      } catch (error) {
        state = state.copyWith(errorMessage: 'الرسالة ما اتبعتتش: $error');
      }
      return;
    }

    state = state.copyWith(
      messages: [
        ...state.messages,
        ChatMessageModel(
          id: 'msg_${DateTime.now().microsecondsSinceEpoch}',
          senderUid: _profile.uid,
          senderNickname: _profile.nickname,
          senderAvatar: _profile.avatarId,
          type: type,
          text: cleaned,
        ),
      ],
    );
  }

  void _showReaction(String uid, String text) {
    _reactionTimers.remove(uid)?.cancel();
    state =
        state.copyWith(activeReactions: {...state.activeReactions, uid: text});
    _reactionTimers[uid] = Timer(const Duration(seconds: 3), () {
      _reactionTimers.remove(uid);
      if (!mounted) return;
      final next = Map<String, String>.of(state.activeReactions)..remove(uid);
      state = state.copyWith(activeReactions: next);
    });
  }

  Future<void> leaveCurrentRoom() async {
    _botTimer?.cancel();
    final roomId = _onlineRoomId;
    _stopRoomWatch();
    if (roomId != null && state.connection == RoomConnection.connected) {
      try {
        await bridge.leaveRoom(roomId).timeout(const Duration(seconds: 8));
      } catch (_) {}
    }
    if (mounted) state = const ActiveGameSessionState();
  }

  RoomStateModel _copyRoom(
    RoomStateModel r, {
    String? status,
    int? roundNumber,
    List<RoomPlayerModel>? players,
    Map<String, int>? scores,
    Map<String, int>? losses,
    Map<String, int>? firstFinishes,
    ActiveChallengeModel? activeChallenge,
    bool clearChallenge = false,
  }) {
    return RoomStateModel(
      roomId: r.roomId,
      code: r.code,
      title: r.title,
      hostId: r.hostId,
      visibility: r.visibility,
      maxPlayers: r.maxPlayers,
      totalRounds: r.totalRounds,
      direction: r.direction,
      challengeMode: r.challengeMode,
      challengeV2Level: r.challengeV2Level,
      challengeV2: r.challengeV2,
      turnTimerSeconds: r.turnTimerSeconds,
      status: status ?? r.status,
      roundNumber: roundNumber ?? r.roundNumber,
      players: players ?? r.players,
      scores: scores ?? r.scores,
      losses: losses ?? r.losses,
      firstFinishes: firstFinishes ?? r.firstFinishes,
      activeChallenge:
          clearChallenge ? null : (activeChallenge ?? r.activeChallenge),
    );
  }

  void _cancelSubscriptions() {
    _streamGeneration++;
    _syncTimeout?.cancel();
    _syncTimeout = null;
    _handRescueTimer?.cancel();
    _handRescueTimer = null;
    unawaited(_roomSub?.cancel());
    unawaited(_roundSub?.cancel());
    unawaited(_broadcastSub?.cancel());
    unawaited(_handSub?.cancel());
    unawaited(_chatSub?.cancel());
    _roomSub = null;
    _roundSub = null;
    _broadcastSub = null;
    _handSub = null;
    _chatSub = null;
  }

  void _stopRoomWatch() {
    _onlineRoomId = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    for (final timer in _reactionTimers.values) {
      timer.cancel();
    }
    _reactionTimers.clear();
    _cancelSubscriptions();
  }

  @override
  void dispose() {
    _botTimer?.cancel();
    _stopRoomWatch();
    super.dispose();
  }
}
