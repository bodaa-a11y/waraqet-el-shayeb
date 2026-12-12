import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shayeb_game_bridge.dart';

enum GameKind {
  shayeb('ورقة الشايب', 'نزّل أزواجك وسيب الشايب لغيرك.', '٢–٦ لاعبين', true),
  basra('الباصرة', 'اقرأ الأرض واختار الالتقاط اللي يحسم الدور.',
      '٢ أو ٤ لاعبين', true),
  estimation(
      'إستيميشن', 'زايد على عدد اللمّات وخطّط لكل دور.', 'قريبًا', false),
  crazyEights(
      'كريزي إيتس', 'غيّر النوع وخلّص ورقك قبل القعدة.', 'قريبًا', false);

  const GameKind(this.title, this.description, this.subtitle, this.available);
  final String title;
  final String description;
  final String subtitle;
  final bool available;
}

/// A room transport shares the legacy identity, but isolates game subscriptions.
class GameRoomGateway {
  GameRoomGateway(this.bridge, {required this.game, required this.roomTable});
  final ShayebGameBridge bridge;
  final GameKind game;
  final String roomTable;

  Future<Map<String, dynamic>> request(
      String op, Map<String, Object?> fields) async {
    await bridge.ensureAnonymousLogin();
    final result = await bridge.client.functions.invoke(game.name,
        body: {'op': op, ...fields}).timeout(const Duration(seconds: 10));
    return Map<String, dynamic>.from(result.data as Map);
  }

  RealtimeChannel watch(String roomId,
          {required void Function() changed,
          required void Function() offline}) =>
      bridge.client
          .channel('${game.name}:$roomId')
          .onPostgresChanges(
            event: PostgresChangeEvent.update,
            schema: 'public',
            table: roomTable,
            filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq, column: 'id', value: roomId),
            callback: (_) => changed(),
          )
          .subscribe((status, _) {
        if (status == RealtimeSubscribeStatus.subscribed) changed();
        if (status == RealtimeSubscribeStatus.closed ||
            status == RealtimeSubscribeStatus.timedOut ||
            status == RealtimeSubscribeStatus.channelError) {
          offline();
        }
      });

  Future<void> unwatch(RealtimeChannel channel) async {
    await bridge.client.removeChannel(channel);
  }

  static String actionId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
    return [
      hex.substring(0, 8),
      hex.substring(8, 12),
      hex.substring(12, 16),
      hex.substring(16, 20),
      hex.substring(20)
    ].join('-');
  }
}
