import '../../platform/transient_game_event.dart';
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/voice/voice_controls.dart';
import '../../../theme/cafe_style.dart';
import '../../challenges/domain/challenge_model.dart';
import '../../platform/public_game_rooms.dart';
import 'basra_chat.dart';
import '../../cards/presentation/cafe_card_face.dart';
import '../../game/application/game_controller.dart';
import '../../game/domain/bot_behavior.dart';
import '../../music/presentation/qada_music_player.dart';
import '../../platform/game_platform.dart';
import '../domain/basra_bot.dart';
import '../domain/basra_rules.dart';

part 'basra_tutorial.dart';

class BasraScreen extends ConsumerStatefulWidget {
  const BasraScreen({super.key, required this.onBack});
  final VoidCallback onBack;
  @override
  ConsumerState<BasraScreen> createState() => _BasraScreenState();
}

class _BasraScreenState extends ConsumerState<BasraScreen>
    with WidgetsBindingObserver {
  static const _savedRoomKey = 'basra_last_room';
  final _random = Random();
  final _invite = TextEditingController();
  final _title = TextEditingController();
  final _selected = <int>{};
  BasraTable? _local;
  Map<String, dynamic>? _room;
  GameRoomGateway? _gateway;
  RealtimeChannel? _channel;
  Timer? _poll;
  Timer? _botTimer;
  bool _busy = false;
  bool _refreshing = false;
  bool _refreshPending = false;
  bool _realtimeDown = false;
  bool _offline = false;
  bool _showTutorial = false;
  bool _botMoving = false;
  String? _savedRoom;
  String? _error;
  int _seats = 2;
  int _target = 101;
  int? _played;
  String _visibility = 'private';
  String _mode = 'disabled';
  Map<String, dynamic>? _localChallenge;
  BasraScoring _scoring = BasraScoring.traditional;
  BotDifficulty _difficulty = BotDifficulty.medium;
  String get _challengeMode => (_room?['challengeMode'] as String?) ?? _mode;

  Map<String, dynamic>? get _table {
    if (_local case final table?) return table.snapshot(0);
    final raw = _room?['table'];
    return raw is Map ? Map<String, dynamic>.from(raw) : null;
  }

  List<String> get _names {
    if (_room case final room?) return List<String>.from(room['names'] as List);
    return [
      ref.read(playerProfileProvider).nickname,
      for (var i = 1; i < _seats; i++) BotPersonality.values[i - 1].name
    ];
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadRoom());
  }

  Future<void> _loadRoom() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted && _room == null) {
      setState(() => _savedRoom = prefs.getString(_savedRoomKey));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _botTimer?.cancel();
    final channel = _channel;
    if (channel != null) unawaited(_gateway!.unwatch(channel));
    _invite.dispose();
    _title.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _room != null) {
      unawaited(_refresh());
    }
  }

  void _resetSelection() {
    _played = null;
    _selected.clear();
  }

  void _startLocal() {
    final table = BasraTable(seats: _seats, scoring: _scoring, target: _target);
    table.start(List.generate(52, (i) => i)..shuffle(_random));
    setState(() {
      _local = table;
      _localChallenge = null;
      _error = null;
      _resetSelection();
    });
    _queueBot();
  }

  void _queueBot() {
    _botTimer?.cancel();
    final table = _local;
    if (table == null || table.turn == 0 || table.points != null) return;
    final seat = table.turn;
    final bot = BasraBot(_difficulty, BotPersonality.values[seat - 1]);
    _botTimer = Timer(bot.think(_random), () {
      if (!mounted || _local != table || table.turn != seat) return;
      final move = bot.choose(
          hand: List.of(table.hands[seat]),
          floor: List.of(table.floor),
          seen: Set.of(table.seen),
          random: _random);
      setState(() => _botMoving = true);
      _botTimer = Timer(const Duration(milliseconds: 410), () {
        if (!mounted || _local != table || table.turn != seat) return;
        setState(() {
          table.play(seat, move.card, move.capture);
          _assignLocalChallenge(table);
          _botMoving = false;
        });
        _queueBot();
      });
    });
  }

  Future<void> _online(String op, Map<String, Object?> data) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final gateway = _gateway ??= GameRoomGateway(ref.read(gameBridgeProvider),
          game: GameKind.basra, roomTable: 'basra_rooms');
      final result = await gateway.request(op, data);
      if (!mounted) return;
      if (_room == null) {
        _applyRoom(result);
        final id = result['id'] as String;
        _savedRoom = id;
        _channel = gateway.watch(id, changed: () {
          _realtimeDown = false;
          unawaited(_refresh());
        }, offline: () {
          _realtimeDown = true;
          if (mounted) setState(() => _offline = true);
        });
        _poll = Timer.periodic(const Duration(seconds: 6), (_) {
          if (_realtimeDown || _offline) unawaited(_refresh());
        });
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_savedRoomKey, id);
      } else {
        _applyRoom(result);
      }
    } on FunctionException catch (error) {
      if (!mounted) return;
      final details = error.details;
      final message = details is Map ? details['error'] : null;
      setState(() => _error = error.status == 404 && op == 'create'
          ? 'خدمة الباصرة الأونلاين مش متاحة على السيرفر ده'
          : message is String
              ? message
              : 'القعدة الأونلاين مش متاحة دلوقتي');
      if (_room != null) await _refresh();
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر الاتصال. جرّب تاني.');
      if (_room != null) await _refresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _applyRoom(Map<String, dynamic> snapshot) {
    if (!mounted) return;
    final previous = (_room?['version'] as int?) ?? -1;
    final next = snapshot['version'] as int;
    if (next < previous) return;
    setState(() {
      _room = snapshot;
      _offline = false;
      if (next > previous) _resetSelection();
    });
  }

  Future<void> _refresh() async {
    final id = _room?['id'];
    if (id == null || !mounted) return;
    if (_refreshing) {
      _refreshPending = true;
      return;
    }
    _refreshing = true;
    try {
      final fresh = await _gateway!.request('read', {'roomId': id});
      _applyRoom(fresh);
    } catch (_) {
      if (mounted) setState(() => _offline = true);
    } finally {
      _refreshing = false;
      if (_refreshPending && mounted) {
        _refreshPending = false;
        unawaited(_refresh());
      }
    }
  }

  void _mutate(String op, [Map<String, Object?> fields = const {}]) {
    unawaited(_online(op, {
      'roomId': _room!['id'],
      'version': _room!['version'],
      'actionId': GameRoomGateway.actionId(),
      ...fields,
    }));
  }

  void _play() {
    final card = _played;
    if (card == null) return;
    final capture = _selected.toList();
    if (_local case final table?) {
      setState(() {
        table.play(0, card, capture);
        _assignLocalChallenge(table);
        _resetSelection();
      });
      _queueBot();
    } else {
      _mutate('move', {'card': card, 'capture': capture});
    }
  }

  void _next() {
    if (_local case final table?) {
      setState(() {
        table.start(List.generate(52, (i) => i)..shuffle(_random));
        _localChallenge = null;
        _resetSelection();
      });
      _queueBot();
    } else {
      _mutate('next');
    }
  }

  void _assignLocalChallenge(BasraTable table) {
    final points = table.points;
    if (_mode == 'disabled' || points == null || points[0] == points[1]) return;
    final item = _mode == 'friends'
        ? friendsChallenge
        : kEgyptianChallengesCatalog[
            _random.nextInt(kEgyptianChallengesCatalog.length)];
    _localChallenge = {
      'title': item.title,
      'description': item.description,
      'side': points[0] < points[1] ? 0 : 1,
      'status': 'pending',
    };
  }

  void _challengeAction(String status) {
    if (_local != null) {
      setState(() => _localChallenge = {..._localChallenge!, 'status': status});
    } else {
      _mutate('challenge', {'status': status});
    }
  }

  void _browsePublicRooms() {
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (page) {
      return PublicGameRooms(
        bridge: () => ref.read(gameBridgeProvider),
        game: GameKind.basra,
        onBack: () => Navigator.of(page).pop(),
        onCreate: () {
          setState(() => _visibility = 'public');
          Navigator.of(page).pop();
        },
        onJoin: (id) async {
          await _online('join_public', {'roomId': id, 'name': _names.first});
          if (!page.mounted || _room?['id'] != id) return false;
          Navigator.of(page).pop();
          return true;
        },
      );
    }));
  }

  Future<void> _leaveLobby() async {
    try {
      await _gateway!.request('leave', {'roomId': _room!['id']});
      if (mounted) widget.onBack();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'تعذّر الخروج من القعدة · جرّب تاني');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final table = _table;
    return Scaffold(
      backgroundColor: Cafe.night,
      appBar: AppBar(
        backgroundColor: Cafe.night,
        leading: ArtAction(
            label: 'اختيار الألعاب',
            art: CafeArt.back,
            dark: true,
            onTap:
                table == null && _room != null ? _leaveLobby : widget.onBack),
        title: const Text('الباصرة'),
        actions: [
          if (_room case final room?)
            ArtAction(
              label: 'شات القعدة',
              art: CafeArt.chat,
              dark: true,
              onTap: () =>
                  showBasraChat(context, _gateway!, room['id'] as String),
            ),
          if (table == null && _room == null)
            ArtAction(
                label: 'تدريب الباصرة',
                art: CafeArt.help,
                dark: true,
                onTap: () => setState(() => _showTutorial = !_showTutorial)),
          ArtAction(
              label: 'راديو القعدة',
              art: CafeArt.radio,
              dark: true,
              onTap: () => showQadaMusicSheet(context)),
          const SizedBox(width: 7),
        ],
      ),
      bottomNavigationBar:
          table != null && table['points'] == null ? _handPanel(table) : null,
      body: SafeArea(
          child: Center(
              child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 850),
        child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
            children: [
              if (_error case final message?)
                Card(
                    child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(message))),
              if (_offline)
                TextButton(
                    onPressed: _refresh,
                    child: const Text('الاتصال متقطع · اتصل تاني')),
              if (table != null)
                _board(table)
              else if (_room != null)
                _waiting(_room!)
              else if (_showTutorial)
                _BasraTutorial(
                    onDone: () => setState(() => _showTutorial = false))
              else
                _setup(),
            ]),
      ))),
    );
  }

  Widget _setup() =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _BasraPanel(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const CafeImage(CafeArt.basra, size: 90),
          Text('قعدة الباصرة',
              style: Cafe.text(27, color: Cafe.paper, weight: FontWeight.w900)),
          const Text('العب واحد قدام واحد، أو فريقين وكل شريك قدام صاحبه.'),
          const SizedBox(height: 9),
          Wrap(spacing: 8, children: [
            for (final size in [2, 4])
              ChoiceChip(
                  label: Text(size == 2 ? 'لاعبين' : '٤ لاعبين · فريقين'),
                  selected: _seats == size,
                  onSelected:
                      _busy ? null : (_) => setState(() => _seats = size)),
          ]),
          Wrap(spacing: 8, children: [
            for (final scoring in BasraScoring.values)
              ChoiceChip(
                  label: Text(scoring == BasraScoring.traditional
                      ? 'النقط المصرية'
                      : 'عدد الكروت'),
                  selected: _scoring == scoring,
                  onSelected:
                      _busy ? null : (_) => setState(() => _scoring = scoring)),
          ]),
          const Text('هدف الماتش'),
          Wrap(spacing: 8, children: [
            for (final goal in [51, 101, 151, 201])
              ChoiceChip(
                  label: Text('$goal'),
                  selected: _target == goal,
                  onSelected:
                      _busy ? null : (_) => setState(() => _target = goal)),
          ]),
          const SizedBox(height: 5),
          const Text('مستوى الكمبيوتر'),
          Wrap(spacing: 8, children: [
            for (final level in BotDifficulty.values)
              ChoiceChip(
                  label: Text(level.label),
                  selected: _difficulty == level,
                  onSelected: _busy
                      ? null
                      : (_) => setState(() => _difficulty = level)),
          ]),
          const SizedBox(height: 12),
          const Text('نظام الأحكام'),
          Wrap(spacing: 8, children: [
            for (final mode in const {
              'every_round': 'حكم من اللعبة',
              'friends': 'حكم من الصحاب',
              'disabled': 'بدون أحكام',
            }.entries)
              ChoiceChip(
                label: Text(mode.value),
                selected: mode.key == _mode,
                onSelected:
                    _busy ? null : (_) => setState(() => _mode = mode.key),
              ),
          ]),
          TextField(
            controller: _title,
            maxLength: 36,
            decoration: const InputDecoration(labelText: 'اسم القعدة'),
          ),
          Wrap(spacing: 8, children: [
            for (final visibility in const {
              'private': 'خاصة بالكود',
              'public': 'قعدة مفتوحة'
            }.entries)
              ChoiceChip(
                  label: Text(visibility.value),
                  selected: visibility.key == _visibility,
                  onSelected: _busy
                      ? null
                      : (_) => setState(() => _visibility = visibility.key)),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(
                onPressed: _busy ? null : _startLocal,
                child: const Text('العب ضد الكمبيوتر')),
            OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _online('create', {
                          'seats': _seats,
                          'target': _target,
                          'scoring': _scoring.name,
                          'name': _names.first,
                          'title': _title.text,
                          'visibility': _visibility,
                          'challengeMode': _mode,
                        }),
                child: const Text('اعمل قعدة أونلاين')),
            TextButton(
                onPressed:
                    _busy ? null : () => setState(() => _showTutorial = true),
                child: const Text('جرّب التدريب التفاعلي')),
          ]),
        ])),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _busy ? null : _browsePublicRooms,
          icon: const CafeImage(CafeArt.rooms, size: 24),
          label: const Text('شوف القعدات المفتوحة'),
        ),
        TextField(
            controller: _invite,
            textDirection: TextDirection.ltr,
            textCapitalization: TextCapitalization.characters,
            maxLength: 8,
            decoration: const InputDecoration(labelText: 'كود قعدة الباصرة')),
        OutlinedButton(
            onPressed: _busy
                ? null
                : () => _online('join', {
                      'code': _invite.text.trim(),
                      'name': _names.first,
                    }),
            child: const Text('ادخل بالكود')),
        if (_savedRoom case final id?)
          TextButton(
              onPressed: _busy ? null : () => _online('read', {'roomId': id}),
              child: const Text('ارجع لآخر قعدة')),
        if (_busy) const LinearProgressIndicator(),
      ]);

  Widget _waiting(Map<String, dynamic> room) => _BasraPanel(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const CafeImage(CafeArt.basra, size: 90),
          Text('مستنيين أصحابك',
              style: Cafe.text(23, color: Cafe.paper, weight: FontWeight.w800)),
          Text(switch (_challengeMode) {
            'friends' => 'حكم من الصحاب',
            'every_round' => 'حكم من اللعبة',
            _ => 'بدون أحكام',
          }),
          SelectableText(room['code'] as String,
              textDirection: TextDirection.ltr, textAlign: TextAlign.center),
          Wrap(alignment: WrapAlignment.center, spacing: 10, children: [
            TextButton(
                onPressed: () {
                  unawaited(Clipboard.setData(
                      ClipboardData(text: room['code'] as String)));
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('الكود اتنسخ')));
                },
                child: const Text('انسخ الكود')),
            TextButton(
                onPressed: () => Share.share(
                    'كود قعدة الباصرة في ورقة الشايب: ${room['code']}'),
                child: const Text('ابعث الدعوة')),
          ]),
          for (var i = 0; i < (room['seats'] as int); i++)
            ListTile(
              leading: const CafeImage(CafeArt.profile, size: 32),
              title: Text(i < _names.length ? _names[i] : 'مكان فاضي'),
              subtitle: Text('الفريق ${i % 2 + 1}'),
            ),
          if (room['seat'] == 0)
            FilledButton(
                onPressed: _busy || _names.length < (room['seats'] as int)
                    ? null
                    : () => _mutate('start'),
                child: const Text('وزّع الورق')),
          if (_busy) const LinearProgressIndicator(),
        ]),
      );

  Widget _board(Map<String, dynamic> s) {
    final floor = List<int>.from(s['floor'] as List);
    final piles = List<int>.from(s['piles'] as List);
    final turn = s['turn'] as int;
    final seat = s['seat'] as int;
    final totals = List<int>.from(s['totals'] as List);
    final counts = List<int>.from(s['counts'] as List);
    final mine = s['points'] == null && turn == seat && !_busy;
    final played = _played;
    final eligible =
        mine && played != null ? BasraRules.eligible(played, floor) : <int>{};
    final winner = s['winner'] as int?;
    final last = s['lastCard'] as int?;
    final challenge = _local == null ? s['challenge'] as Map? : _localChallenge;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
          'الجولة ${s['round']} · الهدف ${s['target']} نقطة · باقي ${s['stock']} في الرزمة'),
      Text('الفريق ١  ${totals[0]}  ·  الفريق ٢  ${totals[1]}',
          style: Cafe.text(19, color: Cafe.cream, weight: FontWeight.w800)),
      if ((s['carry'] as int) > 0) Text('نقط أغلبية مترحّلة ${s['carry']}'),
      const SizedBox(height: 7),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (var i = 0; i < _names.length; i++)
          Chip(
            avatar: _local != null && i > 0
                ? CafeAvatar(BotPersonality.values[i - 1].id)
                : const CafeImage(CafeArt.profile, size: 24),
            backgroundColor:
                turn == i && s['points'] == null ? Cafe.wine : Cafe.panel,
            label: Text('${_names[i]} · ${counts[i]}'),
          ),
      ]),
      const SizedBox(height: 10),
      DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF4A2D26),
          border: Border.all(color: const Color(0xFF946B50), width: 3),
          borderRadius: BorderRadius.circular(54),
          boxShadow: const [
            BoxShadow(
                color: Color(0x490B0508), blurRadius: 12, offset: Offset(0, 6)),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: const RadialGradient(
                radius: .85,
                colors: [Color(0xFF4E293A), Color(0xFF30202A)],
              ),
              border: Border.all(color: const Color(0xFF765145)),
              borderRadius: BorderRadius.circular(42),
            ),
            child: Container(
              constraints: BoxConstraints(
                minHeight: (MediaQuery.sizeOf(context).height * .28)
                    .clamp(156.0, 260.0),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('الأرض',
                      style: Cafe.text(16,
                          color: Cafe.copper, weight: FontWeight.w800)),
                  const SizedBox(height: 9),
                  if (floor.isEmpty)
                    const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Text('الأرض فاضية'))
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      children: [
                        for (final card in floor)
                          _BasraCard(
                            key: ValueKey('basra-floor-$card'),
                            card: card,
                            selected: _selected.contains(card),
                            highlighted: eligible.contains(card),
                            onTap: eligible.contains(card)
                                ? () => setState(() {
                                      if (!_selected.add(card)) {
                                        _selected.remove(card);
                                      }
                                    })
                                : null,
                          ),
                      ],
                    ),
                  const SizedBox(height: 9),
                  Text(
                    'الورق الملموم · ${piles[0]} للفريق ١ · ${piles[1]} للفريق ٢',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      TransientGameEvent(
        event: (s['round'], last, s['points'] != null),
        showOnMount: last == null,
        art: s['lastBasra'] == true ? CafeArt.basra : CafeArt.cards,
        label: s['points'] != null
            ? 'الجولة خلصت'
            : s['lastBasra'] == true
                ? 'باصرة!'
                : last == null
                    ? 'بدأت الجولة'
                    : 'آخر ورقة · ${_cardLabel(last)}',
      ),
      if (s['points'] != null) ...[
        _BasraPanel(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              Text(
                  winner == null
                      ? 'حساب الجولة'
                      : 'الفريق ${winner + 1} كسب الماتش',
                  style: Cafe.text(22,
                      color: Cafe.paper, weight: FontWeight.w800)),
              Text(
                  'نقط الجولة · ${(s['points'] as List)[0]} مقابل ${(s['points'] as List)[1]}'),
              Text(
                  'البواصر · ${(s['basras'] as List)[0]} مقابل ${(s['basras'] as List)[1]}'),
              if (challenge != null) ...[
                const SizedBox(height: 10),
                const CafeImage(CafeArt.challengeDeal, size: 42),
                Text(challenge['title'] as String,
                    style: Cafe.text(18,
                        color: Cafe.copper, weight: FontWeight.w800)),
                Text(challenge['description'] as String),
                if (_challengeMode == 'friends' && _room != null)
                  RoomVoicePanel(roomId: _room!['id'] as String),
                if (challenge['status'] == 'pending' &&
                    (_local != null || challenge['side'] == seat % 2))
                  Wrap(spacing: 8, children: [
                    FilledButton(
                        onPressed:
                            _busy ? null : () => _challengeAction('completed'),
                        child: const Text('تم تنفيذ الحكم')),
                    TextButton(
                        onPressed:
                            _busy ? null : () => _challengeAction('skipped'),
                        child: const Text('تخطي الحكم')),
                  ])
                else if (challenge['status'] != 'pending')
                  Text(challenge['status'] == 'completed'
                      ? 'تم تنفيذ الحكم'
                      : 'تم تخطي الحكم'),
              ],
              if (winner == null && (_local != null || seat == 0))
                FilledButton(
                    onPressed: _busy ? null : _next,
                    child: const Text('الجولة اللي بعدها'))
              else if (winner == null)
                const Text('مستنيين صاحب القعدة يوزّع'),
              if (winner != null && _local != null)
                FilledButton(
                    onPressed: _startLocal, child: const Text('ماتش تاني')),
            ])),
      ],
      if (_busy) const LinearProgressIndicator(),
    ]);
  }

  Widget _handPanel(Map<String, dynamic> s) {
    final floor = List<int>.from(s['floor'] as List);
    final cards = List<int>.from(s['hand'] as List);
    final turn = s['turn'] as int;
    final seat = s['seat'] as int;
    final name = _names[turn];
    final mine = turn == seat && !_busy;
    final played = _played;
    final eligible =
        mine && played != null ? BasraRules.eligible(played, floor) : <int>{};
    final canPlay = mine &&
        played != null &&
        BasraRules.valid(played, floor, _selected.toList());
    return Material(
      color: Cafe.night,
      child: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 850),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 3, 14, 8),
                child: _BasraPanel(
                    child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                        turn == seat
                            ? 'دورك · اختار ورقة من إيدك'
                            : _local == null
                                ? 'دور $name'
                                : _botMoving
                                    ? '$name بينزّل الورقة…'
                                    : '$name بيفكّر…',
                        style: Cafe.text(15,
                            color: Cafe.copper, weight: FontWeight.w700)),
                    const SizedBox(height: 5),
                    Wrap(spacing: 7, runSpacing: 6, children: [
                      for (final card in cards)
                        _BasraCard(
                          key: ValueKey('basra-hand-$card'),
                          card: card,
                          big: true,
                          selected: played == card,
                          onTap: mine
                              ? () => setState(() {
                                    _played = card;
                                    _selected.clear();
                                  })
                              : null,
                        ),
                    ]),
                    if (played != null && mine) ...[
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(eligible.isEmpty
                              ? 'الورقة دي هتنزل على الأرض'
                              : 'اختار من الورق المحدد كل مجموعة ممكن تلمّها')),
                      FilledButton(
                          onPressed: canPlay ? _play : null,
                          child: Text(eligible.isEmpty
                              ? 'نزّل الورقة'
                              : 'أكد الالتقاط')),
                    ],
                  ],
                )),
              ),
            ),
          )),
    );
  }
}

String _cardLabel(int card) {
  final model = BasraRules.artwork(card);
  final rank = model.rank == 'K' ? 'ملك' : model.arabicRankLabel;
  return '$rank ${model.suit.arabicName}';
}

class _BasraPanel extends StatelessWidget {
  const _BasraPanel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
            color: Cafe.panel,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Cafe.copper.withValues(alpha: .4))),
        child: child,
      );
}

class _BasraCard extends StatelessWidget {
  const _BasraCard(
      {super.key,
      required this.card,
      this.big = false,
      this.selected = false,
      this.highlighted = false,
      this.onTap});

  final int card;
  final bool big;
  final bool selected;
  final bool highlighted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final width = big ? 65.0 : 48.0;
    return Semantics(
        label: _cardLabel(card),
        selected: selected,
        button: onTap != null,
        child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(9),
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              width: width,
              height: width * 1.45,
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                      color: selected
                          ? Cafe.copper
                          : highlighted
                              ? Cafe.cream
                              : Colors.transparent,
                      width: selected ? 2.5 : 1.5)),
              child: FittedBox(
                  fit: BoxFit.fill,
                  child: CafeCardFace(
                      card: BasraRules.artwork(card),
                      width: width,
                      selected: selected)),
            )));
  }
}
