import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:el_shayeb_online/core/music/qada_music_controller.dart';
import 'package:el_shayeb_online/core/music/qada_music_engine.dart';
import 'package:el_shayeb_online/core/music/radio_station.dart';
import 'package:el_shayeb_online/core/sound/sound_service.dart';
import 'package:el_shayeb_online/features/game/application/game_controller.dart';
import 'package:el_shayeb_online/features/game/domain/dart_rules_engine.dart';
import 'package:el_shayeb_online/features/game/presentation/game_table_screen.dart';
import 'package:el_shayeb_online/shayeb_game_bridge.dart';
import 'package:el_shayeb_online/theme/shayeb_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _capture = bool.fromEnvironment('CAPTURE_QADA_PREVIEW');

class _FakeQadaMusicEngine implements QadaMusicEngine {
  final _playingCtrl = StreamController<bool>.broadcast();
  final _completedCtrl = StreamController<void>.broadcast();
  final _errorCtrl = StreamController<String>.broadcast();
  final _interruptionCtrl = StreamController<bool>.broadcast();

  final List<String> playedUrls = [];
  final List<String> playedFiles = [];
  double lastVolume = 0.35;
  bool looping = false;
  int pauseCalls = 0;
  int resumeCalls = 0;
  int stopCalls = 0;

  @override
  Stream<bool> get playingStream => _playingCtrl.stream;

  @override
  Stream<void> get completedStream => _completedCtrl.stream;

  @override
  Stream<String> get errorStream => _errorCtrl.stream;

  @override
  Stream<bool> get interruptionStream => _interruptionCtrl.stream;

  void emitPlaying(bool playing) => _playingCtrl.add(playing);
  void emitCompleted() => _completedCtrl.add(null);
  void emitError(String message) => _errorCtrl.add(message);
  void emitInterruption(bool interrupted) => _interruptionCtrl.add(interrupted);

  @override
  Future<void> configureAudioSession() async {}

  @override
  Future<void> playUrl(String url, {required double volume}) async {
    lastVolume = volume;
    playedUrls.add(url);
  }

  @override
  Future<void> playLocalFile(String filePath, {required double volume}) async {
    lastVolume = volume;
    playedFiles.add(filePath);
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
  }

  @override
  Future<void> resume() async {
    resumeCalls++;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
  }

  @override
  Future<void> setLooping(bool loop) async {
    looping = loop;
  }

  @override
  Future<void> dispose() async {
    await _playingCtrl.close();
    await _completedCtrl.close();
    await _errorCtrl.close();
    await _interruptionCtrl.close();
  }
}

class _PerfTestBridge implements ShayebGameBridge {
  final _roomCtrl =
      StreamController<ShayebDocSnapshot<Map<String, dynamic>>>.broadcast();
  final _roundCtrl =
      StreamController<ShayebDocSnapshot<Map<String, dynamic>>>.broadcast();
  final _bcastCtrl =
      StreamController<ShayebDocSnapshot<Map<String, dynamic>>>.broadcast();
  final _handCtrl =
      StreamController<ShayebDocSnapshot<Map<String, dynamic>>>.broadcast();
  final _chatCtrl =
      StreamController<ShayebQuerySnapshot<Map<String, dynamic>>>.broadcast();

  Completer<Map<String, dynamic>>? pendingDiscardCompleter;
  Completer<Map<String, dynamic>>? pendingDrawCompleter;
  int discardCalls = 0;
  int drawCalls = 0;

