import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_music_track.dart';
import 'qada_music_engine.dart';
import 'radio_station.dart';

enum QadaMusicMode { radio, local }

enum QadaPlaybackStatus { idle, buffering, playing, paused, error }

enum QadaRepeatMode { off, all, one }

typedef LocalAudioFilesPicker
    = Future<List<({String path, String? name, String extension})>> Function();
typedef FileExistsChecker = bool Function(String path);

class QadaMusicState {
  const QadaMusicState({
    this.mode = QadaMusicMode.radio,
    this.status = QadaPlaybackStatus.idle,
    this.repeatMode = QadaRepeatMode.all,
    this.shuffleEnabled = false,
    this.isMuted = false,
    this.volume = 0.35,
    this.backgroundPlaybackEnabled = true,
    this.isExpanded = false,
    this.stations = EgyptianRadioDirectory.defaultStations,
    this.selectedStationId = 'nogoum_fm',
    this.localTracks = const [],
    this.currentLocalTrackIndex = -1,
    this.statusMessage,
  });

  final QadaMusicMode mode;
  final QadaPlaybackStatus status;
  final QadaRepeatMode repeatMode;
  final bool shuffleEnabled;
  final bool isMuted;
  final double volume;
  final bool backgroundPlaybackEnabled;
  final bool isExpanded;
  final List<RadioStation> stations;
  final String selectedStationId;
  final List<LocalMusicTrack> localTracks;
  final int currentLocalTrackIndex;
  final String? statusMessage;

  RadioStation get activeStation {
    for (final s in stations) {
      if (s.id == selectedStationId) return s;
    }
    return stations.first;
  }

  LocalMusicTrack? get currentLocalTrack {
    if (currentLocalTrackIndex < 0 ||
        currentLocalTrackIndex >= localTracks.length) {
      return null;
    }
    return localTracks[currentLocalTrackIndex];
  }

  bool get isPlayingOrBuffering =>
      status == QadaPlaybackStatus.playing ||
      status == QadaPlaybackStatus.buffering;

  double get effectiveVolume => isMuted ? 0.0 : volume.clamp(0.0, 1.0);

  String get displayTitleAr {
    if (mode == QadaMusicMode.local) {
      final track = currentLocalTrack;
      if (track != null) return track.title;
      return 'اختر أغاني من الموبايل';
    }
    final station = activeStation;
    return station.frequency != null
        ? '${station.nameAr} (${station.frequency})'
        : station.nameAr;
  }

  QadaMusicState copyWith({
    QadaMusicMode? mode,
    QadaPlaybackStatus? status,
    QadaRepeatMode? repeatMode,
    bool? shuffleEnabled,
    bool? isMuted,
    double? volume,
    bool? backgroundPlaybackEnabled,
    bool? isExpanded,
    List<RadioStation>? stations,
    String? selectedStationId,
    List<LocalMusicTrack>? localTracks,
    int? currentLocalTrackIndex,
    String? statusMessage,
    bool clearStatusMessage = false,
  }) {
    return QadaMusicState(
      mode: mode ?? this.mode,
      status: status ?? this.status,
      repeatMode: repeatMode ?? this.repeatMode,
      shuffleEnabled: shuffleEnabled ?? this.shuffleEnabled,
      isMuted: isMuted ?? this.isMuted,
      volume: (volume ?? this.volume).clamp(0.0, 1.0),
      backgroundPlaybackEnabled:
          backgroundPlaybackEnabled ?? this.backgroundPlaybackEnabled,
      isExpanded: isExpanded ?? this.isExpanded,
      stations: stations ?? this.stations,
      selectedStationId: selectedStationId ?? this.selectedStationId,
      localTracks: localTracks ?? this.localTracks,
      currentLocalTrackIndex:
          currentLocalTrackIndex ?? this.currentLocalTrackIndex,
      statusMessage:
          clearStatusMessage ? null : (statusMessage ?? this.statusMessage),
    );
  }
}

final qadaMusicEngineProvider = Provider<QadaMusicEngine>((ref) {
  return AudioPlayersQadaMusicEngine.instance;
});

