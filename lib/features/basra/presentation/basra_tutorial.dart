part of 'basra_screen.dart';

class _BasraTutorial extends StatefulWidget {
  const _BasraTutorial({required this.onDone});
  final VoidCallback onDone;
  @override
  State<_BasraTutorial> createState() => _BasraTutorialState();
}

class _BasraTutorialState extends State<_BasraTutorial> {
  static const _lessons = [
    (
      card: 15,
      floor: [2, 12],
      title: '١. نفس الرقم',
      rule:
          'معاك ٣. اختار الـ٣ اللي على الأرض وسيب الملك. الملك يتلمّ بملك أو بكارت خاص.'
    ),
    (
      card: 22,
      floor: [9, 3, 5, 17, 43],
      title: '٢. جمع أكتر من مجموعة',
      rule: 'الـ١٠ تلمّ الـ١٠، وكمان ٤ مع ٦ و٥ مع ٥. اختار كل الورق.'
    ),
    (
      card: 10,
      floor: [12, 4, 2],
      title: '٣. الولد',
      rule: 'الولد يلمّ الأرض كلها، لكنه ما يحسبش باصرة.'
    ),
    (
      card: 19,
      floor: [3, 5],
      title: '٤. الكومي',
      rule: 'سبعة الديناري تلمّ الأرض. هنا ٤ + ٦ = ١٠، فتحسب باصرة.'
    ),
  ];
  int _step = 0;
  bool _picked = false;
  bool _confirmed = false;
  final _selected = <int>{};

  void _advance() {
    setState(() {
      _step++;
      _picked = false;
      _confirmed = false;
      _selected.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_step == _lessons.length) {
      return _BasraPanel(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const CafeImage(CafeArt.trophy, size: 80),
        Text('تمام، جاهز للقعدة',
            style: Cafe.text(23, color: Cafe.paper, weight: FontWeight.w800)),
        const Text(
            'كل لاعب بياخد أربع ورقات في كل توزيعة. آخر فريق لمّ ورق بياخد اللي فضل على الأرض.'),
        const SizedBox(height: 10),
        const Text(
            'في النقط المصرية، الأغلبية ٣٠ نقطة والباصرة ١٠. الآص والولد نقطة، ٢ سباتي بنقطتين و١٠ ديناري بثلاثة. في وضع عدد الكروت، كل ورقة بنقطة.'),
        const SizedBox(height: 12),
        FilledButton(
            onPressed: widget.onDone, child: const Text('خلصت التدريب')),
      ]));
    }
    final lesson = _lessons[_step];
    final eligible = BasraRules.eligible(lesson.card, lesson.floor);
    final ready = _picked &&
        BasraRules.valid(lesson.card, lesson.floor, _selected.toList());
    final basra =
        BasraRules.sweep(lesson.card, lesson.floor, _selected.toList());
    return _BasraPanel(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(lesson.title,
          style: Cafe.text(23, color: Cafe.paper, weight: FontWeight.w800)),
      Text(lesson.rule),
      const SizedBox(height: 13),
      const Text('ورقتك'),
      Align(
          alignment: AlignmentDirectional.centerStart,
          child: _BasraCard(
            key: const Key('tutorial-hand'),
            card: lesson.card,
            selected: _picked,
            big: true,
            onTap: _confirmed ? null : () => setState(() => _picked = true),
          )),
      const SizedBox(height: 8),
      const Text('الأرض'),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final card in lesson.floor)
          _BasraCard(
            key: ValueKey('tutorial-floor-$card'),
            card: card,
            selected: _selected.contains(card),
            highlighted: _picked && eligible.contains(card),
            onTap: _picked && !_confirmed && eligible.contains(card)
                ? () => setState(() {
                      if (!_selected.add(card)) _selected.remove(card);
                    })
                : null,
          ),
      ]),
      const SizedBox(height: 12),
      if (!_confirmed)
        FilledButton(
            onPressed: ready ? () => setState(() => _confirmed = true) : null,
            child: const Text('أكد الالتقاط'))
      else ...[
        Text(basra ? 'باصرة! الأرض فضيت.' : 'الالتقاط صح.'),
        FilledButton(onPressed: _advance, child: const Text('الدرس اللي بعده')),
      ],
    ]));
  }
}
