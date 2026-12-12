import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../music/qada_music_controller.dart';
import 'voice_engine.dart';

enum VoiceStatus { off, connecting, connected, reconnecting, unavailable }

class VoiceState {
  const VoiceState({
    this.status = VoiceStatus.off,
    this.micOn = false,
    this.pushToTalk = false,
    this.speakingUids = const {},
    this.mutedUserIds = const {},
    this.message,
  });
  final VoiceStatus status;
  final bool micOn;
  final bool pushToTalk;
  final Set<int> speakingUids;
  final Set<String> mutedUserIds;
  final String? message;

  VoiceState copyWith({
    VoiceStatus? status,
    bool? micOn,
    bool? pushToTalk,
    Set<int>? speakingUids,
    Set<String>? mutedUserIds,
    String? message,
    bool clearMessage = false,
  }) =>
      VoiceState(
        status: status ?? this.status,
        micOn: micOn ?? this.micOn,
        pushToTalk: pushToTalk ?? this.pushToTalk,
        speakingUids: speakingUids ?? this.speakingUids,
        mutedUserIds: mutedUserIds ?? this.mutedUserIds,
        message: clearMessage ? null : (message ?? this.message),
      );
}

/// Must match `voiceUidFor` in supabase/functions/_shared/agora_token.ts.
int voiceUidFor(String userId) {
  var hash = 0x811c9dc5;
  for (final unit in userId.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  final uid = hash & 0x7fffffff;
  return uid == 0 ? 1 : uid;
}

typedef TokenFetcher = Future<Map<String, dynamic>> Function(String roomId);

Future<Map<String, dynamic>> _defaultFetch(String roomId) async {
  final res = await Supabase.instance.client.functions
      .invoke('voice', body: {'action': 'getToken', 'roomId': roomId});
  if (res.status >= 400 || res.data is! Map) {
    throw StateError('voice_token_failed');
  }
  return Map<String, dynamic>.from(res.data as Map);
}

final voiceEngineProvider = Provider<VoiceEngine>((ref) => AgoraVoiceEngine());
final voiceTokenFetcherProvider = Provider<TokenFetcher>((_) => _defaultFetch);
final voiceProvider = StateNotifierProvider<VoiceController, VoiceState>((ref) {
  return VoiceController(
    engine: ref.read(voiceEngineProvider),
    fetchToken: ref.read(voiceTokenFetcherProvider),
    music: ref.read(qadaMusicProvider.notifier),
  );
});

/// Voice is strictly best-effort: every public method swallows errors into
/// state so gameplay is never interrupted.
class VoiceController extends StateNotifier<VoiceState> {
  VoiceController({
    required this.engine,
    required this.fetchToken,
    required this.music,
    this.requestMicPermission = _defaultPermission,
  }) : super(const VoiceState());

  final VoiceEngine engine;
  final TokenFetcher fetchToken;
  final QadaMusicController music;
  final Future<bool> Function() requestMicPermission;

  String? _roomId;
  Map<String, int> _uidByUser = {};
  StreamSubscription<VoiceSpeakers>? _spk;
  StreamSubscription<bool>? _lost;
  StreamSubscription<void>? _expiry;
  bool _renewing = false;
  int _connectionRequest = 0;
  int _micRequest = 0;
  Timer? _reconnect;
  int _attempt = 0;
  bool _disposed = false;

  static Future<bool> _defaultPermission() async =>
      (await Permission.microphone.request()).isGranted;

  /// Call with the UIDs of the room members so remote mute / indicators map
  /// agora uids back to player ids.
  void setMembers(Iterable<String> userIds) {
    _uidByUser = {for (final id in userIds) id: voiceUidFor(id)};
  }

  Future<void> join(String roomId) async {
    final request = ++_connectionRequest;
    _micRequest++;
    _roomId = roomId;
    state = state.copyWith(
        status: VoiceStatus.connecting, micOn: false, clearMessage: true);
    try {
      final data = await fetchToken(roomId);
      if (!_isCurrentConnection(request)) return;
      await engine.join(
        appId: data['appId'] as String,
        token: data['token'] as String,
        channel: data['channelName'] as String,
        uid: (data['uid'] as num).toInt(),
      );
      if (!_isCurrentConnection(request)) return;
      _spk ??= engine.speakers.listen(_onSpeakers);
      _expiry ??=
          engine.tokenWillExpire.listen((_) => unawaited(_renewToken()));
      _lost ??= engine.connectionLost.listen((l) {
        if (l) _scheduleReconnect();
      });
      _attempt = 0;
      state = state.copyWith(status: VoiceStatus.connected);
    } catch (_) {
      if (!_isCurrentConnection(request)) return;
      try {
        await engine.leave();
      } catch (_) {}
      if (!_isCurrentConnection(request)) return;
      state = state.copyWith(
        status: VoiceStatus.unavailable,
        message: 'الصوت مش متاح دلوقتي',
      );
    }
  }

  bool _isCurrentConnection(int request) =>
      !_disposed && request == _connectionRequest;

  Future<void> _renewToken() async {
    final room = _roomId;
    if (_renewing || room == null || state.status != VoiceStatus.connected) {
      return;
    }
    final request = _connectionRequest;
    _renewing = true;
    try {
      final data = await fetchToken(room);
      if (_isCurrentConnection(request) &&
          state.status == VoiceStatus.connected) {
        await engine.renewToken(data['token'] as String);
      }
    } catch (_) {
      if (_isCurrentConnection(request)) _scheduleReconnect();
    } finally {
      _renewing = false;
    }
  }

  void _onSpeakers(VoiceSpeakers s) {
    if (_disposed || state.status != VoiceStatus.connected) return;
    state = state.copyWith(speakingUids: s.speakingUids);
    // Duck radio / local music while anyone is talking.
    unawaited(music.setDucked(s.speakingUids.isNotEmpty));
  }

  void _scheduleReconnect() {
    final room = _roomId;
    if (room == null || _disposed || _reconnect != null) return;
    if (_attempt >= 6) {
      state = state.copyWith(status: VoiceStatus.unavailable);
      return;
    }
    _micRequest++;
    state = state.copyWith(
        status: VoiceStatus.reconnecting, micOn: false, speakingUids: const {});
    unawaited(music.setDucked(false));
    unawaited(engine.setMicEnabled(false).catchError((Object _) {}));
    final delay = Duration(seconds: 1 << _attempt.clamp(0, 5));
    _attempt++;
    _reconnect = Timer(delay, () async {
      _reconnect = null;
      try {
        await engine.leave();
      } catch (_) {}
      if (_disposed || _roomId != room) return;
      await join(room);
      if (!_disposed &&
          _roomId == room &&
          state.status == VoiceStatus.unavailable) {
        _scheduleReconnect();
      }
    });
  }

  Future<void> toggleMic() => setMic(!state.micOn);

  Future<void> setMic(bool on) async {
    final request = ++_micRequest;
    bool current() =>
        !_disposed &&
        request == _micRequest &&
        state.status == VoiceStatus.connected;
    if (!current()) return;
    try {
      if (on) {
        final granted = await requestMicPermission();
        if (!current()) return;
        if (!granted) {
          state = state.copyWith(message: 'اسمح للمايك من الإعدادات');
          return;
        }
      }
      await engine.setMicEnabled(on);
      if (current()) state = state.copyWith(micOn: on, clearMessage: true);
    } catch (_) {
      if (current()) state = state.copyWith(message: 'المايك مش شغال');
    }
  }

  void setPushToTalk(bool enabled) {
    state = state.copyWith(pushToTalk: enabled);
    if (!enabled) unawaited(setMic(false));
  }

  Future<void> pttDown() async {
    if (state.pushToTalk) await setMic(true);
  }

  Future<void> pttUp() async {
    if (state.pushToTalk) await setMic(false);
  }

  Future<void> toggleMutePlayer(String userId) async {
    final uid = _uidByUser[userId];
    if (uid == null) return;
    final muted = {...state.mutedUserIds};
    final nowMuted = muted.add(userId);
    if (!nowMuted) muted.remove(userId);
    try {
      await engine.muteRemote(uid, nowMuted);
      state = state.copyWith(mutedUserIds: muted);
    } catch (_) {}
  }

  bool isSpeaking(String userId) {
    final uid = _uidByUser[userId];
    return uid != null && state.speakingUids.contains(uid);
  }

  Future<void> leave() async {
    _connectionRequest++;
    _micRequest++;
    _reconnect?.cancel();
    _reconnect = null;
    _roomId = null;
    try {
      await engine.leave();
    } catch (_) {}
    unawaited(music.setDucked(false));
    if (!_disposed) state = const VoiceState();
  }

  @override
  void dispose() {
    _disposed = true;
    _reconnect?.cancel();
    _spk?.cancel();
    _lost?.cancel();
    _expiry?.cancel();
    unawaited(engine.leave().catchError((_) {}));
    super.dispose();
  }
}