final localAudioFilesPickerProvider = Provider<LocalAudioFilesPicker>((ref) {
  return () async {
    if (kIsWeb) {
      throw UnsupportedError('Local playlists require device storage');
    }
    final result = await FilePicker.platform.pickFiles(
      type: FileType.audio,
      allowMultiple: true,
      withData: false,
      withReadStream: true,
    );
    if (result == null) return const [];

    final library = await _privateMusicDirectory();
    final out = <({String path, String? name, String extension})>[];
    for (final file in result.files) {
      final ext = LocalMusicTrack.extractExtension(file.name);
      if (!LocalMusicTrack.isSupportedExtension(ext)) continue;
      final entry = await library.createTemp('track_');
      final target = File('${entry.path}/audio.$ext');
      try {
        final sourcePath = file.path;
        if (sourcePath != null && await File(sourcePath).exists()) {
          await File(sourcePath).copy(target.path);
        } else if (!kIsWeb &&
            defaultTargetPlatform == TargetPlatform.android &&
            (file.identifier?.startsWith('content://') ?? false)) {
          await _androidImporter.invokeMethod<void>('copyDocument', {
            'uri': file.identifier,
            'entry':
                entry.uri.pathSegments.where((part) => part.isNotEmpty).last,
            'extension': ext,
          });
        } else if (file.readStream case final stream?) {
          await stream.pipe(target.openWrite());
        }
        if (!await target.exists() || await target.length() == 0) {
          throw const FileSystemException('Empty audio document');
        }
        out.add((path: target.path, name: file.name, extension: ext));
      } on Exception {
        await entry.delete(recursive: true);
      }
    }
    if (out.isEmpty && result.files.isNotEmpty) {
      throw const FileSystemException('No accessible supported audio files');
    }
    return out;
  };
});

const _androidImporter = MethodChannel('com.waraqet.elshayeb/local_music');

Future<Directory> _privateMusicDirectory() async {
  final support = await getApplicationSupportDirectory();
  return Directory('${support.path}/qada_audio').create(recursive: true);
}

Future<void> _removeImportedTrack(String path) async {
  if (kIsWeb) return;
  try {
    final library = await _privateMusicDirectory();
    final file = File(path);
    final entry = file.parent;
    if (entry.parent.path == library.path &&
        !FileSystemEntity.isLinkSync(entry.path) &&
        entry.uri.pathSegments
            .where((part) => part.isNotEmpty)
            .last
            .startsWith('track_')) {
      // Older playlists can point to a user-owned original. Delete only copies.
      if (await file.exists()) await file.delete();
      await entry.delete();
    }
  } on FileSystemException {
    // The system may have cleared an imported track before the user removed it.
  }
}

final fileExistsCheckerProvider = Provider<FileExistsChecker>((ref) {
  return (path) {
    try {
      return File(path).existsSync();
    } catch (_) {
      return false;
    }
  };
});

final qadaMusicProvider =
    StateNotifierProvider<QadaMusicController, QadaMusicState>((ref) {
  final engine = ref.read(qadaMusicEngineProvider);
  final picker = ref.read(localAudioFilesPickerProvider);
  final fileExists = ref.read(fileExistsCheckerProvider);
  return QadaMusicController(
    engine: engine,
    pickFiles: picker,
    fileExists: fileExists,
    removeImportedTrack: _removeImportedTrack,
  );
});

