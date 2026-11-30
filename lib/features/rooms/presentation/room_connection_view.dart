import 'package:flutter/material.dart';

import '../../../theme/shayeb_theme.dart';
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
      color: ShayebColors.deepTableGreen,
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
                    Icon(connected ? Icons.wifi : Icons.wifi_off,
                        size: 17, color: ShayebColors.softGold),
                    const SizedBox(width: 8),
                    Expanded(
                        child:
                            Text(label, style: const TextStyle(fontSize: 12))),
                    if (interrupted)
                      TextButton(
                          onPressed: onRetry, child: const Text('حاول تاني')),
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
                          const CircularProgressIndicator(),
                          const SizedBox(height: 14),
                          TextButton(
                              onPressed: onLeave,
                              child: const Text('ارجع للرئيسية')),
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
