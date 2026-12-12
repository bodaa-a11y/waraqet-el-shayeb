import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:el_shayeb_online/core/music/qada_music_controller.dart';
import 'package:el_shayeb_online/core/music/qada_music_engine.dart';
import 'package:el_shayeb_online/core/voice/voice_controller.dart';
import 'package:el_shayeb_online/core/voice/voice_engine.dart';

class FakeEngine implements VoiceEngine {
  final spk = StreamController<VoiceSpeakers>.broadcast();
  final lost = StreamController<bool>.broadcast();
  final expiry = StreamController<void>.broadcast();
  final renewals = <String>[];
  bool mic = false;
  int joins = 0;
  final muted = <int>[];
  @override
  Stream<VoiceSpeakers> get speakers => spk.stream;
  @override
  Stream<bool> get connectionLost => lost.stream;
  @override
  Stream<void> get tokenWillExpire => expiry.stream;
  @override
  Future<void> join(
          {required String appId,
          required String token,
          required String channel,
          required int uid}) async =>
      joins++;
  @override
  Future<void> renewToken(String token) async {
    renewals.add(token);
  }

  @override
  Future<void> setMicEnabled(bool e) async => mic = e;
  @override
  Future<void> muteRemote(int uid, bool m) async =>
      m ? muted.add(uid) : muted.remove(uid);
  @override
  Future<void> leave() async {}

  Future<void> dispose() async {
    await spk.close();
    await lost.close();
    await expiry.close();
  }
}

void main() {
  test('voiceUidFor is stable, non-zero and 31-bit', () {
    final a = voiceUidFor('3b241101-e2bb-4255-8caf-4136c566a962');
    expect(a, voiceUidFor('3b241101-e2bb-4255-8caf-4136c566a962'));
    expect(a, greaterThan(0));
    expect(a, lessThanOrEqualTo(0x7fffffff));
  });

  test(
      'releasing push-to-talk while the permission prompt is open leaves the mic muted',
      () async {
    final permission = Completer<bool>();
    final engine = FakeEngine();
    final music = _musicController();
    final voice = VoiceController(
      engine: engine,
      music: music,
      fetchToken: (_) async => _token('initial'),
      requestMicPermission: () => permission.future,
    );
    addTearDown(() async {
      await voice.leave();
      voice.dispose();
      music.dispose();
      await engine.dispose();
    });

    await voice.join('test-room');
    expect(voice.state.micOn, isFalse);
    expect(engine.mic, isFalse);
    voice.setPushToTalk(true);
    final pressed = voice.pttDown();
    await voice.pttUp();
    permission.complete(true);
    await pressed;
    expect(voice.state.micOn, isFalse);
    expect(engine.mic, isFalse);
  });

  test('an expiring token renews without rejoining or turning on the mic',
      () async {
    final engine = FakeEngine();
    final music = _musicController();
    var fetches = 0;
    final voice = VoiceController(
      engine: engine,
      music: music,
      fetchToken: (_) async => _token('token-${++fetches}'),
    );
    addTearDown(() async {
      await voice.leave();
      voice.dispose();
      music.dispose();
      await engine.dispose();
    });

    await voice.join('test-room');
    engine.expiry.add(null);
    await Future<void>.delayed(Duration.zero);
    expect(engine.renewals, ['token-2']);
    expect(engine.joins, 1);
    expect(engine.mic, isFalse);
  });
}

Map<String, dynamic> _token(String token) => {
      'appId': 'test',
      'token': token,
      'channelName': 'test-room',
      'uid': 3,
    };

QadaMusicController _musicController() => QadaMusicController(
      engine: _SilentMusic(),
      pickFiles: () async => const [],
      fileExists: (_) => false,
    );

class _SilentMusic implements QadaMusicEngine {
  @override
  Stream<bool> get playingStream => const Stream.empty();
  @override
  Stream<void> get completedStream => const Stream.empty();
  @override
  Stream<String> get errorStream => const Stream.empty();
  @override
  Stream<bool> get interruptionStream => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