/// Device-only controller for «راديو القعدة» and private phone music playlists.
///
/// Zero audio bytes, local paths, or radio activity leave the user's device.
class QadaMusicController extends StateNotifier<QadaMusicState> {
  QadaMusicController({
    required QadaMusicEngine engine,
    required LocalAudioFilesPicker pickFiles,
    required FileExistsChecker fileExists,
    Future<void> Function(String path)? removeImportedTrack,
    Random? random,
  })  : _engine = engine,
        _pickFiles = pickFiles,
        _fileExists = fileExists,
        _removeImported = removeImportedTrack,
        _rng = random ?? Random(),
        super(const QadaMusicState()) {
    _playingSub = _engine.playingStream.listen((isPlaying) {
      if (!mounted) return;
      if (isPlaying) {
        state = state.copyWith(
          status: QadaPlaybackStatus.playing,
          clearStatusMessage: true,
        );
      } else if (state.status == QadaPlaybackStatus.playing) {
        state = state.copyWith(status: QadaPlaybackStatus.paused);
      }
    });
    _completedSub = _engine.completedStream.listen((_) {
      if (mounted) unawaited(_handleTrackCompleted());
    });
    _errorSub = _engine.errorStream.listen((message) {
      if (!mounted) return;
      _loadedLocalPath = null;
      state = state.copyWith(
        status: QadaPlaybackStatus.error,
        statusMessage: message,
      );
    });
    _interruptionSub = _engine.interruptionStream.listen((interrupted) {
      if (!mounted) return;
      unawaited(_handleInterruption(interrupted));
    });
  }

  static const _kModeKey = 'qada_music_mode';
  static const _kVolumeKey = 'qada_music_volume';
  static const _kMutedKey = 'qada_music_muted';
  static const _kStationKey = 'qada_music_station_id';
  static const _kCustomStationsKey = 'qada_music_custom_stations';
  static const _kLocalTracksKey = 'qada_music_local_tracks';
  static const _kLocalIndexKey = 'qada_music_local_index';
  static const _kRepeatKey = 'qada_music_repeat';
  static const _kShuffleKey = 'qada_music_shuffle';
  static const _kBackgroundKey = 'qada_music_background';

  final QadaMusicEngine _engine;
  final LocalAudioFilesPicker _pickFiles;
  final FileExistsChecker _fileExists;
  final Future<void> Function(String path)? _removeImported;
  final Random _rng;

  StreamSubscription<bool>? _playingSub;
  StreamSubscription<void>? _completedSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<bool>? _interruptionSub;

  bool _pausedByLifecycle = false;
  bool _pausedByInterruption = false;

  Future<void> loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final custom = EgyptianRadioDirectory.decodeCustomStations(
        prefs.getString(_kCustomStationsKey),
      );
      final allStations = [
        ...EgyptianRadioDirectory.defaultStations,
        ...custom,
      ];
      final savedStation = prefs.getString(_kStationKey) ?? 'nogoum_fm';
      final validStation = allStations.any((s) => s.id == savedStation)
          ? savedStation
          : allStations.first.id;

      final tracks = LocalMusicTrack.decodePlaylist(
        prefs.getString(_kLocalTracksKey),
      )
          .map((t) => t.copyWith(isAccessible: _fileExists(t.filePath)))
          .toList(growable: false);
      final rawIdx = prefs.getInt(_kLocalIndexKey) ?? (tracks.isEmpty ? -1 : 0);
      final validIdx =
          tracks.isEmpty ? -1 : rawIdx.clamp(0, tracks.length - 1).toInt();

      final modeName = prefs.getString(_kModeKey);
      final mode = modeName == QadaMusicMode.local.name && tracks.isNotEmpty
          ? QadaMusicMode.local
          : QadaMusicMode.radio;

      final repeatName = prefs.getString(_kRepeatKey);
      final repeat = QadaRepeatMode.values.firstWhere(
        (r) => r.name == repeatName,
        orElse: () => QadaRepeatMode.all,
      );

      final volume = (prefs.getDouble(_kVolumeKey) ?? 0.35).clamp(0.0, 1.0);
      final isMuted = prefs.getBool(_kMutedKey) ?? false;
      final shuffle = prefs.getBool(_kShuffleKey) ?? false;
      final bg = prefs.getBool(_kBackgroundKey) ?? true;

