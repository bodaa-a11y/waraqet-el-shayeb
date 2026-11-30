import 'package:flutter/material.dart';

import '../features/cards/domain/playing_card.dart';
import '../features/game/domain/dart_rules_engine.dart';
import '../features/game/domain/pair_hint_service.dart';
import 'card.dart';
import 'style.dart';
import 'table_surface.dart';

class IdentityTable extends StatefulWidget {
  const IdentityTable(
      {super.key, this.startInDrawPhase = false, this.returnScreen});

  final bool startInDrawPhase;
  final WidgetBuilder? returnScreen;

  @override
  State<IdentityTable> createState() => _IdentityTableState();
}

class _IdentityTableState extends State<IdentityTable> {
  static const _initialIds = [
    '7:hearts',
    'Q:spades',
    '7:clubs',
    'A:hearts',
    'J:diamonds',
    'Q:hearts',
    '2:spades',
    'A:clubs',
    'K:hearts',
    '9:hearts',
    '5:diamonds',
    'J:clubs',
    '4:spades',
  ];
  static final _deck = {
    for (final card in ShayebDartRulesEngine.makeDeck()) card.id: card,
  };
  static const _hiddenDrawIds = [
    '2:hearts',
    '4:clubs',
    '6:spades',
    '5:spades',
    '9:diamonds',
  ];

  final _selection = <String>{};
  late List<PlayingCardModel> _hand;
  late bool _drawPhase;
  bool _expanded = false;
  bool _drawn = false;
  int _discarded = 0;
  int? _drawnIndex;
  String? _message;

  @override
  void initState() {
    super.initState();
    _drawPhase = widget.startInDrawPhase;
    _hand = _initialIds.map((id) => _deck[id]!).toList();
    if (_drawPhase) {
      final resolved = ShayebDartRulesEngine.resolvePairs(_hand);
      _hand = resolved.hand;
      _discarded = resolved.pairCount;
    }
  }

  void _select(PlayingCardModel card) {
    setState(() {
      _message = null;
      if (_selection.remove(card.id)) return;
      if (_selection.length == 2) _selection.clear();
      _selection.add(card.id);
    });
  }

  void _sort() {
    setState(() {
      _hand.sort((a, b) {
        final rank = ShayebDartRulesEngine.ranks
            .indexOf(a.rank)
            .compareTo(ShayebDartRulesEngine.ranks.indexOf(b.rank));
        return rank == 0 ? a.suit.index.compareTo(b.suit.index) : rank;
      });
      _message = 'الورق اترتّب حسب الرتبة.';
    });
  }

  void _hint(List<SuggestedPair> pairs) {
    setState(() {
      _selection.clear();
      _message = pairs.isEmpty
          ? 'مفيش أزواج متطابقة في إيدك دلوقتي.'
          : 'اختار الورقتين اللي عليهم علامة ${cafePairLabel(pairs.first.group)}.';
    });
  }

  void _discard() {
    final result = ShayebDartRulesEngine.removeSpecificPair(
      _hand,
      _selection.first,
      _selection.last,
    );
    setState(() {
      _hand = result.hand;
      _selection.clear();
      _discarded++;
      _message = 'الزوج نزل.';
    });
  }

  void _draw(int index) {
    if (!_drawPhase || _drawn) return;
    setState(() {
      _drawn = true;
      _drawnIndex = index;
      _selection.clear();
      _hand.add(_deck[_hiddenDrawIds[index]]!);
      _message = 'الورقة الجديدة اتضافت لآخر إيدك.';
    });
  }

  void _rules() => showCafeSheet(
        context,
        'إزاي تلعب؟',
        'اختار ورقتين من نفس الرتبة واضغط «نزّل الزوج». نزّل كل الأزواج قبل ما تعلن إنك جاهز. في دورك اسحب ورقة واحدة من اللاعب المحدد. اللي يفضل معاه الشايب يخسر الجولة.',
      );

