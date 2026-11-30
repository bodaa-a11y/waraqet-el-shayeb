import 'package:el_shayeb_online/features/cards/domain/playing_card.dart';
import 'package:el_shayeb_online/features/game/domain/pair_hint_service.dart';
import 'package:el_shayeb_online/identity_preview.dart';
import 'package:el_shayeb_online/identity_preview/table_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PlayingCardModel card(String rank, CardSuit suit) =>
      PlayingCardModel(id: '$rank:${suit.key}', rank: rank, suit: suit);

  testWidgets(
    'the compact table displays every seat for two to six players',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (var count = 1; count <= 5; count++) {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Center(
                  child: IdentityTableSurface(
            players: List.generate(
                count,
                (i) => (
                      name: 'لاعب ${i + 1}',
                      count: 4,
                      ready: true,
                      target: i == 0,
                    )),
            compact: true,
            drawCount: 5,
            pairCount: 0,
            onDraw: (_) {},
          ))),
        ));
        await tester.pumpAndSettle();
        for (var i = 1; i <= count; i++) {
          expect(find.text('لاعب $i'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      }
    },
  );

  test('suggests one stable pair from three cards and ignores the king', () {
    final hand = [
      card('7', CardSuit.clubs),
      card('7', CardSuit.hearts),
      card('K', CardSuit.hearts),
      card('7', CardSuit.diamonds),
    ];
    final result = PairHintService.suggest(hand);
    expect(result.single.firstId, '7:hearts');
    expect(result.single.secondId, '7:diamonds');
    expect(PairHintService.suggest(hand.reversed), result);
    expect(hand.first.id, '7:clubs');
  });

  test('suggests two disjoint pairs and recomputes after a card is removed',
      () {
    final hand = CardSuit.values.map((suit) => card('Q', suit)).toList();
    final pairs = PairHintService.suggest(hand);
    expect(pairs.length, 2);
    expect(
        {
          for (final pair in pairs) ...[pair.firstId, pair.secondId]
        }.length,
        4);
    expect(pairs.first.group, isNot(pairs.last.group));
    expect(PairHintService.suggest(hand.skip(1)), hasLength(1));
  });

  testWidgets(
    'home opens the small-screen table with hints before selection',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const IdentityPreviewApp());
      await tester.pumpAndSettle();
      final practice = find.text('تمرّن مع الكمبيوتر');
      await tester.scrollUntilVisible(practice, 120,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(practice);
      await tester.pumpAndSettle();

      expect(
          find.bySemanticsLabel(RegExp('7 قلوب، علامة الزوج')), findsOneWidget);
      expect(
          tester
              .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'نزّل الزوج'))
              .onPressed,
          isNull);
      await tester.tap(find.byKey(const ValueKey('7:hearts')));
      await tester.tap(find.byKey(const ValueKey('7:clubs')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('نزّل الزوج'));
      await tester.pumpAndSettle();
      expect(find.text('ورقك · 11'), findsOneWidget);
      await tester.tap(find.byTooltip('تكبير الورق'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('تصغير الورق'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'draw exposes five hidden slots and only one card can be drawn',
    (tester) async {
      await tester.pumpWidget(const IdentityPreviewApp(screen: 'draw'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp(r'^اسحب الورقة [1-5]$')),
          findsNWidgets(5));
      expect(find.bySemanticsLabel(RegExp('كريم، 5 ورقة، اسحب من هنا')),
          findsOneWidget);
      await tester.tap(find.bySemanticsLabel('اسحب الورقة 1'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp(r'^اسحب الورقة')), findsNothing);
      expect(find.text('ورقك · 6'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
