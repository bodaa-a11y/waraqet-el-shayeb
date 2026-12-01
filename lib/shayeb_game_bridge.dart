import 'dart:async';
import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/media/media_storage_service.dart';

/// Lightweight document snapshot abstraction preserving backwards-compatibility
/// with the Firestore snapshot interface used across the Flutter controllers.
class ShayebDocSnapshot<T> {
  const ShayebDocSnapshot({required this.exists, this.dataMap, this.id = ''});
  final String id;
  final bool exists;
  final T? dataMap;
  T? data() => dataMap;
}

/// Lightweight collection snapshot abstraction preserving backwards-compatibility.
class ShayebQuerySnapshot<T> {
  const ShayebQuerySnapshot(this.docs);
  final List<ShayebDocSnapshot<T>> docs;
}

/// Canonical Flutter-to-Supabase bridge for El Shayeb Online (الشايب أونلاين).
///
/// Communicates with PostgreSQL via Supabase Edge Functions (`game` and `media`),
/// listens to Realtime subscriptions for authoritative state, and enforces RLS.
class ShayebGameBridge {
  ShayebGameBridge({
    SupabaseClient? client,
    MediaStorageService? mediaStorage,
  })  : _client = client ?? Supabase.instance.client,
        _mediaStorage =
            mediaStorage ?? SupabaseMediaStorageService(client: client);

  final SupabaseClient _client;
  final MediaStorageService _mediaStorage;
  Future<String>? _signIn;
  int _roomWatchSequence = 0;

  SupabaseClient get client => _client;

  Future<String> ensureAnonymousLogin() {
    final existing = _client.auth.currentUser;
    if (existing != null) return Future.value(existing.id);
    return _signIn ??=
        _createAnonymousSession().whenComplete(() => _signIn = null);
  }

  Future<String> _createAnonymousSession() async {
    final res = await _client.auth.signInAnonymously();
    return res.user?.id ?? (throw StateError('فشل تسجيل الدخول، جرّب تاني'));
  }

  String get uid {
    final value = _client.auth.currentUser?.id;
    if (value == null) throw StateError('لازم تدخل اللعبة الأول');
    return value;
  }

  Future<void> savePlayerProfile({
    required String nickname,
    required String avatarId,
  }) async {
    await ensureAnonymousLogin();
    await _invokeGame('saveProfile', {
      'nickname': nickname.trim(),
      'avatarId': avatarId,
    });
  }

  // ---------------------------------------------------------------------------
  // 1. createRoom
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> createRoom({
    required String nickname,
    String avatarId = 'avatar_1',
    String? title,
    int maxPlayers = 4,
    int totalRounds = 5,
    String direction = 'clockwise',
    String visibility = 'private',
    String challengeMode = 'every_round',
    String? challengeLevel,
    List<Map<String, dynamic>> customChallenges = const [],
    int turnTimerSeconds = 45,
  }) async {
    await ensureAnonymousLogin();
    final res = await _invokeGame('createRoom', {
      'nickname': nickname,
      'avatarId': avatarId,
      if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
      'maxPlayers': maxPlayers,
      'totalRounds': totalRounds,
      'direction': direction,
      'visibility': visibility,
      'challengeMode': challengeMode,
      if (challengeLevel != null) 'challengeLevel': challengeLevel,
      if (customChallenges.isNotEmpty) 'customChallenges': customChallenges,
      'turnTimerSeconds': turnTimerSeconds,
    });
    return res;
  }

  // ---------------------------------------------------------------------------
  // 2. joinRoomByCode & joinRoom
  // ---------------------------------------------------------------------------
  Future<String> joinRoomByCode({
    String? code,
    String? roomId,
    required String nickname,
    String avatarId = 'avatar_1',
  }) async {
    await ensureAnonymousLogin();
    final res = await _invokeGame('joinRoomByCode', {
      if (code != null) 'code': code.trim().toUpperCase(),
      if (roomId != null) 'roomId': roomId.trim(),
      'nickname': nickname,
      'avatarId': avatarId,
    });
    return res['roomId'] as String;
  }