      if (!mounted) return;
      state = state.copyWith(
        mode: mode,
        stations: allStations,
        selectedStationId: validStation,
        localTracks: tracks,
        currentLocalTrackIndex: validIdx,
        volume: volume,
        isMuted: isMuted,
        repeatMode: repeat,
        shuffleEnabled: shuffle,
        backgroundPlaybackEnabled: bg,
      );
      await _engine.setLooping(repeat == QadaRepeatMode.one);
    } catch (_) {}
  }

  Future<void> _savePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final customStations =
          state.stations.where((s) => s.isCustom).toList(growable: false);
      await prefs.setString(_kModeKey, state.mode.name);
      await prefs.setDouble(_kVolumeKey, state.volume);
      await prefs.setBool(_kMutedKey, state.isMuted);
      await prefs.setString(_kStationKey, state.selectedStationId);
      await prefs.setString(
        _kCustomStationsKey,
        EgyptianRadioDirectory.encodeCustomStations(customStations),
      );
      await prefs.setString(
        _kLocalTracksKey,
        LocalMusicTrack.encodePlaylist(state.localTracks),
      );
      await prefs.setInt(_kLocalIndexKey, state.currentLocalTrackIndex);
      await prefs.setString(_kRepeatKey, state.repeatMode.name);
      await prefs.setBool(_kShuffleKey, state.shuffleEnabled);
      await prefs.setBool(_kBackgroundKey, state.backgroundPlaybackEnabled);
    } catch (_) {}
  }

  void toggleExpanded() {
    state = state.copyWith(isExpanded: !state.isExpanded);
  }

  void setExpanded(bool expanded) {
    if (state.isExpanded == expanded) return;
    state = state.copyWith(isExpanded: expanded);
  }

  Future<void> switchMode(QadaMusicMode mode) async {
    if (state.mode == mode) return;
    state = state.copyWith(mode: mode, clearStatusMessage: true);
    await _savePrefs();
  }

  Future<void> togglePlayPause() async {
    if (state.status == QadaPlaybackStatus.playing ||
        state.status == QadaPlaybackStatus.buffering) {
      await pause();
      return;
    }
    if (state.status == QadaPlaybackStatus.paused &&
        state.mode == QadaMusicMode.local &&
        state.currentLocalTrack != null) {
      await _resumeActiveSource();
      return;
    }
    if (state.mode == QadaMusicMode.radio) {
      await selectStation(state.selectedStationId);
    } else {
      await _playCurrentLocalOrSkip();
    }
  }

  Future<void> pause() async {
    _pausedByLifecycle = false;
    _pausedByInterruption = false;
    await _engine.pause();
    state = state.copyWith(
      status: QadaPlaybackStatus.paused,
      clearStatusMessage: true,
    );
  }

  Future<void> selectStation(String stationId) async {
    final idx = state.stations.indexWhere((s) => s.id == stationId);
    final station = idx >= 0 ? state.stations[idx] : state.stations.first;
    _pausedByLifecycle = false;
    _pausedByInterruption = false;
    state = state.copyWith(
      mode: QadaMusicMode.radio,
      selectedStationId: station.id,
      status: QadaPlaybackStatus.buffering,
      statusMessage: 'جاري تحميل ${station.nameAr}...',
    );
    await _savePrefs();
    await _engine.setLooping(false);
    _loadedLocalPath = null;
    await _engine.playUrl(station.streamUrl, volume: _outputVolume);
  }

  Future<bool> addCustomStation({
    required String nameAr,
    required String url,
    String? frequency,
  }) async {
    final trimmedName = nameAr.trim();
    final trimmedUrl = url.trim();
    if (trimmedName.isEmpty || !RadioStation.isValidStreamUrl(trimmedUrl)) {
      state = state.copyWith(
        statusMessage: 'لازم تكتب اسم المحطة ورابط بث مباشر يبدأ بـ https://',
      );
      return false;
    }
    final station = RadioStation(
      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
      nameAr: trimmedName,
      subtitleAr: 'محطة مضافة محلياً',
      streamUrl: trimmedUrl,
      frequency: frequency?.trim().isEmpty == true ? null : frequency?.trim(),
      isCustom: true,
    );
    state = state.copyWith(
      stations: [...state.stations, station],
      clearStatusMessage: true,
    );
    await _savePrefs();
    return true;
  }

  Future<void> removeCustomStation(String stationId) async {
    final filtered = state.stations
        .where((s) => !s.isCustom || s.id != stationId)
        .toList(growable: false);
    final nextSelected = filtered.any((s) => s.id == state.selectedStationId)
        ? state.selectedStationId
        : filtered.first.id;
    state = state.copyWith(
      stations: filtered,
      selectedStationId: nextSelected,
    );
    await _savePrefs();
  }

  Future<int> pickLocalAudioFiles() async {
    List<({String path, String? name, String extension})> picked;
    try {
      picked = await _pickFiles();
    } catch (_) {
      state = state.copyWith(
        statusMessage: 'تعذر فتح ملفات الصوت من الموبايل، راجع الأذونات',
      );
      return 0;
    }
    if (picked.isEmpty) return 0;

    final existingPaths = state.localTracks.map((t) => t.filePath).toSet();
    final now = DateTime.now().millisecondsSinceEpoch;
    final added = <LocalMusicTrack>[];
    for (final item in picked) {
      if (existingPaths.contains(item.path)) continue;
      if (!LocalMusicTrack.isSupportedExtension(item.extension)) continue;
      existingPaths.add(item.path);
      added.add(
        LocalMusicTrack(
          id: 'local_${now}_${added.length}',
          title:
              LocalMusicTrack.deriveTitle(item.path, fallbackName: item.name),
          filePath: item.path,
          extension: item.extension.toLowerCase(),
          addedAtMs: now,
          isAccessible: _fileExists(item.path),
        ),
      );
    }

    if (added.isEmpty) return 0;
    final nextTracks = [...state.localTracks, ...added];
    final nextIndex =
        state.localTracks.isEmpty ? 0 : state.currentLocalTrackIndex;
    state = state.copyWith(
      localTracks: nextTracks,
      currentLocalTrackIndex: nextIndex < 0 ? 0 : nextIndex,
      mode: QadaMusicMode.local,
      clearStatusMessage: true,
    );
    await _savePrefs();
    await playLocalTrack(state.localTracks.length - added.length);
    return added.length;
  }

  Future<void> playLocalTrack(int index) async {
    if (state.localTracks.isEmpty) {
      state = state.copyWith(
        mode: QadaMusicMode.local,
        status: QadaPlaybackStatus.idle,
        statusMessage: 'أضف أغاني من موبايلك عشان تسمعها في القعدة',
      );
      return;
    }
    final safeIdx = index.clamp(0, state.localTracks.length - 1).toInt();
    state = state.copyWith(
      mode: QadaMusicMode.local,
      currentLocalTrackIndex: safeIdx,
      clearStatusMessage: true,
    );
    await _savePrefs();
    await _playCurrentLocalOrSkip();
  }

  Future<void> _playCurrentLocalOrSkip() async {
    if (state.localTracks.isEmpty) return;
    final total = state.localTracks.length;
    final startIdx = state.currentLocalTrackIndex < 0
        ? 0
        : state.currentLocalTrackIndex % total;

    final updated = List<LocalMusicTrack>.from(state.localTracks);
    int? chosenIdx;
    var skippedMissing = false;

    for (var offset = 0; offset < total; offset++) {
      final candidateIdx = (startIdx + offset) % total;
      final track = updated[candidateIdx];
      final exists = _fileExists(track.filePath);
      updated[candidateIdx] = track.copyWith(isAccessible: exists);
      if (exists && chosenIdx == null) {
        chosenIdx = candidateIdx;
        break;
      } else if (!exists) {
        skippedMissing = true;
      }
    }

    if (chosenIdx == null) {
      await _engine.stop();
      state = state.copyWith(
        localTracks: updated,
        status: QadaPlaybackStatus.error,
        statusMessage:
            'الملفات الصوتية المختارة اتمسحت أو صلاحية الوصول اتسحبت',
      );
      return;
    }

    final target = updated[chosenIdx];
    _pausedByLifecycle = false;
    _pausedByInterruption = false;
    state = state.copyWith(
      localTracks: updated,
      currentLocalTrackIndex: chosenIdx,
      status: QadaPlaybackStatus.buffering,
      statusMessage:
          skippedMissing ? 'تم تخطي ملف غير متاح وتشغيل ${target.title}' : null,
      clearStatusMessage: !skippedMissing,
    );
    await _engine.setLooping(state.repeatMode == QadaRepeatMode.one);
    _loadedLocalPath = target.filePath;
    await _engine.playLocalFile(target.filePath, volume: _outputVolume);
  }

  Future<void> removeLocalTrack(String trackId) async {
    final removingIdx = state.localTracks.indexWhere((t) => t.id == trackId);
    if (removingIdx < 0) return;

    final removedPath = state.localTracks[removingIdx].filePath;
    if (_loadedLocalPath == removedPath) _loadedLocalPath = null;
    final wasPlayingRemoved = state.mode == QadaMusicMode.local &&
        removingIdx == state.currentLocalTrackIndex &&
        state.isPlayingOrBuffering;
    final updated =
        state.localTracks.where((t) => t.id != trackId).toList(growable: false);

    int nextIdx;
    if (updated.isEmpty) {
      nextIdx = -1;
    } else if (removingIdx < state.currentLocalTrackIndex) {
      nextIdx = state.currentLocalTrackIndex - 1;
    } else {
      nextIdx =
          state.currentLocalTrackIndex.clamp(0, updated.length - 1).toInt();
    }

    state = state.copyWith(
      localTracks: updated,
      currentLocalTrackIndex: nextIdx,
    );
    await _savePrefs();

    if (updated.isEmpty && state.mode == QadaMusicMode.local) {
      await _engine.stop();
      state = state.copyWith(status: QadaPlaybackStatus.idle);
    } else if (wasPlayingRemoved && nextIdx >= 0) {
      await _playCurrentLocalOrSkip();
    }
    await _removeImported?.call(removedPath);
  }

  Future<void> nextTrack() async {
    if (state.mode == QadaMusicMode.radio) {
      final idx =
          state.stations.indexWhere((s) => s.id == state.selectedStationId);
      final nextIdx = idx < 0 ? 0 : (idx + 1) % state.stations.length;
      await selectStation(state.stations[nextIdx].id);
      return;
    }
    if (state.localTracks.isEmpty) return;

    final nextIdx = _resolveNextLocalIndex(manualSkip: true);
    if (nextIdx == null) return;
    await playLocalTrack(nextIdx);
  }

  Future<void> previousTrack() async {
    if (state.mode == QadaMusicMode.radio) {
      final idx =
          state.stations.indexWhere((s) => s.id == state.selectedStationId);
      final prevIdx = idx <= 0 ? state.stations.length - 1 : idx - 1;
      await selectStation(state.stations[prevIdx].id);
      return;
    }
    if (state.localTracks.isEmpty) return;
    final current =
        state.currentLocalTrackIndex < 0 ? 0 : state.currentLocalTrackIndex;
    final prevIdx = current <= 0 ? state.localTracks.length - 1 : current - 1;
    await playLocalTrack(prevIdx);
  }

  int? _resolveNextLocalIndex({required bool manualSkip}) {
    final total = state.localTracks.length;
    if (total == 0) return null;
    if (!manualSkip && state.repeatMode == QadaRepeatMode.one) {
      return state.currentLocalTrackIndex.clamp(0, total - 1).toInt();
    }
    final accessibleIndices = <int>[];
    for (var i = 0; i < total; i++) {
      if (_fileExists(state.localTracks[i].filePath)) {
        accessibleIndices.add(i);
      }
    }
    if (accessibleIndices.isEmpty) return 0;
    if (state.shuffleEnabled && accessibleIndices.length > 1) {
      final candidates = accessibleIndices
          .where((i) => i != state.currentLocalTrackIndex)
          .toList(growable: false);
      return candidates[_rng.nextInt(candidates.length)];
    }
    final current =
        state.currentLocalTrackIndex < 0 ? -1 : state.currentLocalTrackIndex;
    final nextPos = current + 1;
    if (nextPos >= total) {
      if (!manualSkip && state.repeatMode == QadaRepeatMode.off) {
        return null;
      }
      return 0;
    }
    return nextPos;
  }

  Future<void> _handleTrackCompleted() async {
    if (state.mode != QadaMusicMode.local || state.localTracks.isEmpty) return;
    final nextIdx = _resolveNextLocalIndex(manualSkip: false);
    if (nextIdx == null) {
      _loadedLocalPath = null;
      await _engine.stop();
      state = state.copyWith(status: QadaPlaybackStatus.paused);
      return;
    }
    await playLocalTrack(nextIdx);
  }

  Future<void> toggleShuffle() async {
    state = state.copyWith(shuffleEnabled: !state.shuffleEnabled);
    await _savePrefs();
  }

  Future<void> cycleRepeatMode() async {
    final next = switch (state.repeatMode) {
      QadaRepeatMode.off => QadaRepeatMode.all,
      QadaRepeatMode.all => QadaRepeatMode.one,
      QadaRepeatMode.one => QadaRepeatMode.off,
    };
    state = state.copyWith(repeatMode: next);
    await _engine.setLooping(next == QadaRepeatMode.one);
    await _savePrefs();
  }

  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    state = state.copyWith(
      volume: clamped,
      isMuted: clamped <= 0.001 ? true : false,
    );
    await _engine.setVolume(_outputVolume);
    await _savePrefs();
  }

  double _duckFactor = 1.0;
  double get _outputVolume => state.effectiveVolume * _duckFactor;
  String? _loadedLocalPath;

  /// Lowers radio / local music while players talk. Never persisted.
  Future<void> setDucked(bool ducked) async {
    final next = ducked ? 0.25 : 1.0;
    if (next == _duckFactor) return;
    _duckFactor = next;
    try {
      await _engine.setVolume(_outputVolume);
    } catch (_) {}
  }

  Future<void> toggleMute() async {
    state = state.copyWith(isMuted: !state.isMuted);
    await _engine.setVolume(_outputVolume);
    await _savePrefs();
  }

  Future<void> setBackgroundPlaybackEnabled(bool enabled) async {
    state = state.copyWith(backgroundPlaybackEnabled: enabled);
    await _savePrefs();
  }

  Future<void> handleAppLifecycle(AppLifecycleState lifecycleState) async {
    if (state.backgroundPlaybackEnabled) return;
    if (lifecycleState == AppLifecycleState.paused ||
        lifecycleState == AppLifecycleState.hidden ||
        lifecycleState == AppLifecycleState.detached) {
      if (state.isPlayingOrBuffering) {
        _pausedByLifecycle = true;
        await _engine.pause();
        if (mounted) {
          state = state.copyWith(status: QadaPlaybackStatus.paused);
        }
      }
    } else if (lifecycleState == AppLifecycleState.resumed &&
        _pausedByLifecycle) {
      _pausedByLifecycle = false;
      await _resumeActiveSource();
    }
  }

  Future<void> _handleInterruption(bool interrupted) async {
    if (interrupted) {
      if (state.isPlayingOrBuffering) {
        _pausedByInterruption = true;
        await _engine.pause();
        if (mounted) {
          state = state.copyWith(status: QadaPlaybackStatus.paused);
        }
      }
    } else if (_pausedByInterruption) {
      _pausedByInterruption = false;
      await _resumeActiveSource();
    }
  }

  Future<void> _resumeActiveSource() async {
    if (state.mode == QadaMusicMode.radio) {
      await selectStation(state.selectedStationId);
    } else if (_loadedLocalPath == state.currentLocalTrack?.filePath &&
        _loadedLocalPath != null) {
      state = state.copyWith(
          status: QadaPlaybackStatus.buffering, clearStatusMessage: true);
      await _engine.resume();
    } else {
      await _playCurrentLocalOrSkip();
    }
  }

  @override
  void dispose() {
    unawaited(_playingSub?.cancel());
    unawaited(_completedSub?.cancel());
    unawaited(_errorSub?.cancel());
    unawaited(_interruptionSub?.cancel());
    super.dispose();
  }
}
