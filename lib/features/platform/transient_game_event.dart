import 'dart:async';

import 'package:flutter/material.dart';

import '../../theme/cafe_style.dart';

/// A temporary cue driven by authoritative game state. It never writes to chat.
class TransientGameEvent extends StatefulWidget {
  const TransientGameEvent({
    super.key,
    required this.event,
    required this.label,
    this.art = CafeArt.cards,
    this.showOnMount = false,
  });

  final Object event;
  final String? label;
  final CafeArt art;
  final bool showOnMount;

  @override
  State<TransientGameEvent> createState() => _TransientGameEventState();
}

class _TransientGameEventState extends State<TransientGameEvent> {
  Timer? _hide;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    if (widget.showOnMount) _show();
  }

  @override
  void didUpdateWidget(TransientGameEvent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.event != widget.event) _show();
  }

  void _show() {
    _hide?.cancel();
    _visible = widget.label != null;
    if (_visible) {
      _hide = Timer(const Duration(milliseconds: 1500), () {
        if (mounted) setState(() => _visible = false);
      });
    }
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 190),
        child: _visible && widget.label != null
            ? Semantics(
                key: ValueKey(widget.event),
                liveRegion: true,
                child:
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  CafeIcon(widget.art, size: 22),
                  const SizedBox(width: 6),
                  Flexible(
                      child: Text(widget.label!, textAlign: TextAlign.center)),
                ]),
              )
            : const SizedBox.shrink(),
      );
}
