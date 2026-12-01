import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// All gameplay sound events for ورقة الشايب.
enum ShayebSoundEvent {
  buttonTap,
  cardShuffle,
  cardDeal,
  cardSelect,
  cardDraw,
  cardFlip,
  pairMatched,
  yourTurn,
  opponentEscaped,
  kingSuspense,
  kingReveal,
  roundLost,
  challengeReveal,
  matchVictory,
  roomJoined,
  matchCompleted,
}

/// Centralized soft-acoustic audio & gentle haptics manager.
/// - Safe quiet default volume (`0.12`).
/// - Single-player channel + 110ms cooldown prevents overlapping noise.
/// - Silences card selection taps and excessive stingers so gameplay stays calm.
class ShayebSoundService {
  ShayebSoundService({
    this.soundEnabled = true,
    this.hapticsEnabled = true,
    double volume = defaultVolume,
  }) : _volume = volume.clamp(0.0, 1.0);

  static const double defaultVolume = 0.12;
  static const Duration _overlapCooldown = Duration(milliseconds: 110);

  /// Non-exclusive audio context so short gameplay sound effects mix calmly
  /// without stealing audio focus from «راديو القعدة» or the player's music.
  static final AudioContext sfxAudioContext = AudioContext(
    android: const AudioContextAndroid(
      isSpeakerphoneOn: false,
      stayAwake: false,
      contentType: AndroidContentType.sonification,
      usageType: AndroidUsageType.game,
      audioFocus: AndroidAudioFocus.none,
    ),
    iOS: AudioContextIOS(
      category: AVAudioSessionCategory.ambient,
      options: const {},
    ),
  );

  bool soundEnabled;
  bool hapticsEnabled;
  double _volume;

  double get volume => _volume;
  set volume(double value) {
    _volume = value.clamp(0.0, 1.0);
  }

  AudioPlayer? _player;
  bool _audioContextApplied = false;
  DateTime? _lastPlayedAt;
  bool _issuingPlayback = false;

  bool get _isWidgetTest =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  static const Map<ShayebSoundEvent, String> soundAssetFiles = {
    ShayebSoundEvent.buttonTap: 'button_click.wav',
    ShayebSoundEvent.cardShuffle: 'card_shuffle.wav',
    ShayebSoundEvent.cardDeal: 'card_deal.wav',
    ShayebSoundEvent.cardSelect: 'card_select.wav',
    ShayebSoundEvent.cardDraw: 'card_draw.wav',
    ShayebSoundEvent.cardFlip: 'card_flip.wav',
    ShayebSoundEvent.pairMatched: 'pair_matched.wav',
    ShayebSoundEvent.yourTurn: 'your_turn.wav',
    ShayebSoundEvent.opponentEscaped: 'opponent_escaped.wav',
    ShayebSoundEvent.kingSuspense: 'king_suspense.wav',
    ShayebSoundEvent.kingReveal: 'king_reveal.wav',
    ShayebSoundEvent.roundLost: 'round_lost.wav',
    ShayebSoundEvent.challengeReveal: 'challenge_reveal.wav',
    ShayebSoundEvent.matchVictory: 'match_victory.wav',
    ShayebSoundEvent.roomJoined: 'room_joined.wav',
    ShayebSoundEvent.matchCompleted: 'match_completed.wav',
  };

  /// Events intentionally muted to eliminate loud/repetitive distraction.
  static const Set<ShayebSoundEvent> _quietMutedEvents = {
    ShayebSoundEvent.cardSelect,
    ShayebSoundEvent.kingSuspense,
    ShayebSoundEvent.opponentEscaped,
    ShayebSoundEvent.challengeReveal,
    ShayebSoundEvent.matchCompleted,
    ShayebSoundEvent.roomJoined,
  };

  /// Returns true when the event produces acoustic playback (non-muted).
  static bool isEventAudible(ShayebSoundEvent event) =>
      !_quietMutedEvents.contains(event);

  Future<void> trigger(ShayebSoundEvent event) {
    unawaited(_playInternal(event));
    return Future<void>.value();
  }

  Future<void> _playInternal(ShayebSoundEvent event) async {
    if (hapticsEnabled) {
      await _triggerHaptic(event);
    }
    if (!soundEnabled || _volume <= 0.005 || _isWidgetTest) return;
    if (_quietMutedEvents.contains(event) || _issuingPlayback) return;

    final now = DateTime.now();
    if (_lastPlayedAt != null &&
        now.difference(_lastPlayedAt!) < _overlapCooldown) {
      return;
    }
    _lastPlayedAt = now;

    final file = soundAssetFiles[event];
    if (file == null) return;

    final player = (_player ??= AudioPlayer());
    _issuingPlayback = true;
    try {
      if (!_audioContextApplied) {
        _audioContextApplied = true;
        await player.setAudioContext(sfxAudioContext);
      }
      await player.stop().timeout(const Duration(milliseconds: 250));
      await player
          .play(AssetSource('sounds/$file'), volume: _volume)
          .timeout(const Duration(milliseconds: 250));
    } catch (_) {
      // Headless / autoplay restricted environment: fail silently.
    } finally {
      _issuingPlayback = false;
    }
  }

  Future<void> _triggerHaptic(ShayebSoundEvent event) async {
    try {
      switch (event) {
        case ShayebSoundEvent.buttonTap:
        case ShayebSoundEvent.cardSelect:
        case ShayebSoundEvent.cardDeal:
        case ShayebSoundEvent.cardFlip:
          await HapticFeedback.selectionClick();
          break;
        case ShayebSoundEvent.cardDraw:
        case ShayebSoundEvent.pairMatched:
        case ShayebSoundEvent.yourTurn:
        case ShayebSoundEvent.kingReveal:
        case ShayebSoundEvent.roundLost:
        case ShayebSoundEvent.matchVictory:
          await HapticFeedback.lightImpact();
          break;
        case ShayebSoundEvent.opponentEscaped:
        case ShayebSoundEvent.challengeReveal:
        case ShayebSoundEvent.kingSuspense:
        case ShayebSoundEvent.roomJoined:
        case ShayebSoundEvent.matchCompleted:
        case ShayebSoundEvent.cardShuffle:
          break;
      }
    } catch (_) {}
  }

  Future<void> dispose() async {
    try {
      await _player?.dispose();
    } catch (_) {}
  }
}