  @override
  Widget build(BuildContext context) {
    final pairs = PairHintService.suggest(_hand);
    final badges = {
      for (final pair in pairs) ...{
        pair.firstId: pair.group,
        pair.secondId: pair.group
      },
    };
    final selected =
        _hand.where((card) => _selection.contains(card.id)).toList();
    final canDiscard = (!_drawPhase || _drawn) &&
        selected.length == 2 &&
        ShayebDartRulesEngine.isValidManualPair(selected.first, selected.last);
    final canReady = !_drawPhase && pairs.isEmpty;
    final target = _drawPhase && !_drawn;
    final step = _drawPhase
        ? (target ? 'دورك تسحب' : 'راجع الورقة الجديدة')
        : 'نزّل الأزواج الأولى';
    final instructions = _drawPhase
        ? (target
            ? 'اختار ورقة مقلوبة من إيد كريم.'
            : 'لو ظهر زوج جديد، اختاره ونزّله.')
        : 'اختار ورقتين من نفس الرتبة وبعدين نزّلهم.';
    final compact = MediaQuery.sizeOf(context).height < 790;

    return Scaffold(
      backgroundColor: Cafe.night,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 550),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Row(
                    children: [
                      ArtAction(
                        label: 'الرجوع للقعدة',
                        art: CafeArt.back,
                        dark: true,
                        onTap: () {
                          final navigator = Navigator.of(context);
                          final returnScreen = widget.returnScreen;
                          if (returnScreen == null) {
                            navigator.maybePop();
                          } else {
                            navigator.pushReplacement<void, void>(
                              MaterialPageRoute(builder: returnScreen),
                            );
                          }
                        },
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('قعدة الشايب',
                              style: Cafe.text(17,
                                  color: Cafe.cream, weight: FontWeight.w800)),
                          Text('الجولة ١ من ٥',
                              style: Cafe.text(11, color: Cafe.lightMuted)),
                        ],
                      )),
                      ArtAction(
                          label: 'طريقة اللعب',
                          art: CafeArt.help,
                          dark: true,
                          onTap: _rules),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(15, 5, 15, 9),
                    children: [
                      _PhaseBanner(
                        step: step,
                        instructions: instructions,
                        showTimer: target,
                      ),
                      const SizedBox(height: 8),
                      IdentityTableSurface(
                        compact: compact,
                        players: [
                          (
                            name: 'مريم',
                            count: _drawPhase ? 4 : 12,
                            ready: true,
                            target: false
                          ),
                          (
                            name: 'كريم',
                            count: _drawPhase ? (_drawn ? 4 : 5) : 12,
                            ready: _drawPhase,
                            target: target
                          ),
                          (
                            name: 'نور',
                            count: _drawPhase ? 6 : 12,
                            ready: true,
                            target: false
                          ),
                        ],
                        pairCount: _discarded,
                        drawCount: target ? _hiddenDrawIds.length : null,
                        onDraw: _draw,
                        drawnIndex: _drawnIndex,
                      ),
                    ],
                  ),
                ),
                _HandPanel(
                  hand: _hand,
                  badges: badges,
                  selection: _selection,
                  status: _message ??
                      (pairs.isEmpty
                          ? 'مفيش أزواج متطابقة'
                          : '${pairs.length} أزواج في إيدك'),
                  expanded: _expanded,
                  compact: compact,
                  onToggleExpand: () => setState(() => _expanded = !_expanded),
                  onHint: () => _hint(pairs),
                  onSort: _sort,
                  onCard: _select,
                  onConfirm: canReady
                      ? () => setState(() {
                            _drawPhase = true;
                            _message = null;
                          })
                      : canDiscard
                          ? _discard
                          : null,
                  confirmLabel: canReady ? 'أنا جاهز' : 'نزّل الزوج',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PhaseBanner extends StatelessWidget {
  const _PhaseBanner({
    required this.step,
    required this.instructions,
    required this.showTimer,
  });

  final String step;
  final String instructions;
  final bool showTimer;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: Cafe.panel,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFF61424E)),
        ),
        child: Row(
          children: [
            const CafeImage(CafeArt.cards, size: 33),
            const SizedBox(width: 9),
            Expanded(
                child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(step,
                    style: Cafe.text(15,
                        color: Cafe.cream, weight: FontWeight.w800)),
                Text(instructions,
                    style: Cafe.text(11, color: Cafe.lightMuted)),
              ],
            )),
            if (showTimer)
              Semantics(
                label: '٣٢ ثانية',
                child: ExcludeSemantics(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Cafe.deep,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFAA7866)),
                    ),
                    child: Text('00:32',
                        textDirection: TextDirection.ltr,
                        style: Cafe.text(13,
                            color: Cafe.copper, weight: FontWeight.w800)),
                  ),
                ),
              ),
          ],
        ),
      );
}

