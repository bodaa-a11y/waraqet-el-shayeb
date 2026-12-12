import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';

import '../../../theme/cafe_style.dart';
import '../domain/challenge_v2.dart';

typedef ChallengeV2Action = Future<ChallengeOfferV2?> Function(
  String operation,
  String revision, {
  int? slot,
  bool? approved,
});

class ChallengeV2Panel extends StatefulWidget {
  const ChallengeV2Panel({
    super.key,
    required this.offer,
    required this.loserName,
    required this.roundResult,
    required this.reducedMotion,
    required this.onAction,
  });

  final ChallengeOfferV2 offer;
  final String loserName;
  final String roundResult;
  final bool reducedMotion;
  final ChallengeV2Action onAction;

  @override
  State<ChallengeV2Panel> createState() => _ChallengeV2PanelState();
}

class _ChallengeV2PanelState extends State<ChallengeV2Panel> {
  final _shareCard = GlobalKey();
  ChallengeOfferV2? _response;
  bool _busy = false;

  ChallengeOfferV2 get _offer => _response ?? widget.offer;

  @override
  void didUpdateWidget(covariant ChallengeV2Panel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.offer, widget.offer)) _response = null;
  }

  Future<void> _act(String operation, {int? slot, bool? approved}) async {
    if (_busy) return;
    final previous = widget.offer;
    setState(() => _busy = true);
    try {
      final result = await widget.onAction(operation, _offer.revision,
          slot: slot, approved: approved);
      if (mounted && identical(previous, widget.offer)) {
        setState(() => _response = result);
      }
    } catch (_) {
      if (mounted) {
        _notice(context, 'الحركة ما تمتّش. راجع الاتصال وجرّب تاني.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareArtwork() async {
    try {
      final boundary = _shareCard.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary) return;
      final image = await boundary.toImage(pixelRatio: 2.5);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (!mounted || bytes == null) return;
        await Share.shareXFiles(
          [XFile.fromData(bytes.buffer.asUint8List(), mimeType: 'image/png')],
          fileNameOverrides: ['waraqet-el-shayeb-round-${_offer.round}.png'],
          text: 'ورقة الشايب — ${widget.roundResult}',
          sharePositionOrigin: _shareOrigin(context),
        );
      } finally {
        image.dispose();
      }
    } catch (_) {
      if (mounted) _notice(context, 'مشاركة الكارت مش متاحة دلوقتي.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final offer = _offer;
    final prompt = offer.prompt;
    final picking = offer.status == 'offered';
    final revealed = offer.status == 'revealed';
    final voting = offer.status == 'voting';
    final complete = offer.status == 'completed';
    final skipped = offer.status == 'skipped';
    final motion =
        widget.reducedMotion || MediaQuery.disableAnimationsOf(context);
    final captureSupported = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Cafe.deep,
        border: Border.all(color: Cafe.copper.withValues(alpha: .55)),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const CafeImage(CafeArt.challengeDeal, size: 70),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('حكم الجولة',
                    style: Cafe.text(21,
                        color: Cafe.paper, weight: FontWeight.w800)),
                Text(challengeLevels[offer.level] ?? '',
                    style: Cafe.text(14, color: Cafe.copper)),
              ],
            )),
          ]),
          if (picking) ...[
            Text(
              offer.mine
                  ? 'اختار كارت من التلاتة واقلب حكمك.'
                  : '${widget.loserName} بيختار كارت الحكم.',
              style: Cafe.text(14, color: Cafe.cream),
            ),
            const SizedBox(height: 12),
            Row(children: [
              for (var slot = 0; slot < 3; slot++) ...[
                if (slot != 0) const SizedBox(width: 8),
                Expanded(
                  child: Tooltip(
                    message: 'اقلب كارت الحكم ${slot + 1}',
                    child: TextButton(
                      key: ValueKey('challenge-slot-$slot'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.all(3),
                        minimumSize: const Size(48, 48),
                        foregroundColor: Cafe.copper,
                      ),
                      onPressed: offer.mine && !_busy
                          ? () => _act('choose', slot: slot)
                          : null,
                      child: Column(children: [
                        const AspectRatio(
                          aspectRatio: .67,
                          child: CafeImage(CafeArt.cardBack),
                        ),
                        Text('${slot + 1}',
                            style: Cafe.text(15,
                                color: Cafe.copper, weight: FontWeight.w800)),
                      ]),
                    ),
                  ),
                ),
              ],
            ]),
          ],
          if (prompt != null && !skipped) ...[
            const SizedBox(height: 10),
            TweenAnimationBuilder<double>(
              key: ValueKey('challenge-reveal-${offer.revision}'),
              tween: Tween(begin: motion ? 1 : 0, end: 1),
              duration:
                  motion ? Duration.zero : const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              builder: (context, fraction, child) => Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, .001)
                  ..rotateY((1 - fraction) * math.pi / 2),
                child: child,
              ),
              child: RepaintBoundary(
                key: _shareCard,
                child:
                    _ChallengeCard(prompt: prompt, result: widget.roundResult),
              ),
            ),
            if (offer.deadline != null) ...[
              const SizedBox(height: 10),
              _ChallengeClock(
                  key: ValueKey(offer.deadline), deadline: offer.deadline!),
            ],
          ],
          if (voting || complete) ...[
            const SizedBox(height: 12),
            Text(
                'اتنفّذ ${offer.votesFor}، لسه ${offer.votesAgainst} من ${offer.eligibleVoters}',
                style: Cafe.text(14, color: Cafe.cream)),
          ],
          if (skipped)
            Text('الحكم اتخطّى. القعدة مكملة.',
                style: Cafe.text(14, color: Cafe.cream)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 5,
            children: [
              if (offer.mine &&
                  revealed &&
                  prompt != null &&
                  prompt.seconds > 0 &&
                  offer.deadline == null)
                FilledButton(
                    onPressed: _busy ? null : () => _act('timer'),
                    child: Text('ابدأ ${prompt.seconds} ثانية')),
              if (offer.mine && revealed)
                FilledButton(
                    onPressed: _busy ? null : () => _act('submit'),
                    child: const Text('اطلب تصويت')),
              if (voting && !offer.mine && offer.myVote == null) ...[
                FilledButton(
                    onPressed:
                        _busy ? null : () => _act('vote', approved: true),
                    child: const Text('تم تنفيذ الحكم')),
                OutlinedButton(
                    onPressed:
                        _busy ? null : () => _act('vote', approved: false),
                    child: const Text('لسه')),
              ],
              if (voting && offer.myVote != null)
                const Chip(label: Text('صوتك اتسجّل')),
              if (offer.mine && (picking || revealed) && offer.redrawCount < 2)
                TextButton(
                    onPressed: _busy ? null : () => _act('redraw'),
                    child: const Text('بدّل الكروت')),
              if (offer.mine && (picking || revealed || voting))
                TextButton(
                    onPressed: _busy ? null : () => _act('skip'),
                    child: const Text('تخطي الحكم')),
              if (prompt != null && !skipped)
                OutlinedButton(
                    onPressed: _shareArtwork,
                    child: const Text('شارك الكارت والنتيجة')),
            ],
          ),
          if (offer.mine &&
              captureSupported &&
              (revealed || voting || complete))
            _ChallengeRecording(
                key: ValueKey('challenge-recording-${offer.revision}'),
                round: offer.round),
        ],
      ),
    );
  }
}

