import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shayeb_game_bridge.dart';
import '../../theme/cafe_style.dart';
import 'game_platform.dart';

class PublicGameRooms extends StatefulWidget {
  const PublicGameRooms({
    super.key,
    required this.bridge,
    required this.game,
    required this.onJoin,
    required this.onBack,
    this.onCreate,
  });

  final ShayebGameBridge Function() bridge;
  final GameKind game;
  final Future<bool> Function(String) onJoin;
  final VoidCallback onBack;
  final VoidCallback? onCreate;

  @override
  State<PublicGameRooms> createState() => _PublicGameRoomsState();
}

class _PublicGameRoomsState extends State<PublicGameRooms>
    with WidgetsBindingObserver {
  late final _bridge = widget.bridge();
  RealtimeChannel? _channel;
  Timer? _reloadTimer;
  Timer? _expiryTimer;
  List<Map<String, dynamic>>? _rooms;
  bool _failed = false;
  bool _loading = false;
  bool _changedWhileLoading = false;
  String? _joining;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_connect());
  }

  Future<void> _connect() async {
    try {
      await _bridge.ensureAnonymousLogin();
      if (!mounted) return;
      final client = _bridge.client;
      _channel ??= client
          .channel('open-rooms:${widget.game.name}')
          .onPostgresChanges(
            schema: 'public',
            table: 'open_game_rooms',
            event: PostgresChangeEvent.all,
            callback: (change) {
              final game = change.newRecord['game_type'];
              if (game == null || game == widget.game.name) _scheduleReload();
            },
          )
          .subscribe((status, _) {
        if (!mounted) return;
        if (status == RealtimeSubscribeStatus.subscribed) _scheduleReload();
        if (status == RealtimeSubscribeStatus.channelError ||
            status == RealtimeSubscribeStatus.timedOut ||
            status == RealtimeSubscribeStatus.closed) {
          setState(() => _failed = true);
        }
      });
      await _reload();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _retry() async {
    final channel = _channel;
    _channel = null;
    if (channel != null) await _bridge.client.removeChannel(channel);
    if (mounted) await _connect();
  }

  void _scheduleReload() {
    if (!mounted) return;
    _reloadTimer?.cancel();
    _reloadTimer = Timer(const Duration(milliseconds: 180), _reload);
  }

  Future<void> _reload() async {
    if (_loading) {
      _changedWhileLoading = true;
      return;
    }
    _loading = true;
    try {
      final rows = await _bridge.client
          .from('open_game_rooms')
          .select('id,title,host_nickname,player_count,max_players,expires_at')
          .eq('game_type', widget.game.name)
          .eq('listed', true)
          .order('expires_at', ascending: false)
          .limit(50)
          .timeout(const Duration(seconds: 10));
      if (!mounted) return;
      setState(() {
        _rooms = rows;
        _failed = false;
      });
      _dropExpired();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      _loading = false;
      if (_changedWhileLoading) {
        _changedWhileLoading = false;
        _scheduleReload();
      }
    }
  }

  void _dropExpired() {
    _expiryTimer?.cancel();
    final now = DateTime.now();
    final rooms = _rooms;
    if (rooms == null || !mounted) return;
    final active = rooms
        .where(
            (room) => DateTime.parse(room['expires_at'] as String).isAfter(now))
        .toList();
    if (active.length != rooms.length) setState(() => _rooms = active);
    if (active.isEmpty) return;
    final nearest = DateTime.parse(active.last['expires_at'] as String);
    _expiryTimer = Timer(nearest.difference(now), _dropExpired);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _dropExpired();
      _scheduleReload();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reloadTimer?.cancel();
    _expiryTimer?.cancel();
    final channel = _channel;
    if (channel != null) {
      unawaited(_bridge.client.removeChannel(channel));
    }
    super.dispose();
  }

  Future<void> _join(String id) async {
    setState(() => _joining = id);
    var joined = false;
    try {
      joined = await widget.onJoin(id);
    } catch (_) {
      // An admission race can close or fill a room before this tap reaches it.
    }
    if (!mounted) return;
    setState(() => _joining = null);
    if (!joined) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر دخول القعدة. جرّب قعدة تانية.')),
      );
      _scheduleReload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final rooms = _rooms;
    return Scaffold(
      appBar: AppBar(
        leading:
            ArtAction(label: 'رجوع', art: CafeArt.back, onTap: widget.onBack),
        title: Text('قعدات مفتوحة · ${widget.game.title}'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            children: [
              if (_failed)
                TextButton(
                  onPressed: _retry,
                  child: const Text('تعذّر تحديث القعدات · جرّب تاني'),
                ),
              if (rooms == null && !_failed)
                const Expanded(
                    child: Center(child: CircularProgressIndicator())),
              if (rooms != null && rooms.isEmpty && !_failed)
                Expanded(
                    child: Center(
                        child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CafeImage(CafeArt.rooms, size: 64),
                    const Text('لا توجد غرف مفتوحة دلوقتي'),
                    if (widget.onCreate != null)
                      FilledButton(
                          onPressed: widget.onCreate,
                          child: const Text('اعمل قعدة مفتوحة')),
                  ],
                ))),
              if (rooms != null && rooms.isNotEmpty)
                Expanded(
                    child: ListView.builder(
                  padding: const EdgeInsets.all(14),
                  itemCount: rooms.length,
                  itemBuilder: (context, index) {
                    final room = rooms[index];
                    final id = room['id'] as String;
                    return Card(
                        child: ListTile(
                      leading: CafeImage(
                        widget.game == GameKind.basra
                            ? CafeArt.basra
                            : CafeArt.shayeb,
                        size: 38,
                      ),
                      title: Text(room['title'] as String),
                      subtitle: Text(
                        '${room['host_nickname']} · ${room['player_count']}/${room['max_players']} · ${widget.game.title}',
                      ),
                      trailing: FilledButton(
                        onPressed: _joining == null ? () => _join(id) : null,
                        child: Text(_joining == id ? 'جاري الدخول' : 'ادخل'),
                      ),
                    ));
                  },
                )),
            ],
          ),
        ),
      ),
    );
  }
}