  Future<String> joinRoom({
    String? code,
    String? roomId,
    required String nickname,
    String avatarId = 'avatar_1',
  }) =>
      joinRoomByCode(
        code: code,
        roomId: roomId,
        nickname: nickname,
        avatarId: avatarId,
      );

  // ---------------------------------------------------------------------------
  // 3. leaveRoom & kickPlayer
  // ---------------------------------------------------------------------------
  Future<void> leaveRoom(String roomId) async {
    await _invokeGame('leaveRoom', {'roomId': roomId});
  }

  Future<void> kickPlayer(
      {required String roomId, required String targetUid}) async {
    await _invokeGame('kickPlayer', {
      'roomId': roomId,
      'targetUid': targetUid,
    });
  }

  // ---------------------------------------------------------------------------
  // 4. setPlayerReady & setReady
  // ---------------------------------------------------------------------------
  Future<void> setPlayerReady(String roomId, bool ready) async {
    await _invokeGame('setPlayerReady', {'roomId': roomId, 'ready': ready});
  }

  Future<void> setReady(String roomId, bool ready) =>
      setPlayerReady(roomId, ready);

  // ---------------------------------------------------------------------------
  // 5. updateRoomSettings
  // ---------------------------------------------------------------------------
  Future<void> updateRoomSettings({
    required String roomId,
    required int maxPlayers,
    required int totalRounds,
    required String direction,
    required String visibility,
    required String challengeMode,
    required int turnTimerSeconds,
  }) async {
    await _invokeGame('updateRoomSettings', {
      'roomId': roomId,
      'maxPlayers': maxPlayers,
      'totalRounds': totalRounds,
      'direction': direction,
      'visibility': visibility,
      'challengeMode': challengeMode,
      'turnTimerSeconds': turnTimerSeconds,
    });
  }

  // ---------------------------------------------------------------------------
  // 6. startGame & startMatch
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> startGame(String roomId) async {
    return await _invokeGame('startGame', {'roomId': roomId});
  }

  Future<Map<String, dynamic>> startMatch(String roomId) => startGame(roomId);

  // ---------------------------------------------------------------------------
  // 7. drawCard, discardPair, confirmInitialPairs & claimTurnTimeout
  // ---------------------------------------------------------------------------
  String _buildActionId() {
    final suffix = uid.length >= 6 ? uid.substring(0, 6) : uid;
    return '${DateTime.now().microsecondsSinceEpoch}_$suffix';
  }

  Future<Map<String, dynamic>> drawCard({
    required String roomId,
    required int cardIndex,
    required int expectedVersion,
    String? actionId,
  }) async {
    return await _invokeGame('drawCard', {
      'roomId': roomId,
      'cardIndex': cardIndex,
      'expectedVersion': expectedVersion,
      'actionId': actionId ?? _buildActionId(),
    });
  }

  Future<Map<String, dynamic>> discardPair({
    required String roomId,
    required List<String> cardIds,
    required int expectedVersion,
    String? actionId,
  }) async {
    return await _invokeGame('discardPair', {
      'roomId': roomId,
      'cardIds': cardIds,
      'expectedVersion': expectedVersion,
      'actionId': actionId ?? _buildActionId(),
    });
  }

  Future<Map<String, dynamic>> confirmInitialPairs({
    required String roomId,
    required int expectedVersion,
    String? actionId,
  }) async {
    return await _invokeGame('confirmInitialPairs', {
      'roomId': roomId,
      'expectedVersion': expectedVersion,
      'actionId': actionId ?? _buildActionId(),
    });
  }

  Future<Map<String, dynamic>> claimTurnTimeout({
    required String roomId,
    required int expectedVersion,
  }) async {
    return await _invokeGame('claimTurnTimeout', {
      'roomId': roomId,
      'expectedVersion': expectedVersion,
    });
  }