class _ChallengeRecording extends StatefulWidget {
  const _ChallengeRecording({super.key, required this.round});
  final int round;

  @override
  State<_ChallengeRecording> createState() => _ChallengeRecordingState();
}

class _ChallengeRecordingState extends State<_ChallengeRecording> {
  AudioRecorder? _recorder;
  XFile? _localTake;
  Timer? _limit;
  bool _recording = false;
  bool _busy = false;

  @override
  void dispose() {
    _limit?.cancel();
    final recorder = _recorder;
    if (recorder != null) unawaited(_closeRecorder(recorder));
    _replaceCapture(null);
    super.dispose();
  }

  Future<void> _deleteCapture(XFile file) async {
    try {
      await File(file.path).delete();
    } on FileSystemException {
      // The operating system may have already cleared this temporary file.
    }
  }

  void _replaceCapture(XFile? next) {
    final previous = _localTake;
    _localTake = next;
    if (previous != null) unawaited(_deleteCapture(previous));
  }

  Future<void> _closeRecorder(AudioRecorder recorder) async {
    try {
      if (await recorder.isRecording()) await recorder.cancel();
    } finally {
      await recorder.dispose();
    }
  }

  Future<void> _voice() async {
    if (_busy) return;
    final recorder = _recorder ??= AudioRecorder();
    setState(() => _busy = true);
    try {
      if (_recording) {
        _limit?.cancel();
        final path = await recorder.stop();
        if (mounted) {
          setState(() {
            _recording = false;
            if (path != null) {
              _replaceCapture(XFile(path, mimeType: 'audio/mp4'));
            }
          });
        } else if (path != null) {
          await _deleteCapture(XFile(path));
        }
      } else {
        if (!await recorder.hasPermission()) {
          if (mounted) _notice(context, 'اسمح باستخدام الميكروفون عشان تسجّل.');
          return;
        }
        final directory = await getTemporaryDirectory();
        if (!mounted) return;
        final path =
            '${directory.path}/shayeb-${DateTime.now().microsecondsSinceEpoch}.m4a';
        await recorder.start(const RecordConfig(numChannels: 1), path: path);
        if (!mounted) return;
        setState(() => _recording = true);
        _limit = Timer(const Duration(seconds: 30), () => unawaited(_voice()));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _recording = false);
        _notice(context, 'التسجيل الصوتي مش متاح دلوقتي.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _video() async {
    if (_busy || _recording) return;
    setState(() => _busy = true);
    try {
      final file = await ImagePicker().pickVideo(
        source: ImageSource.camera,
        maxDuration: const Duration(seconds: 30),
      );
      if (file == null) return;
      if (mounted) {
        setState(() => _replaceCapture(file));
      } else {
        await _deleteCapture(file);
      }
    } catch (_) {
      if (mounted) _notice(context, 'الفيديو مش متاح دلوقتي.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareTake() async {
    final file = _localTake;
    if (file == null) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('موافق تشارك التسجيل؟'),
        content: const Text(
          'التسجيل ده على جهازك. لو فيه ناس تانية ظاهرة أو صوتها مسموع، خُد موافقتهم قبل المشاركة. بعدها هتختار التطبيق والشخص اللي هتبعتله.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('موافق، افتح المشاركة')),
        ],
      ),
    );
    if (approved != true || !mounted || !identical(file, _localTake)) return;
    try {
      await Share.shareXFiles(
        [file],
        text: 'ورقة الشايب — حكم الجولة ${widget.round}',
        sharePositionOrigin: _shareOrigin(context),
      );
    } catch (_) {
      if (mounted) _notice(context, 'مشاركة التسجيل مش متاحة دلوقتي.');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(color: Cafe.muted),
          Text('تسجيل اختياري على جهازك',
              style: Cafe.text(14, color: Cafe.cream)),
          Wrap(spacing: 8, runSpacing: 5, children: [
            TextButton(
                onPressed: _busy ? null : _voice,
                child: Text(_recording ? 'وقف تسجيل الصوت' : 'سجّل فويس')),
            TextButton(
                onPressed: _busy || _recording ? null : _video,
                child: const Text('سجّل فيديو')),
            if (_localTake != null && !_recording) ...[
              OutlinedButton(
                  onPressed: _busy ? null : _shareTake,
                  child: const Text('شارك التسجيل')),
              TextButton(
                onPressed:
                    _busy ? null : () => setState(() => _replaceCapture(null)),
                child: const Text('امسح التسجيل'),
              ),
            ],
          ]),
        ],
      );
}

Rect? _shareOrigin(BuildContext context) {
  final object = context.findRenderObject();
  if (object is! RenderBox || !object.hasSize) return null;
  return object.localToGlobal(Offset.zero) & object.size;
}

void _notice(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

class _ChallengeCard extends StatelessWidget {
  const _ChallengeCard({required this.prompt, required this.result});

  final ChallengePromptV2 prompt;
  final String result;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Cafe.paper,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Cafe.copper, width: 2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const CafeImage(CafeArt.shayeb, size: 38),
              const SizedBox(width: 8),
              Expanded(
                  child: Text('ورقة الشايب',
                      style: Cafe.text(16, weight: FontWeight.w800))),
            ]),
            const SizedBox(height: 8),
            Text(prompt.categoryLabel,
                style:
                    Cafe.text(13, color: Cafe.wine, weight: FontWeight.w700)),
            Text(prompt.title, style: Cafe.text(23, weight: FontWeight.w800)),
            const SizedBox(height: 5),
            Text(prompt.description, style: Cafe.text(15)),
            const Divider(color: Cafe.line, height: 21),
            Text(result, style: Cafe.text(13, color: Cafe.muted)),
          ],
        ),
      );
}

class _ChallengeClock extends StatefulWidget {
  const _ChallengeClock({super.key, required this.deadline});
  final DateTime deadline;

  @override
  State<_ChallengeClock> createState() => _ChallengeClockState();
}

class _ChallengeClockState extends State<_ChallengeClock> {
  Timer? _timer;

  int get _remaining => math.max(
      0,
      (widget.deadline.difference(DateTime.now()).inMilliseconds / 1000)
          .ceil());

  @override
  void initState() {
    super.initState();
    if (_remaining > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (_remaining == 0) timer.cancel();
        setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
        _remaining == 0 ? 'الوقت خلص' : 'فاضل $_remaining ثانية',
        style: Cafe.text(16, color: Cafe.copper, weight: FontWeight.w800),
      );
}