  Map<String, dynamic> buildBundle({
    int version = 1,
    String phase = 'RESOLVING_INITIAL_PAIRS',
    List<Map<String, dynamic>>? ownHand,
    int? otherCount,
  }) {
    final hand = ownHand ??
        const [
          {'id': '7:hearts', 'rank': '7', 'suit': 'hearts'},
          {'id': '7:spades', 'rank': '7', 'suit': 'spades'},
          {'id': 'K:hearts', 'rank': 'K', 'suit': 'hearts'},
        ];
    return {
      'roomId': 'room_perf',
      'code': 'PRF123',
      'title': 'ترابيزة السرعة',
      'hostId': 'u_me',
      'visibility': 'private',
      'maxPlayers': 2,
      'totalRounds': 5,
      'direction': 'clockwise',
      'challengeMode': 'every_round',
      'turnTimerSeconds': 45,
      'status': 'playing',
      'roundNumber': 1,
      'players': const [
        {
          'uid': 'u_me',
          'nickname': 'المعلم',
          'avatarId': 'avatar_1',
          'seat': 0,
          'ready': true,
        },
        {
          'uid': 'u_peer',
          'nickname': 'حودة',
          'avatarId': 'avatar_2',
          'seat': 1,
          'ready': true,
        },
      ],
      'scores': const {'u_me': 0, 'u_peer': 0},
      'losses': const {'u_me': 0, 'u_peer': 0},
      'firstFinishes': const {'u_me': 0, 'u_peer': 0},
      'publicRound': {
        'id': 'round_1',
        'playerOrder': const ['u_me', 'u_peer'],
        'direction': 'clockwise',
        'handCounts': {
          'u_me': hand.length,
          'u_peer': otherCount ?? 5,
        },
        'finishOrder': const <String>[],
        'initialPairsDone': phase == 'WAITING_FOR_DRAW'
            ? const ['u_me', 'u_peer']
            : const <String>[],
        'currentPlayerId': phase == 'WAITING_FOR_DRAW' ? 'u_me' : null,
        'drawTargetId': phase == 'WAITING_FOR_DRAW' ? 'u_peer' : null,
        'turnNumber': 0,
        'version': version,
        'status': 'playing',
        'phase': phase,
        'loserId': null,
        'discardCount': 0,
      },
      'ownHand': hand,
      'handRoundId': 'round_1',
      'handVersion': version,
      'messages': const <Map<String, dynamic>>[],
    };
  }

  @override
  Future<String> ensureAnonymousLogin() async => 'u_me';

  @override
  Future<String> joinRoom({
    String? code,
    String? roomId,
    required String nickname,
    String avatarId = 'avatar_1',
  }) async =>
      'room_perf';

  @override
  Future<Map<String, dynamic>> fetchFastRoomBundle(String roomId) async =>
      buildBundle();

  @override
  Future<ShayebDocSnapshot<Map<String, dynamic>>> fetchOwnHandDirect(
    String roomId,
  ) async =>
      ShayebDocSnapshot(
        exists: true,
        dataMap: buildBundle(),
      );

  @override
  Stream<ShayebDocSnapshot<Map<String, dynamic>>> watchRoom(String roomId) =>
      _roomCtrl.stream;

  @override
  Stream<ShayebDocSnapshot<Map<String, dynamic>>> watchPublicRound(
    String roomId,
  ) =>
      _roundCtrl.stream;

  @override
  Stream<ShayebDocSnapshot<Map<String, dynamic>>> watchRoundDeltaBroadcast(
    String roomId,
  ) =>
      _bcastCtrl.stream;

  @override
  Stream<ShayebDocSnapshot<Map<String, dynamic>>> watchOwnHand(String roomId) =>
      _handCtrl.stream;

  @override
  Stream<ShayebQuerySnapshot<Map<String, dynamic>>> watchRoomMessages(
    String roomId,
  ) =>
      _chatCtrl.stream;

  void emitBroadcastRound(Map<String, dynamic> pub) {
    _bcastCtrl.add(ShayebDocSnapshot(exists: true, dataMap: pub));
  }

  @override
  Future<Map<String, dynamic>> discardPair({
    required String roomId,
    required List<String> cardIds,
    required int expectedVersion,
    String? actionId,
  }) {
    discardCalls++;
    final comp = Completer<Map<String, dynamic>>();
    pendingDiscardCompleter = comp;
    return comp.future;
  }

