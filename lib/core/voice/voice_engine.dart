import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';

/// Events emitted by the voice engine, independent of the Agora SDK types.
class VoiceSpeakers {
  const VoiceSpeakers(this.speakingUids);
  final Set<int> speakingUids;
}

abstract class VoiceEngine {
  Stream<VoiceSpeakers> get speakers;
  Stream<bool> get connectionLost;
  Stream<void> get tokenWillExpire;
  Future<void> join({
    required String appId,
    required String token,
    required String channel,
    required int uid,
  });
  Future<void> renewToken(String token);
  Future<void> setMicEnabled(bool enabled);
  Future<void> muteRemote(int uid, bool muted);
  Future<void> leave();
}

/// Agora RTC implementation. Audio only; nothing is recorded.
class AgoraVoiceEngine implements VoiceEngine {
  RtcEngine? _engine;
  final _speakers = StreamController<VoiceSpeakers>.broadcast();
  final _lost = StreamController<bool>.broadcast();
  final _expiry = StreamController<void>.broadcast();

  @override
  Stream<VoiceSpeakers> get speakers => _speakers.stream;
  @override
  Stream<bool> get connectionLost => _lost.stream;

  @override
  Stream<void> get tokenWillExpire => _expiry.stream;

  @override
  Future<void> join({
    required String appId,
    required String token,
    required String channel,
    required int uid,
  }) async {
    final engine = createAgoraRtcEngine();
    _engine = engine;
    await engine.initialize(RtcEngineContext(
      appId: appId,
      channelProfile: ChannelProfileType.channelProfileCommunication,
    ));
    final joined = Completer<void>();
    engine.registerEventHandler(RtcEngineEventHandler(
      onJoinChannelSuccess: (connection, elapsed) {
        if (!joined.isCompleted) joined.complete();
      },
      onAudioVolumeIndication: (conn, speakers, total, vol) {
        final active = <int>{};
        for (final s in speakers) {
          final id = (s.uid ?? 0) == 0 ? uid : s.uid!;
          if ((s.volume ?? 0) > 20) active.add(id);
        }
        _speakers.add(VoiceSpeakers(active));
      },
      onConnectionStateChanged: (conn, state, reason) {
        _lost.add(state == ConnectionStateType.connectionStateFailed ||
            state == ConnectionStateType.connectionStateDisconnected);
      },
      onTokenPrivilegeWillExpire: (conn, t) => _expiry.add(null),
    ));
    await engine.enableAudio();
    // Echo cancellation + noise suppression are on in the communication
    // profile with the speech-standard scenario.
    await engine.setAudioProfile(
      profile: AudioProfileType.audioProfileSpeechStandard,
      scenario: AudioScenarioType.audioScenarioChatroom,
    );
    await engine.setParameters('{"che.audio.enable.aec":true}');
    await engine.setParameters('{"che.audio.enable.ns":true}');
    await engine.enableAudioVolumeIndication(
        interval: 250, smooth: 3, reportVad: true);
    await engine.setDefaultAudioRouteToSpeakerphone(true);
    await engine.joinChannel(
      token: token,
      channelId: channel,
      uid: uid,
      options: const ChannelMediaOptions(
        autoSubscribeAudio: true,
        publishMicrophoneTrack: false, // muted by default
        clientRoleType: ClientRoleType.clientRoleBroadcaster,
      ),
    );
    await joined.future.timeout(const Duration(seconds: 12));
  }

  @override
  Future<void> renewToken(String token) async => _engine?.renewToken(token);

  @override
  Future<void> setMicEnabled(bool enabled) async {
    await _engine?.updateChannelMediaOptions(
        ChannelMediaOptions(publishMicrophoneTrack: enabled));
  }

  @override
  Future<void> muteRemote(int uid, bool muted) async =>
      _engine?.muteRemoteAudioStream(uid: uid, mute: muted);

  @override
  Future<void> leave() async {
    final e = _engine;
    _engine = null;
    if (e == null) return;
    try {
      await e.leaveChannel();
    } finally {
      await e.release();
    }
  }
}
