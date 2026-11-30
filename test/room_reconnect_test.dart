import 'dart:async';

import 'package:el_shayeb_online/features/game/application/game_controller.dart';
import 'package:el_shayeb_online/shayeb_game_bridge.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef _Doc = ShayebDocSnapshot<Map<String, dynamic>>;
typedef _Query = ShayebQuerySnapshot<Map<String, dynamic>>;

void main() {
  testWidgets(
    'automatically restores the same room and hand after stream loss',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final bridge = _FakeBridge();
      final container = ProviderContainer(overrides: [
        gameBridgeProvider.overrideWithValue(bridge),
      ]);
      final controller = container.read(activeGameSessionProvider.notifier);
      ActiveGameSessionState snapshot() =>
          container.read(activeGameSessionProvider);

      await controller.joinOnlineRoom(code: 'ABC234');
      expect(snapshot().connection, RoomConnection.connecting);
      bridge.current.publish(version: 1, score: 2, rank: '7');
      await tester.pump();
      expect(snapshot().connection, RoomConnection.connected);
      expect(snapshot().ownHand.single.rank, '7');

      bridge.current.hand.addError(StateError('connection dropped'));
      await tester.pump();
      expect(snapshot().connection, RoomConnection.reconnecting);
      expect(snapshot().room?.scores['guest'], 2);
      expect(snapshot().ownHand.single.rank, '7');

      await tester.pump(const Duration(seconds: 1));
      expect(bridge.subscriptions.length, 2);
      expect(bridge.roomIds, ['room-1', 'room-1']);
      bridge.current
          .publish(version: 2, score: 3, rank: '9', includeHand: false);
      await tester.pump();
      expect(snapshot().connection, RoomConnection.reconnecting);
      expect(snapshot().publicRound?.version, 1);
      expect(snapshot().ownHand.single.rank, '7');

      bridge.current.publishHand('9', version: 2);
      await tester.pump();
      expect(snapshot().connection, RoomConnection.connected);
      expect(snapshot().room?.roomId, 'room-1');
      expect(snapshot().room?.scores['guest'], 3);
      expect(snapshot().publicRound?.version, 2);
      expect(snapshot().ownHand.single.rank, '9');

      bridge.current.room.addError(StateError('connection dropped again'));
      await tester.pump();
      controller.retryRoomConnection();
      expect(bridge.subscriptions.length, 3);
      bridge.current.publish(version: 3, score: 3, rank: '9');
      await tester.pump(const Duration(seconds: 1));
      expect(bridge.subscriptions.length, 3);
      expect(snapshot().connection, RoomConnection.connected);

      container.dispose();
      for (final streams in bridge.subscriptions) {
        unawaited(streams.close());
      }
      await tester.pump();
    },
  );
}

class _FakeBridge implements ShayebGameBridge {
  final subscriptions = <_RoomStreams>[];
  final roomIds = <String>[];

  _RoomStreams get current => subscriptions.last;

  @override
  Future<String> ensureAnonymousLogin() async => 'guest';

  @override
  Future<String> joinRoom({
    String? code,
    String? roomId,
    required String nickname,
    String avatarId = 'avatar_1',
  }) async =>
      'room-1';

  @override
  Stream<_Doc> watchRoom(String roomId) {
    roomIds.add(roomId);
    subscriptions.add(_RoomStreams());
    return current.room.stream;
  }

  @override
  Stream<_Doc> watchPublicRound(String roomId) => current.round.stream;

  @override
  Stream<_Doc> watchOwnHand(String roomId) => current.hand.stream;

  @override
  Stream<_Query> watchRoomMessages(String roomId) => current.chat.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RoomStreams {
  final room = StreamController<_Doc>();
  final round = StreamController<_Doc>();
  final hand = StreamController<_Doc>();
  final chat = StreamController<_Query>();

  void publish({
    required int version,
    required int score,
    required String rank,
    bool includeHand = true,
  }) {
    room.add(_Doc(exists: true, dataMap: {
      'status': 'playing',
      'scores': {'guest': score},
    }));
    round.add(_Doc(exists: true, dataMap: {
      'id': 'round-1',
      'version': version,
      'handCounts': {'guest': 1},
    }));
    chat.add(const _Query([]));
    if (includeHand) publishHand(rank, version: version);
  }

  void publishHand(String rank, {required int version}) =>
      hand.add(_Doc(exists: true, dataMap: {
        'roundId': 'round-1',
        'version': version,
        'cards': [
          {'rank': rank, 'suit': 'hearts'},
        ],
      }));

  Future<void> close() async {
    await Future.wait(
        [room.close(), round.close(), hand.close(), chat.close()]);
  }
}