  @override
  Future<Map<String, dynamic>> drawCard({
    required String roomId,
    required int cardIndex,
    required int expectedVersion,
    String? actionId,
  }) {
    drawCalls++;
    final comp = Completer<Map<String, dynamic>>();
    pendingDrawCompleter = comp;
    return comp.future;
  }

  Future<void> dispose() async {
    await _roomCtrl.close();
    await _roundCtrl.close();
    await _bcastCtrl.close();
    await _handCtrl.close();
    await _chatCtrl.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Egyptian live radio directory & controller', () {
    test('default stations are valid HTTPS streams independent of Supabase',
        () {
      expect(EgyptianRadioDirectory.defaultStations.length,
          greaterThanOrEqualTo(7));
      for (final station in EgyptianRadioDirectory.defaultStations) {
        expect(RadioStation.isValidStreamUrl(station.streamUrl), isTrue);
        expect(station.streamUrl.startsWith('https://'), isTrue);
        expect(station.streamUrl.contains('supabase'), isFalse);
      }
      expect(RadioStation.isValidStreamUrl('http://insecure.example/stream'),
          isFalse);
    });

    test('switching stations, buffering, stream error recovery, mute & volume',
        () async {
      final engine = _FakeQadaMusicEngine();
      final ctrl = QadaMusicController(
        engine: engine,
        pickFiles: () async => const [],
        fileExists: (_) => true,
      );
      addTearDown(() async {
        ctrl.dispose();
        await engine.dispose();
      });

      await ctrl.selectStation('nagham_fm');
      expect(ctrl.state.mode, QadaMusicMode.radio);
      expect(ctrl.state.selectedStationId, 'nagham_fm');
      expect(ctrl.state.status, QadaPlaybackStatus.buffering);
      expect(engine.playedUrls.last, 'https://ahmsamir.radioca.st/stream');

      engine.emitPlaying(true);
      await Future<void>.delayed(Duration.zero);
      expect(ctrl.state.status, QadaPlaybackStatus.playing);

      await ctrl.setVolume(0.6);
      expect(ctrl.state.volume, closeTo(0.6, 0.001));
      expect(engine.lastVolume, closeTo(0.6, 0.001));

      await ctrl.toggleMute();
      expect(ctrl.state.isMuted, isTrue);
      expect(engine.lastVolume, 0.0);

      await ctrl.toggleMute();
      expect(ctrl.state.isMuted, isFalse);
      expect(engine.lastVolume, closeTo(0.6, 0.001));

      engine.emitError('البث غير متاح حالياً، جرّب محطة تانية');
      await Future<void>.delayed(Duration.zero);
      expect(ctrl.state.status, QadaPlaybackStatus.error);
      expect(ctrl.state.statusMessage, contains('محطة'));

      final okCustom = await ctrl.addCustomStation(
        nameAr: 'محطة غير آمنة',
        url: 'http://bad.example/live',
      );
      expect(okCustom, isFalse);

      final added = await ctrl.addCustomStation(
        nameAr: 'سهرة القهوة',
        url: 'https://example.org/qahwa.mp3',
      );
      expect(added, isTrue);
      expect(ctrl.state.stations.any((s) => s.nameAr == 'سهرة القهوة'), isTrue);
    });
  });

  group('Local phone music playlist & zero-upload privacy', () {
    test(
        'supports MP3/AAC/M4A/WAV, next/prev/shuffle/repeat & missing file skip',
        () async {
      final engine = _FakeQadaMusicEngine();
      final existing = <String>{
        '/device/music/track1.mp3',
        '/device/music/track2.m4a',
        '/device/music/track3.wav',
      };
      final ctrl = QadaMusicController(
        engine: engine,
        pickFiles: () async => const [
          (
            path: '/device/music/track1.mp3',
            name: 'track1.mp3',
            extension: 'mp3'
          ),
          (
            path: '/device/music/track2.m4a',
            name: 'track2.m4a',
            extension: 'm4a'
          ),
          (
            path: '/device/music/notes.txt',
            name: 'notes.txt',
            extension: 'txt'
          ),
          (
            path: '/device/music/track3.wav',
            name: 'track3.wav',
            extension: 'wav'
          ),
        ],
        fileExists: existing.contains,
      );
      addTearDown(() async {
        ctrl.dispose();
        await engine.dispose();
      });

      final count = await ctrl.pickLocalAudioFiles();
      expect(count, 3); // unsupported .txt ignored
      expect(ctrl.state.mode, QadaMusicMode.local);
      expect(ctrl.state.localTracks.map((t) => t.extension),
          ['mp3', 'm4a', 'wav']);
      expect(ctrl.state.currentLocalTrackIndex, 0);
      expect(engine.playedFiles.last, '/device/music/track1.mp3');

      // Delete track2 locally and skip forward cleanly without crashing
      existing.remove('/device/music/track2.m4a');
      await ctrl.nextTrack();
      expect(ctrl.state.currentLocalTrackIndex, 2);
      expect(ctrl.state.localTracks[1].isAccessible, isFalse);
      expect(engine.playedFiles.last, '/device/music/track3.wav');

      await ctrl.previousTrack();
      expect(ctrl.state.localTracks[0].filePath, '/device/music/track1.mp3');

      await ctrl.cycleRepeatMode(); // all -> one
      expect(ctrl.state.repeatMode, QadaRepeatMode.one);
      expect(engine.looping, isTrue);

      await ctrl.toggleShuffle();
      expect(ctrl.state.shuffleEnabled, isTrue);

      // Rehydrate in a fresh controller -> restores playlist locally from SharedPreferences
      final ctrl2 = QadaMusicController(
        engine: engine,
        pickFiles: () async => const [],
        fileExists: existing.contains,
      );
      addTearDown(ctrl2.dispose);
      await ctrl2.loadPreferences();
      expect(ctrl2.state.localTracks.length, 3);
      expect(ctrl2.state.localTracks[1].isAccessible, isFalse);
      expect(ctrl2.state.repeatMode, QadaRepeatMode.one);
      expect(ctrl2.state.shuffleEnabled, isTrue);
    });
  });

  test('local resume keeps the source and volume stays ducked during changes',
      () async {
    final engine = _FakeQadaMusicEngine();
    final controller = QadaMusicController(
      engine: engine,
      pickFiles: () async => const [
        (path: '/device/audio.mp3', name: 'audio.mp3', extension: 'mp3'),
      ],
      fileExists: (_) => true,
    );
    addTearDown(() async {
      controller.dispose();
      await engine.dispose();
    });

    expect(await controller.pickLocalAudioFiles(), 1);
    expect(controller.state.status, QadaPlaybackStatus.buffering);
    engine.emitPlaying(true);
    await Future<void>.delayed(Duration.zero);
    await controller.togglePlayPause();
    expect(controller.state.status, QadaPlaybackStatus.paused);
    await controller.togglePlayPause();
    expect(engine.resumeCalls, 1);
    expect(engine.playedFiles, hasLength(1));

    await controller.setDucked(true);
    await controller.setVolume(0.8);
    expect(engine.lastVolume, closeTo(0.2, 0.001));
    await controller.toggleMute();
    expect(engine.lastVolume, 0);
    await controller.toggleMute();
    expect(engine.lastVolume, closeTo(0.2, 0.001));
    await controller.setDucked(false);
    expect(engine.lastVolume, closeTo(0.8, 0.001));
  });
  group('Audio architecture isolation & lifecycle focus', () {
    test(
        'SFX uses non-exclusive focus while music uses playback focus & respects bg toggle',
        () async {
      expect(
        ShayebSoundService.sfxAudioContext.android.audioFocus,
        AndroidAudioFocus.none,
      );
      expect(
        ShayebSoundService.sfxAudioContext.iOS.category,
        AVAudioSessionCategory.ambient,
      );
      expect(
        AudioPlayersQadaMusicEngine.musicAudioContext.android.audioFocus,
        AndroidAudioFocus.none,
      );
      expect(
        AudioPlayersQadaMusicEngine.musicAudioContext.iOS.category,
        AVAudioSessionCategory.playback,
      );

      final engine = _FakeQadaMusicEngine();
      final ctrl = QadaMusicController(
        engine: engine,
        pickFiles: () async => const [],
        fileExists: (_) => true,
      );
      addTearDown(() async {
        ctrl.dispose();
        await engine.dispose();
      });

      await ctrl.selectStation('nogoum_fm');
      engine.emitPlaying(true);
      await Future<void>.delayed(Duration.zero);

      // Background playback enabled (default true): app pause does NOT stop radio
      await ctrl.handleAppLifecycle(AppLifecycleState.paused);
      expect(ctrl.state.status, QadaPlaybackStatus.playing);

      // Disable background playback -> app pause pauses and resume restarts
      await ctrl.setBackgroundPlaybackEnabled(false);
      await ctrl.handleAppLifecycle(AppLifecycleState.paused);
      expect(ctrl.state.status, QadaPlaybackStatus.paused);
      expect(engine.pauseCalls, 1);

      await ctrl.handleAppLifecycle(AppLifecycleState.resumed);
      expect(ctrl.state.status, QadaPlaybackStatus.buffering);

      // Phone call / interruption focus handling
      engine.emitPlaying(true);
      await Future<void>.delayed(Duration.zero);
      engine.emitInterruption(true);
      await Future<void>.delayed(Duration.zero);
      expect(ctrl.state.status, QadaPlaybackStatus.paused);
      engine.emitInterruption(false);
      await Future<void>.delayed(Duration.zero);
      expect(ctrl.state.status, QadaPlaybackStatus.buffering);
    });
  });

  group('Online controller optimistic updates, rollback & Broadcast sync', () {
    test(
        'optimistic discard, duplicate guard, RTT latency & race-safe rollback',
        () async {
      final bridge = _PerfTestBridge();
      final container = ProviderContainer(
        overrides: [gameBridgeProvider.overrideWithValue(bridge)],
      );
      addTearDown(() async {
        container.dispose();
        await bridge.dispose();
      });

      await container
          .read(playerProfileProvider.notifier)
          .updateProfile(uid: 'u_me', nickname: 'المعلم', avatarId: 'avatar_1');
      final controller = container.read(activeGameSessionProvider.notifier);

      await controller.joinOnlineRoom(roomId: 'room_perf');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(container.read(activeGameSessionProvider).connection,
          RoomConnection.connected);
      expect(container.read(activeGameSessionProvider).ownHand.length, 3);

      // Kick off optimistic discard
      final f1 = controller.discardPair('7:hearts', '7:spades');
      // Concurrent duplicate tap while pending must be dropped cleanly
      final fDup = controller.discardPair('7:hearts', '7:spades');
      expect(await fDup, isFalse);
      expect(bridge.discardCalls, 1);

      // Before HTTP completes, hand is optimistically updated to 1 card (K:hearts)
      expect(container.read(activeGameSessionProvider).ownHand.length, 1);
      expect(
          container
              .read(activeGameSessionProvider)
              .publicRound!
              .handCounts['u_me'],
          1);

      // Server confirms in HTTP response directly -> version advances and latency recorded
      bridge.pendingDiscardCompleter!.complete({
        'ok': true,
        'applied': true,
        'version': 2,
        'publicRound': bridge.buildBundle(
          version: 2,
          phase: 'WAITING_FOR_DRAW',
          ownHand: const [
            {'id': 'K:hearts', 'rank': 'K', 'suit': 'hearts'},
          ],
        )['publicRound'],
        'ownHand': const [
          {'id': 'K:hearts', 'rank': 'K', 'suit': 'hearts'},
        ],
      });
      expect(await f1, isTrue);
      final after = container.read(activeGameSessionProvider);
      expect(after.publicRound!.version, 2);
      expect(after.lastLatencyMs, isNotNull);
      expect(after.averageLatencyMs, isNotNull);

      // Slow failed draw must rollback optimistic count cleanly without crashing
      final drawFuture = controller.drawCardFromTarget(0);
      expect(
        container
            .read(activeGameSessionProvider)
            .publicRound!
            .handCounts['u_me'],
        2,
      );
      bridge.pendingDrawCompleter!.completeError(StateError('شبكة ضعيفة'));
      await drawFuture;
      expect(
        container
            .read(activeGameSessionProvider)
            .publicRound!
            .handCounts['u_me'],
        1,
      );
      expect(
        container.read(activeGameSessionProvider).errorMessage,
        contains('السحبة'),
      );

      // Low-latency Broadcast delta updates version cleanly
      bridge.emitBroadcastRound(
        Map<String, dynamic>.from(
          bridge.buildBundle(
            version: 3,
            phase: 'WAITING_FOR_DRAW',
            otherCount: 3,
          )['publicRound'] as Map,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(activeGameSessionProvider).publicRound!.version, 3);
    });
  });

  group('UI integration, RTL controls & burgundy/copper/cream visual rules',
      () {
    testWidgets(
      'Compact player opens drawer on GameTableScreen while keeping cards & buttons accessible',
      (tester) async {
        final fakeEngine = _FakeQadaMusicEngine();
        await tester.binding.setSurfaceSize(const Size(430, 932));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final container = ProviderContainer(
          overrides: [
            qadaMusicEngineProvider.overrideWithValue(fakeEngine),
            localAudioFilesPickerProvider.overrideWithValue(
              () async => const [
                (
                  path: '/tmp/el_qahwa_oud.mp3',
                  name: 'تقاسيم عود القهوة.mp3',
                  extension: 'mp3',
                ),
              ],
            ),
            fileExistsCheckerProvider.overrideWithValue((_) => true),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await fakeEngine.dispose();
        });

        await container.read(playerProfileProvider.notifier).updateProfile(
            uid: 'human_me', nickname: 'كابتن مودي', avatarId: 'avatar_1');
        final session = container.read(activeGameSessionProvider.notifier);
        await session.createRoom(
          title: 'سهرة القعدة',
          maxPlayers: 4,
          totalRounds: 5,
          direction: 'clockwise',
          visibility: 'private',
          challengeMode: 'every_round',
          turnTimerSeconds: 45,
          localPracticeMode: true,
        );
        await session.startMatch();

        if (_capture) {
          await tester.runAsync(() async {
            final arabic = FontLoader('NotoSansArabic')
              ..addFont(
                rootBundle.load('assets/identity/fonts/NotoSansArabic.ttf'),
              );
            final headline = FontLoader('ArefRuqaa')
              ..addFont(
                rootBundle.load('assets/identity/fonts/ArefRuqaa-Bold.ttf'),
              );
            await Future.wait([arabic.load(), headline.load()]);
          });
        }

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundaryKey,
            child: UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: ShayebTheme.buildTheme(),
                home: Directionality(
                  textDirection: TextDirection.rtl,
                  child: GameTableScreen(
                    onOpenChat: () {},
                    onLeaveMatch: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await _saveQadaCapture(tester, boundaryKey, 'qada_table_compact');

        expect(find.byKey(const Key('qada_music_compact_bar')), findsOneWidget);
        expect(find.textContaining('نجوم إف إم'), findsOneWidget);

        // Expand drawer inside gameplay
        await tester.tap(find.byKey(const Key('qada_music_expand_btn')));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byKey(const Key('qada_music_drawer')), findsOneWidget);
        expect(find.byKey(const Key('qada_tab_radio')), findsOneWidget);
        expect(find.byKey(const Key('qada_tab_local')), findsOneWidget);

        // Verify gameplay controls at bottom remain accessible while drawer is open
        final pair = ShayebDartRulesEngine.findFirstPair(
          container.read(activeGameSessionProvider).ownHand,
        );
        if (pair != null) {
          for (final cardId in [pair.$1, pair.$2]) {
            final cardFinder = find.byKey(ValueKey('hand_pos_$cardId'));
            await tester.ensureVisible(cardFinder);
            await tester.pump();
            await tester.tap(cardFinder);
            await tester.pump(const Duration(milliseconds: 80));
          }
          expect(find.byKey(const Key('btn_discard_pair')), findsOneWidget);
          expect(find.byKey(const Key('btn_discard_pair')).hitTestable(),
              findsOneWidget);
        } else {
          expect(find.byKey(const Key('btn_confirm_initial_pairs')),
              findsOneWidget);
        }

        // Select a station
        await tester.tap(find.byKey(const Key('qada_station_nagham_fm')));
        await tester.pump(const Duration(milliseconds: 60));
        expect(
          container.read(qadaMusicProvider).selectedStationId,
          'nagham_fm',
        );
        await _saveQadaCapture(tester, boundaryKey, 'qada_table_radio_drawer');

        // Switch to Local Phone Music tab and pick track + verify independent sliders
        await tester.tap(find.byKey(const Key('qada_tab_local')));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(find.byKey(const Key('qada_pick_local_btn')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.textContaining('تقاسيم عود القهوة'), findsWidgets);
        expect(
            find.byKey(const Key('qada_music_volume_slider')), findsOneWidget);
        expect(find.byKey(const Key('qada_sfx_volume_slider')), findsOneWidget);
        await _saveQadaCapture(tester, boundaryKey, 'qada_table_local_music');

        await session.leaveCurrentRoom();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    test(
        'new music UI & SVG assets contain zero green colors and zero decorative emojis',
        () {
      final newPaths = [
        'lib/core/music/radio_station.dart',
        'lib/core/music/local_music_track.dart',
        'lib/core/music/qada_music_engine.dart',
        'lib/core/music/qada_music_controller.dart',
        'lib/features/music/presentation/qada_music_player.dart',
        'assets/identity/vectors/radio.svg',
        'assets/identity/vectors/music_note.svg',
        'assets/identity/vectors/play_music.svg',
        'assets/identity/vectors/pause_music.svg',
        'assets/identity/vectors/skip_next.svg',
        'assets/identity/vectors/skip_prev.svg',
        'assets/identity/vectors/shuffle_music.svg',
        'assets/identity/vectors/repeat_music.svg',
        'assets/identity/vectors/volume_mute.svg',
      ];
      final greenColor = RegExp(
          r'Colors\.green|0xFF0[0-9A-F][8-9A-F]|#(?:00|1[0-9]|2[0-9]|3[0-9])[8-9a-f][0-9a-f]',
          caseSensitive: false);
      final emojiPattern = RegExp(
          r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{26FF}\u{2700}-\u{27BF}]',
          unicode: true);

      for (final rel in newPaths) {
        final content = File(rel).readAsStringSync();
        expect(greenColor.hasMatch(content), isFalse,
            reason: '$rel has green color');
        expect(emojiPattern.hasMatch(content), isFalse,
            reason: '$rel has decorative emoji');
      }
    });
  });
}

Future<void> _saveQadaCapture(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  if (!_capture) return;
  await tester.pump(const Duration(milliseconds: 240));
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final raw = bytes!.buffer.asUint8List();
      final previewFile = File('design/preview/$name.png');
      await previewFile.parent.create(recursive: true);
      await previewFile.writeAsBytes(raw);
      final artifactFile = File(
        'C:/Users/DELL/.gemini/antigravity/brain/a5d12b53-bfbd-436e-b3db-2a291f216aca/$name.png',
      );
      await artifactFile.writeAsBytes(raw);
    } finally {
      image.dispose();
    }
  });
}
