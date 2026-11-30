part of 'game_table_screen.dart';

class _OwnPlayerHandPanel extends StatefulWidget {
  const _OwnPlayerHandPanel({
    required this.isMyTurn,
    required this.score,
    required this.ownHand,
    required this.selectedCardIds,
    required this.isMatchingPairSelected,
    required this.discardingCardIds,
    required this.canDiscardPairs,
    required this.isInitialPhase,
    required this.isInitialConfirmed,
    required this.isResolvingPostDrawPair,
    required this.hasRemainingPairs,
    required this.pending,
    required this.reducedMotion,
    required this.onSelected,
    required this.onDiscardPair,
    required this.onConfirmInitialPairs,
    required this.onSort,
    this.pairWarning,
  });

  final bool isMyTurn;
  final int score;
  final List<PlayingCardModel> ownHand;
  final Set<String> selectedCardIds;
  final bool isMatchingPairSelected;
  final Set<String> discardingCardIds;
  final bool canDiscardPairs;
  final bool isInitialPhase;
  final bool isInitialConfirmed;
  final bool isResolvingPostDrawPair;
  final bool hasRemainingPairs;
  final String? pairWarning;
  final bool pending;
  final bool reducedMotion;
  final ValueChanged<int> onSelected;
  final VoidCallback onDiscardPair;
  final VoidCallback onConfirmInitialPairs;
  final VoidCallback onSort;

  @override
  State<_OwnPlayerHandPanel> createState() => _OwnPlayerHandPanelState();
}

class _OwnPlayerHandPanelState extends State<_OwnPlayerHandPanel> {
  bool _expanded = false;

  void _hint(BuildContext context, List<SuggestedPair> pairs) {
    final info = pairs.isEmpty
        ? 'مفيش أجواز متطابقة في إيدك دلوقتي.'
        : 'اختار الورقتين اللي عليهم العلامة ${cafePairLabel(pairs.first.group)} وبعدين نزّلهم.';
    showCafeSheet(context, 'تلميح', info);
  }

  @override
  Widget build(BuildContext context) {
    final showDiscard = widget.canDiscardPairs && widget.isMatchingPairSelected;
    final canReady = widget.isInitialPhase &&
        !widget.isInitialConfirmed &&
        !widget.hasRemainingPairs;
    final pairs = PairHintService.suggest(widget.ownHand);
    final status = widget.isInitialConfirmed && widget.isInitialPhase
        ? 'جاهز · مستني باقي القعدة'
        : widget.isResolvingPostDrawPair
            ? 'اختار الزوج الجديد ونزّله'
            : pairs.isNotEmpty && widget.canDiscardPairs
                ? '${pairs.length} أزواج في إيدك'
                : widget.isMyTurn
                    ? 'دورك'
                    : '${widget.score} نقطة';

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Cafe.cream,
        borderRadius: BorderRadius.vertical(top: Radius.circular(23)),
      ),
      padding: const EdgeInsets.fromLTRB(11, 6, 11, 5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('ورقك · ${widget.ownHand.length}',
                        style: Cafe.text(15, weight: FontWeight.w800)),
                    Semantics(
                        liveRegion: true,
                        child: Text(status,
                            style: Cafe.text(11, color: Cafe.muted))),
                  ],
                ),
              ),
              ArtAction(
                  label: 'تلميح',
                  art: CafeArt.hint,
                  onTap: () => _hint(context, pairs)),
              const SizedBox(width: 4),
              ArtAction(
                  label: 'ترتيب الورق',
                  art: CafeArt.sort,
                  onTap: widget.onSort),
              const SizedBox(width: 4),
              ArtAction(
                  label: _expanded ? 'تصغير الورق' : 'تكبير الورق',
                  art: CafeArt.expand,
                  onTap: () => setState(() => _expanded = !_expanded)),
            ],
          ),
          if (widget.ownHand.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('خلصت ورقك. اتفرّج على باقي القعدة.',
                  style: Cafe.text(12)),
            )
          else
            SizedBox(
              height: _expanded ? 143 : 116,
              child: AnimatedCardFan(
                cards: widget.ownHand,
                selectedIndex: null,
                selectedCardIds: widget.selectedCardIds,
                isMatchingPairSelected: widget.isMatchingPairSelected,
                discardingCardIds: widget.discardingCardIds,
                reducedMotion: widget.reducedMotion,
                expanded: _expanded,
                showPairHints: widget.canDiscardPairs,
                onCardSelected: widget.onSelected,
              ),
            ),
          if (widget.pairWarning case final warning?)
            Padding(
              key: const Key('pair_mismatch_warning'),
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(warning,
                  style: Cafe.text(11, color: Cafe.wine),
                  textAlign: TextAlign.center),
            ),
          if (showDiscard || canReady)
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: Key(showDiscard
                    ? 'btn_discard_pair'
                    : 'btn_confirm_initial_pairs'),
                onPressed: widget.pending
                    ? null
                    : showDiscard
                        ? widget.onDiscardPair
                        : widget.onConfirmInitialPairs,
                style: FilledButton.styleFrom(
                  backgroundColor: Cafe.wine,
                  foregroundColor: Cafe.paper,
                  minimumSize: const Size.fromHeight(46),
                ),
                child: Text(showDiscard
                    ? ArEgStrings.discardPairBtn
                    : ArEgStrings.confirmInitialPairsBtn),
              ),
            ),
        ],
      ),
    );
  }
}

class _CafeBoard extends StatelessWidget {
  const _CafeBoard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const IgnorePointer(
          child: CafeImage(CafeArt.table, fit: BoxFit.fill),
        ),
        child,
      ],
    );
  }
}
