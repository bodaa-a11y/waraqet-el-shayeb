import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/cafe_style.dart';
import 'voice_controller.dart';

/// Compact mic control using the existing cafe palette. Tap toggles the mic;
/// in push-to-talk mode hold to talk. Long-press the mode chip to switch.
class VoiceMicButton extends ConsumerWidget {
  const VoiceMicButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(voiceProvider);
    final c = ref.read(voiceProvider.notifier);
    final usable = v.status == VoiceStatus.connected;
    final on = v.micOn;
    return GestureDetector(
      onTap: usable && !v.pushToTalk ? c.toggleMic : null,
      onLongPress: usable ? () => c.setPushToTalk(!v.pushToTalk) : null,
      onTapDown: usable && v.pushToTalk ? (_) => c.pttDown() : null,
      onTapUp: usable && v.pushToTalk ? (_) => c.pttUp() : null,
      onTapCancel: usable && v.pushToTalk ? c.pttUp : null,
      child: Opacity(
        opacity: usable ? 1 : 0.45,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? Cafe.copper : Cafe.cream,
            border: Border.all(color: Cafe.copper, width: 2),
          ),
          child: CafeIcon(
            on ? CafeArt.microphone : CafeArt.microphoneOff,
            state: on ? CafeIconState.active : CafeIconState.muted,
            semanticLabel: v.pushToTalk
                ? 'اضغط للكلام'
                : on
                    ? 'الميكروفون مفتوح'
                    : 'الميكروفون مكتوم',
          ),
        ),
      ),
    );
  }
}

/// Wrap a player avatar to get a speaking ring.
class SpeakingRing extends ConsumerWidget {
  const SpeakingRing({super.key, required this.userId, required this.child});
  final String userId;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(voiceProvider);
    final speaking = ref.read(voiceProvider.notifier).isSpeaking(userId);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: speaking ? Cafe.copper : Colors.transparent,
          width: 3,
        ),
      ),
      child: child,
    );
  }
}

/// Explicitly joins the existing live voice channel with the microphone muted.
class RoomVoicePanel extends ConsumerStatefulWidget {
  const RoomVoicePanel({super.key, required this.roomId});

  final String roomId;

  @override
  ConsumerState<RoomVoicePanel> createState() => _RoomVoicePanelState();
}

class _RoomVoicePanelState extends ConsumerState<RoomVoicePanel> {
  late final _voice = ref.read(voiceProvider.notifier);
  bool _joined = false;

  @override
  void dispose() {
    if (_joined) unawaited(_voice.leave());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final voice = ref.watch(voiceProvider);
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (voice.status == VoiceStatus.connected && _joined)
          const VoiceMicButton()
        else
          TextButton.icon(
            onPressed: _joined &&
                    (voice.status == VoiceStatus.connecting ||
                        voice.status == VoiceStatus.reconnecting)
                ? null
                : () {
                    setState(() => _joined = true);
                    unawaited(_voice.join(widget.roomId));
                  },
            icon: const CafeImage(CafeArt.microphone, size: 24),
            label: Text(_joined && voice.status == VoiceStatus.unavailable
                ? 'جرّب الصوت تاني'
                : 'ادخل الصوت'),
          ),
        if (_joined && voice.status == VoiceStatus.connected)
          TextButton(
            onPressed: () {
              setState(() => _joined = false);
              unawaited(_voice.leave());
            },
            child: const Text('اقفل الصوت'),
          ),
        if (_joined && voice.message != null) Text(voice.message!),
      ],
    );
  }
}
