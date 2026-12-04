import 'dart:async';

import 'package:audio_session/audio_session.dart' as audio_session;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/widgets.dart';

/// Abstraction over the platform audio backend for «راديو القعدة» and local music.
///
/// Decoupled from `ShayebSoundService` so music focus, buffering watchdogs, and
/// live radio streaming operate independently of game SFX and networking.
abstract class QadaMusicEngine {
  Stream<bool> get playingStream;
  Stream<void> get completedStream;
  Stream<String> get errorStream;
  Stream<bool> get interruptionStream;

  Future<void> configureAudioSession();
  Future<void> playUrl(String url, {required double volume});
  Future<void> playLocalFile(String filePath, {required double volume});
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
  Future<void> setVolume(double volume);
  Future<void> setLooping(bool loop);
  Future<void> dispose();
}

/// Singleton production audio engine backed by `audioplayers` + `audio_session`.
class AudioPlayersQadaMusicEngine implements QadaMusicEngine {
  AudioPlayersQadaMusicEngine._internal();

  static final AudioPlayersQadaMusicEngine instance =
      AudioPlayersQadaMusicEngine._internal();

  static const Duration bufferingTimeout = Duration(seconds: 12);

  static final AudioContext musicAudioContext = AudioContext(
    android: const AudioContextAndroid(
      isSpeakerphoneOn: false,
      stayAwake: true,
      contentType: AndroidContentType.music,
      usageType: AndroidUsageType.media,
      audioFocus: AndroidAudioFocus.gain,
    ),
    iOS: AudioContextIOS(
      category: AVAudioSessionCategory.playback,
      options: const {},
    ),
  );

  final AudioPlayer _player = AudioPlayer(playerId: 'qada_music_player');
  final StreamController<bool> _playingController =
      StreamController<bool>.broadcast();
  final StreamController<void> _completedController =
      StreamController<void>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();
  final StreamController<bool> _interruptionController =
      StreamController<bool>.broadcast();

  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<void>? _completeSub;
  StreamSubscription<audio_session.AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<void>? _noisySub;
  Timer? _bufferingWatchdog;

  bool _sessionConfigured = false;
  bool _contextConfigured = false;
  bool _listenersAttached = false;
  bool _pausedByInterruption = false;
  bool _isDucked = false;
  double _targetVolume = 0.35;

  bool get _isWidgetTest =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  @override
  Stream<bool> get playingStream => _playingController.stream;

  @override
  Stream<void> get completedStream => _completedController.stream;

  @override
  Stream<String> get errorStream => _errorController.stream;

  @override
  Stream<bool> get interruptionStream => _interruptionController.stream;

  void _attachListeners() {
    if (_listenersAttached) return;
    _listenersAttached = true;

    _stateSub = _player.onPlayerStateChanged.listen(
      (state) {
        if (state == PlayerState.playing) {
          _bufferingWatchdog?.cancel();
          _bufferingWatchdog = null;
          _playingController.add(true);
        } else if (state == PlayerState.paused ||
            state == PlayerState.stopped ||
            state == PlayerState.completed) {
          _playingController.add(false);
        }
      },
      onError: (_) {
        _bufferingWatchdog?.cancel();
        _errorController.add('تعذر تشغيل الصوت حالياً');
      },
    );

    _completeSub = _player.onPlayerComplete.listen((_) {
      _bufferingWatchdog?.cancel();
      _completedController.add(null);
    });
  }

  @override
  Future<void> configureAudioSession() async {
    _attachListeners();
    if (_isWidgetTest) return;

    if (!_contextConfigured) {
      _contextConfigured = true;
      try {
        await _player.setAudioContext(musicAudioContext);
      } catch (_) {}
    }

    if (_sessionConfigured) return;
    _sessionConfigured = true;
    try {
      final session = await audio_session.AudioSession.instance;
      await session.configure(
        const audio_session.AudioSessionConfiguration.music(),
      );

      _interruptionSub = session.interruptionEventStream.listen((event) async {
        if (event.begin) {
          if (event.type == audio_session.AudioInterruptionType.duck) {
            _isDucked = true;
            try {
              await _player.setVolume((_targetVolume * 0.25).clamp(0.0, 1.0));
            } catch (_) {}
          } else {
            _pausedByInterruption = true;
            _interruptionController.add(true);
          }
        } else {
          if (_isDucked) {
            _isDucked = false;
            try {
              await _player.setVolume(_targetVolume);
            } catch (_) {}
          } else if (_pausedByInterruption) {
            _pausedByInterruption = false;
            if (event.type == audio_session.AudioInterruptionType.pause) {
              _interruptionController.add(false);
            }
          }
        }
      });

      _noisySub = session.becomingNoisyEventStream.listen((_) {
        _pausedByInterruption = false;
        _interruptionController.add(true);
      });
    } catch (_) {}
  }

