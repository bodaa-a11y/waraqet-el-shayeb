import 'package:flutter/material.dart';

import '../../../theme/cafe_style.dart';
import '../../game/application/game_controller.dart';

class RoomConnectionView extends StatelessWidget {
  const RoomConnectionView({
    super.key,
    required this.connection,
    required this.hasSnapshot,
    required this.onRetry,
    required this.onLeave,
    required this.child,
  });

  final RoomConnection connection;
  final bool hasSnapshot;
  final VoidCallback onRetry;
  final VoidCallback onLeave;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final connected = connection == RoomConnection.connected;
    final interrupted = connection == RoomConnection.reconnecting;
    final label = connected
        ? 'متصل بسيرفر اللعبة'
        : interrupted
            ? 'الاتصال اتقطع. بنحاول نرجّعك لنفس القعدة.'
            : 'بنزامن بيانات القعدة…';
    return Material(
      color: Cafe.night,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    const CafeImage(CafeArt.link, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        label,
                        style: Cafe.text(
                          12,
                          color: interrupted ? Cafe.copper : Cafe.lightMuted,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (interrupted)
                      TextButton(
                        onPressed: onRetry,
                        style: TextButton.styleFrom(
                          foregroundColor: Cafe.copper,
                        ),
                        child: const Text('حاول تاني'),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: hasSnapshot
                  ? child
                  : Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(color: Cafe.copper),
                          const SizedBox(height: 14),
                          TextButton(
                            onPressed: onLeave,
                            style: TextButton.styleFrom(
                              foregroundColor: Cafe.cream,
                            ),
                            child: const Text('ارجع للرئيسية'),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
