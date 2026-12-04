import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/music/local_music_track.dart';
import '../../../core/music/qada_music_controller.dart';
import '../../../core/music/radio_station.dart';
import '../../../theme/cafe_style.dart';
import '../../game/application/game_controller.dart';

Future<void> showQadaMusicSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            12,
            12,
            12,
            12 + MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: QadaMusicDrawer(
            isModal: true,
            onClose: () => Navigator.of(sheetContext).pop(),
          ),
        ),
      ),
    ),
  );
}

/// Single-row expandable music & Egyptian radio bar inside the game table.
class QadaMusicCompactBar extends ConsumerWidget {
  const QadaMusicCompactBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final music = ref.watch(qadaMusicProvider);
    final controller = ref.read(qadaMusicProvider.notifier);

    final isBuffering = music.status == QadaPlaybackStatus.buffering;
    final hasError = music.status == QadaPlaybackStatus.error;
    final statusLabel = isBuffering
        ? 'جاري التحميل...'
        : hasError
            ? 'البث متعذر'
            : music.status == QadaPlaybackStatus.playing
                ? (music.mode == QadaMusicMode.radio
                    ? 'راديو القعدة - لايف'
                    : 'من جهازك')
                : 'راديو القعدة';

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        key: const Key('qada_music_compact_bar'),
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Cafe.panel,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: hasError
                ? const Color(0xFFD98A6C)
                : Cafe.copper.withValues(alpha: 0.42),
          ),
        ),
        child: Row(
          children: [
            InkWell(
              onTap: controller.toggleExpanded,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: CafeImage(
                  music.mode == QadaMusicMode.radio
                      ? CafeArt.radio
                      : CafeArt.musicNote,
                  size: 24,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                onTap: controller.toggleExpanded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      music.displayTitleAr,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Cafe.text(
                        12,
                        color: Cafe.cream,
                        weight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),
                    Row(
                      children: [
                        if (isBuffering)
                          const Padding(
                            padding: EdgeInsets.only(left: 5),
                            child: SizedBox(
                              width: 10,
                              height: 10,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.6,
                                color: Cafe.copper,
                              ),
                            ),
                          ),
                        Flexible(
                          child: Text(
                            statusLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Cafe.text(
                              10,
                              color: hasError
                                  ? const Color(0xFFF3B391)
                                  : Cafe.copper,
                              weight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            _CompactSvgButton(
              key: const Key('qada_music_play_pause_btn'),
              tooltip: music.isPlayingOrBuffering ? 'إيقاف مؤقت' : 'تشغيل',
              art: music.isPlayingOrBuffering
                  ? CafeArt.pauseMusic
                  : CafeArt.playMusic,
              onTap: controller.togglePlayPause,
            ),
            _CompactSvgButton(
              key: const Key('qada_music_next_btn'),
              tooltip: 'التالي',
              art: CafeArt.skipNext,
              onTap: controller.nextTrack,
            ),
            _CompactSvgButton(
              key: const Key('qada_music_mute_btn'),
              tooltip: music.isMuted ? 'إلغاء الكتم' : 'كتم الموسيقى',
              art: music.isMuted ? CafeArt.volumeMute : CafeArt.sound,
              onTap: controller.toggleMute,
            ),
            _CompactSvgButton(
              key: const Key('qada_music_expand_btn'),
              tooltip: music.isExpanded ? 'تصغير المشغّل' : 'فتح راديو القعدة',
              art: CafeArt.expand,
              onTap: controller.toggleExpanded,
            ),
          ],
        ),
      ),
    );
  }
}

/// Expandable «راديو القعدة» and private local phone music player drawer.
class QadaMusicDrawer extends ConsumerWidget {
  const QadaMusicDrawer({
    super.key,
    required this.onClose,
    this.isModal = false,
  });

  final VoidCallback onClose;
  final bool isModal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final music = ref.watch(qadaMusicProvider);
    final controller = ref.read(qadaMusicProvider.notifier);
    final profile = ref.watch(playerProfileProvider);
    final profileNotifier = ref.read(playerProfileProvider.notifier);

    final screenH = MediaQuery.sizeOf(context).height;
    final maxH = isModal
        ? (screenH * 0.78).clamp(360.0, 560.0)
        : (screenH * 0.44).clamp(270.0, 390.0);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH, maxWidth: 520),
        child: Material(
          key: const Key('qada_music_drawer'),
          color: Cafe.night,
          elevation: 4,
          shadowColor: Cafe.night.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Cafe.copper.withValues(alpha: 0.55)),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Cafe.deep, Cafe.night],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          const CafeImage(CafeArt.radio, size: 22),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'راديو القعدة والمزيكا',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Cafe.text(
                                14,
                                color: Cafe.cream,
                                weight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            key: const Key('qada_music_close_btn'),
                            onTap: onClose,
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              width: 32,
                              height: 32,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: Cafe.panel,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: Cafe.copper.withValues(alpha: 0.35),
                                ),
                              ),
                              child: const _VectorCross(
                                color: Cafe.cream,
                                size: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _ModePill(
                              key: const Key('qada_tab_radio'),
                              label: 'الراديو المصري',
                              selected: music.mode == QadaMusicMode.radio,
                              onTap: () =>
                                  controller.switchMode(QadaMusicMode.radio),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _ModePill(
                              key: const Key('qada_tab_local'),
                              label: 'أغاني الموبايل',
                              selected: music.mode == QadaMusicMode.local,
                              onTap: () =>
                                  controller.switchMode(QadaMusicMode.local),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (music.statusMessage != null)
                  Container(
                    margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Cafe.wine,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Cafe.copper.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            music.statusMessage!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Cafe.text(
                              11.5,
                              color: Cafe.cream,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (music.status == QadaPlaybackStatus.error)
                          TextButton(
                            onPressed: controller.togglePlayPause,
                            style: TextButton.styleFrom(
                              foregroundColor: Cafe.copper,
                              minimumSize: const Size(54, 28),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            child: const Text('جرّب تاني'),
                          ),
                      ],
                    ),
                  ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (music.mode == QadaMusicMode.radio)
                          _RadioStationsSection(
                            stations: music.stations,
                            selectedId: music.selectedStationId,
                            status: music.status,
                            onSelect: controller.selectStation,
                            onRemoveCustom: controller.removeCustomStation,
                            onAddCustom: () =>
                                _openAddStationDialog(context, controller),
                          )
                        else
                          _LocalMusicSection(
                            tracks: music.localTracks,
                            currentIndex: music.currentLocalTrackIndex,
                            status: music.status,
                            shuffleEnabled: music.shuffleEnabled,
                            repeatMode: music.repeatMode,
                            onPickFiles: controller.pickLocalAudioFiles,
                            onPlayTrack: controller.playLocalTrack,
                            onRemoveTrack: controller.removeLocalTrack,
                            onPrev: controller.previousTrack,
                            onPlayPause: controller.togglePlayPause,
                            onNext: controller.nextTrack,
                            onToggleShuffle: controller.toggleShuffle,
                            onCycleRepeat: controller.cycleRepeatMode,
                          ),
                        const SizedBox(height: 10),
                        _VolumeAndAudioFooter(
                          musicVolume: music.volume,
                          musicMuted: music.isMuted,
                          sfxVolume: profile.soundVolume,
                          sfxEnabled: profile.soundEnabled,
                          backgroundEnabled: music.backgroundPlaybackEnabled,
                          onMusicVolumeChanged: controller.setVolume,
                          onSfxVolumeChanged: (v) => profileNotifier
                              .updateProfile(soundVolume: v, soundEnabled: v > 0.001),
                          onBackgroundChanged:
                              controller.setBackgroundPlaybackEnabled,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openAddStationDialog(
    BuildContext context,
    QadaMusicController controller,
  ) async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    final freqCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: Cafe.panel,
          title: Text(
            'أضف محطة راديو (HTTPS)',
            style: Cafe.text(16, color: Cafe.cream, weight: FontWeight.w800),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                style: Cafe.text(13, color: Cafe.cream),
                decoration: const InputDecoration(
                  labelText: 'اسم المحطة',
                  hintText: 'مثال: إذاعة الأغاني',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: urlCtrl,
                textDirection: TextDirection.ltr,
                style: Cafe.text(13, color: Cafe.cream),
                decoration: const InputDecoration(
                  labelText: 'رابط البث المباشر',
                  hintText: 'https://...',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: freqCtrl,
                textDirection: TextDirection.ltr,
                style: Cafe.text(13, color: Cafe.cream),
                decoration: const InputDecoration(
                  labelText: 'التردد (اختياري)',
                  hintText: '105.8 FM',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final ok = await controller.addCustomStation(
                  nameAr: nameCtrl.text,
                  url: urlCtrl.text,
                  frequency: freqCtrl.text,
                );
                if (dialogContext.mounted && ok) {
                  Navigator.pop(dialogContext);
                }
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    urlCtrl.dispose();
    freqCtrl.dispose();
  }
}

class _RadioStationsSection extends StatelessWidget {
  const _RadioStationsSection({
    required this.stations,
    required this.selectedId,
    required this.status,
    required this.onSelect,
    required this.onRemoveCustom,
    required this.onAddCustom,
  });

  final List<RadioStation> stations;
  final String selectedId;
  final QadaPlaybackStatus status;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onRemoveCustom;
  final VoidCallback onAddCustom;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final station in stations)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InkWell(
              key: Key('qada_station_${station.id}'),
              onTap: () => onSelect(station.id),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: station.id == selectedId
                      ? Cafe.wine.withValues(alpha: 0.72)
                      : Cafe.panel,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: station.id == selectedId
                        ? Cafe.copper
                        : Cafe.copper.withValues(alpha: 0.24),
                  ),
                ),
                child: Row(
                  children: [
                    CafeImage(
                      station.id == selectedId &&
                              status == QadaPlaybackStatus.playing
                          ? CafeArt.pauseMusic
                          : CafeArt.radio,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  station.nameAr,
                                  style: Cafe.text(
                                    13,
                                    color: Cafe.cream,
                                    weight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (station.frequency != null) ...[
                                const SizedBox(width: 6),
                                Text(
                                  station.frequency!,
                                  textDirection: TextDirection.ltr,
                                  style: Cafe.text(
                                    10.5,
                                    color: Cafe.copper,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          Text(
                            station.subtitleAr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Cafe.text(11, color: Cafe.lightMuted),
                          ),
                        ],
                      ),
                    ),
                    if (station.id == selectedId)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Cafe.copper.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          status == QadaPlaybackStatus.buffering
                              ? 'تحميل...'
                              : status == QadaPlaybackStatus.playing
                                  ? 'شغالة'
                                  : 'مختارة',
                          style: Cafe.text(
                            10,
                            color: Cafe.copper,
                            weight: FontWeight.w800,
                          ),
                        ),
                      ),
                    if (station.isCustom)
                      IconButton(
                        tooltip: 'حذف المحطة',
                        onPressed: () => onRemoveCustom(station.id),
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: Cafe.lightMuted,
                          size: 18,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            key: const Key('qada_add_station_btn'),
            onPressed: onAddCustom,
            style: TextButton.styleFrom(foregroundColor: Cafe.copper),
            child: const Text('+ إضافة محطة بث مباشر (HTTPS)'),
          ),
        ),
      ],
    );
  }
}

class _LocalMusicSection extends StatelessWidget {
  const _LocalMusicSection({
    required this.tracks,
    required this.currentIndex,
    required this.status,
    required this.shuffleEnabled,
    required this.repeatMode,
    required this.onPickFiles,
    required this.onPlayTrack,
    required this.onRemoveTrack,
    required this.onPrev,
    required this.onPlayPause,
    required this.onNext,
    required this.onToggleShuffle,
    required this.onCycleRepeat,
  });

  final List<LocalMusicTrack> tracks;
  final int currentIndex;
  final QadaPlaybackStatus status;
  final bool shuffleEnabled;
  final QadaRepeatMode repeatMode;
  final VoidCallback onPickFiles;
  final ValueChanged<int> onPlayTrack;
  final ValueChanged<String> onRemoveTrack;
  final VoidCallback onPrev;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;
  final VoidCallback onToggleShuffle;
  final VoidCallback onCycleRepeat;

  @override
  Widget build(BuildContext context) {
    final repeatLabel = switch (repeatMode) {
      QadaRepeatMode.off => 'بدون تكرار',
      QadaRepeatMode.all => 'تكرار القائمة',
      QadaRepeatMode.one => 'تكرار الأغنية',
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Cafe.panel,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Cafe.copper.withValues(alpha: 0.25)),
          ),
          child: Row(
            children: [
              const CafeImage(CafeArt.musicNote, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'أغانيك بتشتغل من جهازك فقط ومبتترفعش لأي سيرفر.',
                  style: Cafe.text(11, color: Cafe.lightMuted),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: FilledButton(
                key: const Key('qada_pick_local_btn'),
                onPressed: onPickFiles,
                style: FilledButton.styleFrom(
                  backgroundColor: Cafe.wine,
                  foregroundColor: Cafe.cream,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('اختيار أغاني من الموبايل (MP3 / M4A / WAV)'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: Cafe.panel,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _CompactSvgButton(
                key: const Key('qada_local_prev_btn'),
                tooltip: 'السابق',
                art: CafeArt.skipPrev,
                onTap: onPrev,
              ),
              _CompactSvgButton(
                key: const Key('qada_local_play_btn'),
                tooltip: status == QadaPlaybackStatus.playing
                    ? 'إيقاف مؤقت'
                    : 'تشغيل',
                art: status == QadaPlaybackStatus.playing
                    ? CafeArt.pauseMusic
                    : CafeArt.playMusic,
                onTap: onPlayPause,
              ),
              _CompactSvgButton(
                key: const Key('qada_local_next_btn'),
                tooltip: 'التالي',
                art: CafeArt.skipNext,
                onTap: onNext,
              ),
              InkWell(
                key: const Key('qada_shuffle_btn'),
                onTap: onToggleShuffle,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: shuffleEnabled ? Cafe.wine : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const CafeImage(CafeArt.shuffleMusic, size: 20),
                ),
              ),
              InkWell(
                key: const Key('qada_repeat_btn'),
                onTap: onCycleRepeat,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: repeatMode != QadaRepeatMode.off
                        ? Cafe.wine
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CafeImage(CafeArt.repeatMusic, size: 18),
                      const SizedBox(width: 4),
                      Text(
                        repeatLabel,
                        style: Cafe.text(10, color: Cafe.copper),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (tracks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              'القائمة فاضية دلوقتي. اختار أغاني من موبايلك واسمعها لوحدك أثناء اللعب.',
              textAlign: TextAlign.center,
              style: Cafe.text(12, color: Cafe.lightMuted),
            ),
          )
        else
          for (var i = 0; i < tracks.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Material(
                key: Key('qada_local_track_${tracks[i].id}'),
                color: i == currentIndex
                    ? Cafe.wine.withValues(alpha: 0.72)
                    : Cafe.panel,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: i == currentIndex
                        ? Cafe.copper
                        : Cafe.copper.withValues(alpha: 0.2),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  onTap: () => onPlayTrack(i),
                  leading: CafeImage(
                    i == currentIndex && status == QadaPlaybackStatus.playing
                        ? CafeArt.pauseMusic
                        : CafeArt.musicNote,
                    size: 20,
                  ),
                  title: Text(
                    tracks[i].title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Cafe.text(
                      12.5,
                      color: tracks[i].isAccessible
                          ? Cafe.cream
                          : Cafe.lightMuted,
                      weight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    tracks[i].isAccessible
                        ? tracks[i].extension.toUpperCase()
                        : 'الملف مش متاح على الجهاز',
                    style: Cafe.text(
                      10,
                      color: tracks[i].isAccessible
                          ? Cafe.copper
                          : const Color(0xFFF3B391),
                    ),
                  ),
                  trailing: IconButton(
                    tooltip: 'إزالة من القائمة',
                    onPressed: () => onRemoveTrack(tracks[i].id),
                    icon: const _VectorCross(
                      color: Cafe.lightMuted,
                      size: 12,
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _VolumeAndAudioFooter extends StatelessWidget {
  const _VolumeAndAudioFooter({
    required this.musicVolume,
    required this.musicMuted,
    required this.sfxVolume,
    required this.sfxEnabled,
    required this.backgroundEnabled,
    required this.onMusicVolumeChanged,
    required this.onSfxVolumeChanged,
    required this.onBackgroundChanged,
  });

  final double musicVolume;
  final bool musicMuted;
  final double sfxVolume;
  final bool sfxEnabled;
  final bool backgroundEnabled;
  final ValueChanged<double> onMusicVolumeChanged;
  final ValueChanged<double> onSfxVolumeChanged;
  final ValueChanged<bool> onBackgroundChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Cafe.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Cafe.copper.withValues(alpha: 0.25)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            Row(
              children: [
                Text(
                  'صوت الموسيقى',
                  style: Cafe.text(
                    11.5,
                    color: Cafe.cream,
                    weight: FontWeight.w700,
                  ),
                ),
                Expanded(
                  child: Slider(
                    key: const Key('qada_music_volume_slider'),
                    value: musicMuted ? 0.0 : musicVolume.clamp(0.0, 1.0),
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    activeColor: Cafe.copper,
                    inactiveColor: Cafe.deep,
                    onChanged: onMusicVolumeChanged,
                  ),
                ),
                Text(
                  '${((musicMuted ? 0.0 : musicVolume) * 100).round()}%',
                  textDirection: TextDirection.ltr,
                  style:
                      Cafe.text(11, color: Cafe.copper, weight: FontWeight.w700),
                ),
              ],
            ),
            Row(
              children: [
                Text(
                  'صوت المؤثرات',
                  style: Cafe.text(
                    11.5,
                    color: Cafe.cream,
                    weight: FontWeight.w700,
                  ),
                ),
                Expanded(
                  child: Slider(
                    key: const Key('qada_sfx_volume_slider'),
                    value: sfxEnabled ? sfxVolume.clamp(0.0, 1.0) : 0.0,
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    activeColor: Cafe.wine,
                    inactiveColor: Cafe.deep,
                    onChanged: onSfxVolumeChanged,
                  ),
                ),
                Text(
                  '${((sfxEnabled ? sfxVolume : 0.0) * 100).round()}%',
                  textDirection: TextDirection.ltr,
                  style: Cafe.text(
                    11,
                    color: Cafe.lightMuted,
                    weight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            SwitchListTile.adaptive(
              key: const Key('qada_bg_playback_switch'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                'التشغيل في الخلفية',
                style: Cafe.text(12, color: Cafe.cream, weight: FontWeight.w700),
              ),
              subtitle: Text(
                'كمّل سماع الراديو أو أغانيك لما التطبيق يروح للخلفية',
                style: Cafe.text(10.5, color: Cafe.lightMuted),
              ),
              value: backgroundEnabled,
              activeThumbColor: Cafe.copper,
              onChanged: onBackgroundChanged,
            ),
          ],
        ),
      ),
    );
  }
}

class _ModePill extends StatelessWidget {
  const _ModePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? Cafe.copper : Cafe.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? Cafe.cream : Cafe.copper.withValues(alpha: 0.3),
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Cafe.text(
            11,
            color: selected ? Cafe.night : Cafe.cream,
            weight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _CompactSvgButton extends StatelessWidget {
  const _CompactSvgButton({
    super.key,
    required this.tooltip,
    required this.art,
    required this.onTap,
  });

  final String tooltip;
  final CafeArt art;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      constraints: const BoxConstraints.tightFor(width: 34, height: 34),
      padding: EdgeInsets.zero,
      icon: CafeImage(art, size: 20),
    );
  }
}

class _VectorCross extends StatelessWidget {
  const _VectorCross({required this.color, this.size = 12});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _VectorCrossPainter(color),
    );
  }
}

class _VectorCrossPainter extends CustomPainter {
  const _VectorCrossPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset.zero, Offset(size.width, size.height), paint);
    canvas.drawLine(Offset(size.width, 0), Offset(0, size.height), paint);
  }

  @override
  bool shouldRepaint(_VectorCrossPainter oldDelegate) =>
      oldDelegate.color != color;
}