  // ---------------------------------------------------------------------------
  // 8. getRoomState
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> getRoomState(String roomId) async {
    return await _invokeGame('getRoomState', {'roomId': roomId});
  }

  // ---------------------------------------------------------------------------
  // 9. advanceToNextRound & startNextRound
  // ---------------------------------------------------------------------------
  Future<void> advanceToNextRound(String roomId) async {
    await _invokeGame('advanceToNextRound', {'roomId': roomId});
  }

  Future<void> startNextRound(String roomId) => advanceToNextRound(roomId);

  // ---------------------------------------------------------------------------
  // 10, 11, 12. Challenges
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> challengeV2({
    required String roomId,
    required String op,
    required String revision,
    int? slot,
    bool? approved,
  }) =>
      _invokeGame('challengeV2', {
        'roomId': roomId,
        'op': op,
        'revision': revision,
        if (slot != null) 'slot': slot,
        if (approved != null) 'approved': approved,
      });

  Future<Map<String, dynamic>> assignChallenge(String roomId) async {
    return await _invokeGame('assignChallenge', {'roomId': roomId});
  }

  Future<Map<String, dynamic>> completeChallenge({
    required String roomId,
    bool skip = false,
    String? proofText,
    String? proofMediaUrl, // deprecated; signed URLs are not persisted
    String? proofMediaType,
    String? proofMediaId,
  }) async {
    return await _invokeGame('completeChallenge', {
      'roomId': roomId,
      'skip': skip,
      if (proofText != null) 'proofText': proofText,
      if (proofMediaId != null) 'mediaId': proofMediaId,
    });
  }

  Future<Map<String, dynamic>> redrawChallenge(String roomId) async {
    return await _invokeGame('redrawChallenge', {'roomId': roomId});
  }

  Future<Map<String, dynamic>> handleChallengeAction({
    required String roomId,
    required String action, // 'complete' | 'skip' | 'redraw'
    String? proofText,
    String? proofMediaUrl, // deprecated
    String? proofMediaType,
    String? proofMediaId,
  }) async {
    if (action == 'redraw') {
      return redrawChallenge(roomId);
    }
    return completeChallenge(
      roomId: roomId,
      skip: action == 'skip',
      proofText: proofText,
      proofMediaId: proofMediaId,
    );
  }

  // ---------------------------------------------------------------------------
  // 13. sendRoomMessage & sendChatMessage
  // ---------------------------------------------------------------------------
  Future<void> sendRoomMessage({
    required String roomId,
    required String text,
    String type = 'user',
    String? attachmentUrl,
    String? attachmentType,
    String? challengeInstanceId,
  }) async {
    await _invokeGame('sendRoomMessage', {
      'roomId': roomId,
      'text': text,
      'type': type,
      if (attachmentUrl != null) 'attachmentUrl': attachmentUrl,
      if (attachmentType != null) 'attachmentType': attachmentType,
      if (challengeInstanceId != null)
        'challengeInstanceId': challengeInstanceId,
    });
  }

  Future<void> sendChatMessage({
    required String roomId,
    required String senderNickname,
    required String senderAvatar,
    required String text,
    String type = 'user',
    String? attachmentUrl,
    String? attachmentType,
    String? challengeInstanceId,
  }) async {
    final cleaned = text.replaceAll(RegExp(r'[<>]'), '').trim();
    if (cleaned.isEmpty || cleaned.length > 300) return;
    await sendRoomMessage(
      roomId: roomId,
      text: cleaned,
      type: type,
      attachmentUrl: attachmentUrl,
      attachmentType: attachmentType,
      challengeInstanceId: challengeInstanceId,
    );
  }

  // ---------------------------------------------------------------------------
  // 14. restartMatch & rematchRoom
  // ---------------------------------------------------------------------------
  Future<void> restartMatch(String roomId) async {
    await _invokeGame('restartMatch', {'roomId': roomId});
  }