  void _startBufferingWatchdog(String timeoutMessage) {
    _bufferingWatchdog?.cancel();
    _bufferingWatchdog = Timer(bufferingTimeout, () async {
      _bufferingWatchdog = null;
      try {
        await _player.stop();
      } catch (_) {}
      _errorController.add(timeoutMessage);
    });
  }

  @override
  Future<void> playUrl(String url, {required double volume}) async {
    await configureAudioSession();
    _targetVolume = volume.clamp(0.0, 1.0);
    if (_isWidgetTest) return;

    try {
      final session = await audio_session.AudioSession.instance;
      await session.setActive(true);
    } catch (_) {}

    _startBufferingWatchdog('البث غير متاح حالياً، جرّب محطة تانية');
    try {
      await _player.stop().timeout(const Duration(seconds: 2));
      await _player
          .play(
            UrlSource(url, mimeType: 'audio/mpeg'),
            volume: _targetVolume,
          )
          .timeout(bufferingTimeout);
    } on TimeoutException {
      _bufferingWatchdog?.cancel();
      _errorController.add('البث بطيء أو متوقف دلوقتي، جرّب محطة تانية');
    } catch (_) {
      _bufferingWatchdog?.cancel();
      _errorController.add('مش عارفين نوصل للمحطة دي دلوقتي، جرّب محطة تانية');
    }
  }

  @override
  Future<void> playLocalFile(String filePath, {required double volume}) async {
    await configureAudioSession();
    _targetVolume = volume.clamp(0.0, 1.0);
    if (_isWidgetTest) return;

    try {
      final session = await audio_session.AudioSession.instance;
      await session.setActive(true);
    } catch (_) {}

    _bufferingWatchdog?.cancel();
    try {
      await _player.stop().timeout(const Duration(seconds: 2));
      await _player
          .play(DeviceFileSource(filePath), volume: _targetVolume)
          .timeout(const Duration(seconds: 6));
    } catch (_) {
      _errorController.add('الملف الصوتي غير متاح أو صيغته مش مدعومة');
    }
  }

  @override
  Future<void> pause() async {
    _bufferingWatchdog?.cancel();
    if (_isWidgetTest) return;
    try {
      await _player.pause().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  @override
  Future<void> resume() async {
    if (_isWidgetTest) return;
    try {
      final session = await audio_session.AudioSession.instance;
      await session.setActive(true);
    } catch (_) {}
    try {
      await _player.resume().timeout(const Duration(seconds: 3));
    } catch (_) {
      _errorController.add('تعذر استئناف التشغيل');
    }
  }

  @override
  Future<void> stop() async {
    _bufferingWatchdog?.cancel();
    if (_isWidgetTest) return;
    try {
      await _player.stop().timeout(const Duration(seconds: 2));
    } catch (_) {}
    try {
      final session = await audio_session.AudioSession.instance;
      await session.setActive(false);
    } catch (_) {}
  }

  @override
  Future<void> setVolume(double volume) async {
    _targetVolume = volume.clamp(0.0, 1.0);
    if (_isWidgetTest) return;
    try {
      await _player.setVolume(_isDucked ? _targetVolume * 0.25 : _targetVolume);
    } catch (_) {}
  }

  @override
  Future<void> setLooping(bool loop) async {
    if (_isWidgetTest) return;
    try {
      await _player.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.stop);
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    _bufferingWatchdog?.cancel();
    await _stateSub?.cancel();
    await _completeSub?.cancel();
    await _interruptionSub?.cancel();
    await _noisySub?.cancel();
    await _playingController.close();
    await _completedController.close();
    await _errorController.close();
    await _interruptionController.close();
    if (!_isWidgetTest) {
      try {
        await _player.dispose();
      } catch (_) {}
    }
  }
}