class _HandPanel extends StatelessWidget {
  const _HandPanel({
    required this.hand,
    required this.badges,
    required this.selection,
    required this.status,
    required this.expanded,
    required this.compact,
    required this.onToggleExpand,
    required this.onHint,
    required this.onSort,
    required this.onCard,
    required this.onConfirm,
    required this.confirmLabel,
  });

  final List<PlayingCardModel> hand;
  final Map<String, int> badges;
  final Set<String> selection;
  final String status;
  final bool expanded;
  final bool compact;
  final VoidCallback onToggleExpand;
  final VoidCallback onHint;
  final VoidCallback onSort;
  final ValueChanged<PlayingCardModel> onCard;
  final VoidCallback? onConfirm;
  final String confirmLabel;

  @override
  Widget build(BuildContext context) {
    final cardWidth = expanded ? 81.0 : (compact ? 62.0 : 69.0);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      decoration: const BoxDecoration(
        color: Cafe.cream,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                  child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ورقك · ${hand.length}',
                      style: Cafe.text(16, weight: FontWeight.w800)),
                  Semantics(
                      liveRegion: true,
                      child: Text(status,
                          style: Cafe.text(11, color: Cafe.muted))),
                ],
              )),
              ArtAction(
                  label: expanded ? 'تصغير الورق' : 'تكبير الورق',
                  art: CafeArt.expand,
                  onTap: onToggleExpand),
            ],
          ),
          const SizedBox(height: 5),
          SizedBox(
            height: expanded ? (compact ? 160 : 205) : cardWidth * 1.46 + 11,
            child: expanded
                ? GridView.builder(
                    padding: const EdgeInsets.only(top: 3),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 98,
                      mainAxisExtent: 123,
                      crossAxisSpacing: 5,
                      mainAxisSpacing: 5,
                    ),
                    itemCount: hand.length,
                    itemBuilder: (_, index) =>
                        _buildCard(hand[index], cardWidth),
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(top: 3, bottom: 5),
                    itemCount: hand.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(width: 5),
                    itemBuilder: (_, index) =>
                        _buildCard(hand[index], cardWidth),
                  ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              _HandAction(label: 'تلميح', art: CafeArt.hint, onTap: onHint),
              const SizedBox(width: 5),
              _HandAction(label: 'ترتيب', art: CafeArt.sort, onTap: onSort),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 47),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    backgroundColor: Cafe.wine,
                    foregroundColor: Cafe.paper,
                    disabledBackgroundColor: const Color(0xFFE3D2C9),
                    disabledForegroundColor: const Color(0xFF745B60),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: onConfirm,
                  child: Text(confirmLabel,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCard(PlayingCardModel card, double width) {
    final badge = badges[card.id];
    final selected = selection.contains(card.id);
    return Semantics(
      key: ValueKey(card.id),
      label: '${card.arabicRankLabel} ${card.suit.arabicName}'
          '${badge == null ? '' : '، علامة الزوج ${cafePairLabel(badge)}'}',
      button: true,
      selected: selected,
      onTap: () => onCard(card),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: () => onCard(card),
        child: Center(
            child: CafeCardFace(
          width: width,
          card: card,
          badge: badge,
          selected: selected,
        )),
      ),
    );
  }
}

class _HandAction extends StatelessWidget {
  const _HandAction(
      {required this.label, required this.art, required this.onTap});

  final String label;
  final CafeArt art;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: Cafe.wine,
          side: const BorderSide(color: Color(0xFFCDB4A3)),
          minimumSize: const Size(0, 47),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CafeImage(art, size: 22),
            const SizedBox(width: 2),
            Text(label,
                style:
                    const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
          ],
        ),
      );
}