  Future<void> rematchRoom(String roomId) => restartMatch(roomId);

  // ---------------------------------------------------------------------------
  // Media Upload & Download
  // ---------------------------------------------------------------------------
  Future<String> uploadChallengeEvidence({
    required String roomId,
    required String challengeInstanceId,
    required Uint8List bytes,
    required String fileName,
    required String contentType,
    int? durationMs,
  }) async {
    // Returns the durable UUID for the uploaded object.
    return _mediaStorage.uploadEvidence(
      roomId: roomId,
      challengeInstanceId: challengeInstanceId,
      bytes: bytes,
      fileName: fileName,
      contentType: contentType,
      durationMs: durationMs,
    );
  }

  /// Generate an authorized short-lived URL only when the user opens media.
  /// Never persist this response in PostgreSQL or shared messages.
  Future<Map<String, dynamic>> getPrivateMediaDownload(String mediaId) async {
    final response = await _client.functions.invoke(
      'media',
      body: {'action': 'getDownloadUrl', 'mediaId': mediaId},
    );
    if (response.status >= 400 || response.data is! Map) {
      throw StateError('الملف مش متاح دلوقتي');
    }
    return Map<String, dynamic>.from(response.data as Map);
  }

  // ---------------------------------------------------------------------------
  // Realtime Subscriptions
  // ---------------------------------------------------------------------------

  /// Fast single-roundtrip room + publicRound + ownHand + messages snapshot via
  /// RLS-enforced `rpc_get_room_bundle`. Falls back to Edge `getRoomState` when
  /// Challenge V2 results are active or if the RPC is unavailable.
  Future<Map<String, dynamic>> fetchFastRoomBundle(String roomId) async {
    try {
      final raw = await _client
          .rpc<dynamic>('rpc_get_room_bundle', params: {'p_room': roomId})
          .timeout(const Duration(seconds: 8));
      if (raw is Map) {
        final data = Map<String, dynamic>.from(raw);
        final status = data['status']?.toString();
        if (data['challengeV2Level'] != null &&
            (status == 'round_results' || status == 'finished')) {
          return await getRoomState(roomId);
        }
        return data;
      }
    } catch (_) {
      // Fall back to Edge getRoomState when RPC is missing or times out.
    }
    return await getRoomState(roomId);
  }

  /// Targeted single-row RLS fetch to rescue stale or delayed hand streams
  /// during reconnection or rapid turn handoffs.
  Future<ShayebDocSnapshot<Map<String, dynamic>>> fetchOwnHandDirect(
    String roomId,
  ) async {
    final currentUid = uid;
    if (currentUid.isEmpty) {
      return const ShayebDocSnapshot(exists: false);
    }
    final row = await _client
        .from('player_hands')
        .select('cards, round_id, version')
        .eq('room_id', roomId)
        .eq('user_id', currentUid)
        .maybeSingle()
        .timeout(const Duration(seconds: 6));
    if (row == null) {
      return const ShayebDocSnapshot(exists: false);
    }
    return ShayebDocSnapshot(
      exists: true,
      dataMap: {
        'cards': row['cards'] ?? <dynamic>[],
        'roundId': row['round_id'],
        'version': row['version'],
      },
    );
  }

  /// Subscribes to low-latency Broadcast round deltas emitted by the game
  /// Edge Function right when a move commits, ahead of Postgres WAL replication.
  Stream<ShayebDocSnapshot<Map<String, dynamic>>> watchRoundDeltaBroadcast(
    String roomId,
  ) {
    late StreamController<ShayebDocSnapshot<Map<String, dynamic>>> controller;
    RealtimeChannel? channel;
    var listening = true;

    controller = StreamController<ShayebDocSnapshot<Map<String, dynamic>>>(
      onListen: () {
        channel = _client.channel('room_sync:$roomId')
          ..onBroadcast(
            event: 'round_delta',
            callback: (payload) {
              if (!listening) return;
              final nested = payload['payload'];
              final rawRound = payload['publicRound'] ??
                  (nested is Map ? nested['publicRound'] : null);
              if (rawRound is Map) {
                controller.add(
                  ShayebDocSnapshot(
                    exists: true,
                    dataMap: Map<String, dynamic>.from(rawRound),
                  ),
                );
              }
            },
          )
          ..subscribe();
      },
      onCancel: () async {
        listening = false;
        if (channel != null) {
          await _client.removeChannel(channel!);
        }
        if (!controller.isClosed) {
          unawaited(controller.close());
        }
      },
    );

    return controller.stream;
  }

  /// Watches full authoritative room state (settings, players, active challenge).
  Stream<ShayebDocSnapshot<Map<String, dynamic>>> watchRoom(String roomId) {
    late StreamController<ShayebDocSnapshot<Map<String, dynamic>>> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    var listening = true;
    var fetching = false;
    var refreshQueued = false;

    Future<void> fetchAndEmit() async {
      if (!listening) return;
      if (fetching) {
        refreshQueued = true;
        return;
      }
      fetching = true;
      do {
        refreshQueued = false;
        try {
          final state = await fetchFastRoomBundle(roomId)
              .timeout(const Duration(seconds: 14));
          if (listening) {
            controller.add(ShayebDocSnapshot(exists: true, dataMap: state));
          }
        } catch (error, stack) {
          if (listening) controller.addError(error, stack);
        }
      } while (listening && refreshQueued);
      fetching = false;
    }

    void scheduleFetch() {
      if (!listening) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(const Duration(milliseconds: 60), () {
        if (listening) unawaited(fetchAndEmit());
      });
    }

    controller = StreamController<ShayebDocSnapshot<Map<String, dynamic>>>(
      onListen: () {
        channel =
            _client.channel('room_updates:$roomId:${_roomWatchSequence++}')
              ..onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'rooms',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'id',
                  value: roomId,
                ),
                callback: (_) => scheduleFetch(),
              )
              ..onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'room_players',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'room_id',
                  value: roomId,
                ),
                callback: (_) => scheduleFetch(),
              )
              ..onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'challenge_assignments',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'room_id',
                  value: roomId,
                ),
                callback: (_) => scheduleFetch(),
              )
              ..subscribe((status, [error]) {
                if (!listening) return;
                if (status == RealtimeSubscribeStatus.subscribed) {
                  unawaited(fetchAndEmit());
                } else if (status == RealtimeSubscribeStatus.channelError ||
                    status == RealtimeSubscribeStatus.timedOut) {
                  controller.addError(
                    error ?? StateError('Realtime ${status.name}'),
                  );
                }
              });
      },
      onCancel: () async {
        listening = false;
        debounceTimer?.cancel();
        if (channel != null) {
          await _client.removeChannel(channel!);
        }
        if (!controller.isClosed) {
          unawaited(controller.close());
        }
      },
    );

    return controller.stream;
  }

  /// Watches public round state (counts, turn, rankings - no secret card IDs).
  Stream<ShayebDocSnapshot<Map<String, dynamic>>> watchPublicRound(
      String roomId) {
    return _client
        .from('game_states')
        .stream(primaryKey: ['room_id'])
        .eq('room_id', roomId)
        .map((rows) {
          if (rows.isEmpty) {
            return const ShayebDocSnapshot(exists: false);
          }
          final state = rows.first['public_state'];
          if (state is Map) {
            return ShayebDocSnapshot(
              exists: true,
              dataMap: Map<String, dynamic>.from(state),
            );
          }
          return const ShayebDocSnapshot(exists: false);
        });
  }

  /// Watches the local player's private hand (owner-only read via RLS).
  Stream<ShayebDocSnapshot<Map<String, dynamic>>> watchOwnHand(String roomId) {
    final currentUid = uid;
    return _client
        .from('player_hands')
        .stream(primaryKey: ['room_id', 'user_id'])
        .eq('room_id', roomId)
        .map((rows) {
          final own = rows.where((r) => r['user_id'] == currentUid).toList();
          if (own.isEmpty) {
            return const ShayebDocSnapshot(exists: false);
          }
          return ShayebDocSnapshot(
            exists: true,
            dataMap: {
              'cards': own.first['cards'] ?? <dynamic>[],
              'roundId': own.first['round_id'],
              'version': own.first['version'],
            },
          );
        });
  }

  /// Public rooms directory. Reads the `public_rooms` view (no invite codes,
  /// no member lists). Views are not published to Realtime, so the directory
  /// is refreshed by light polling (every 5 s) while the screen is open.
  Stream<ShayebQuerySnapshot<Map<String, dynamic>>> watchPublicRooms({
    Duration interval = const Duration(seconds: 5),
  }) async* {
    await ensureAnonymousLogin();
    while (true) {
      final rows = await _client
          .from('public_rooms')
          .select()
          .order('updated_at', ascending: false)
          .limit(30);
      final docs = (rows as List).map((raw) {
        final r = Map<String, dynamic>.from(raw as Map);
        final id = r['id'].toString();
        return ShayebDocSnapshot<Map<String, dynamic>>(
          id: id,
          exists: true,
          dataMap: {
            'roomId': id,
            'title': r['title'],
            'hostNickname': r['host_nickname'],
            'hostAvatar': r['host_avatar'],
            'playerCount': r['player_count'],
            'maxPlayers': r['max_players'],
            'totalRounds': r['total_rounds'],
            'direction': r['direction'],
            'challengeMode': r['challenge_mode'],
            'hasSpace': r['has_space'],
            'status': r['status'],
          },
        );
      }).toList();
      yield ShayebQuerySnapshot(docs);
      await Future<void>.delayed(interval);
    }
  }

  /// Watches real-time room chat messages and system events.
  Stream<ShayebQuerySnapshot<Map<String, dynamic>>> watchRoomMessages(
      String roomId) {
    return _client
        .from('chat_messages')
        .stream(primaryKey: ['id'])
        .eq('room_id', roomId)
        .order('created_at', ascending: true)
        .map((rows) {
          final docs = rows.map((r) {
            final mapped = <String, dynamic>{
              'id': r['id'],
              'senderUid': r['sender_id'],
              'senderNickname': r['sender_nickname'],
              'senderAvatar': r['sender_avatar'],
              'type': r['type'],
              'text': r['text'],
              'createdAt': r['created_at'],
              'mediaId': r['media_id'],
              'challengeInstanceId': r['challenge_instance_id'],
            };
            return ShayebDocSnapshot<Map<String, dynamic>>(
              id: r['id'].toString(),
              exists: true,
              dataMap: mapped,
            );
          }).toList();
          return ShayebQuerySnapshot(docs);
        });
  }

  // ---------------------------------------------------------------------------
  // Internal Helper
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> _invokeGame(
    String action,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await _client.functions
          .invoke(
            'game',
            body: {'action': action, ...body},
          )
          .timeout(const Duration(seconds: 12));
      if (response.status >= 400) {
        final errData = response.data;
        final errorText = errData is Map ? errData['error']?.toString() : null;
        throw StateError(errorText ?? 'خطأ في السيرفر (${response.status})');
      }
      final data = response.data;
      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }
      return {'ok': true};
    } on TimeoutException {
      throw StateError('الاتصال بطيء حبتين، بنحاول نحدّث الدور تاني');
    } on FunctionException catch (e) {
      final errDetails = e.details;
      if (errDetails is Map && errDetails['error'] != null) {
        throw StateError(errDetails['error'].toString());
      }
      rethrow;
    }
  }
}
