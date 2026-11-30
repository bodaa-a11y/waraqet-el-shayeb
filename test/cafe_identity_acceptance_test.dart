import 'dart:io';
import 'dart:ui' as ui;

import 'package:el_shayeb_online/features/game/application/game_controller.dart';
import 'package:el_shayeb_online/features/game/domain/dart_rules_engine.dart';
import 'package:el_shayeb_online/features/game/presentation/widgets/animated_card_fan.dart';
import 'package:el_shayeb_online/localization/ar_eg_strings.dart';
import 'package:el_shayeb_online/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _capture = bool.fromEnvironment('CAPTURE_CAFE_IDENTITY');

void main() {
  for (final size in [const Size(360, 640), const Size(390, 844)]) {
    testWidgets(
      'real cafe routes and guided practice at ${size.width.toInt()} px',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({'shayeb_reduced_motion': true});
        if (_capture) {
          await tester.runAsync(() async {
            final arabic = FontLoader('NotoSansArabic')
              ..addFont(
                  rootBundle.load('assets/identity/fonts/NotoSansArabic.ttf'));
            final headline = FontLoader('ArefRuqaa')
              ..addFont(
                  rootBundle.load('assets/identity/fonts/ArefRuqaa-Bold.ttf'));
            await Future.wait([arabic.load(), headline.load()]);
          });
        }
        final boundaryKey = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(
          key: boundaryKey,
          child: const ProviderScope(
              child: ElShayebOnlineApp(skipOnboarding: true)),
        ));
        await tester.pumpAndSettle();
        final viewport = '${size.width.toInt()}x${size.height.toInt()}';
        await _saveCapture(tester, boundaryKey, 'home-$viewport');
        final rules = find.text('اتعلّم اللعب');
        await tester.scrollUntilVisible(rules, 100,
            scrollable: find.byType(Scrollable).first);
        await tester.tap(rules);
        await tester.pumpAndSettle();
        await tester.tap(find.text('جرّب بإيدك ضد الكمبيوتر'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(ArEgStrings.startGameBtn));
        await tester.pumpAndSettle();

        final context = tester.element(find.byType(ElShayebOnlineApp));
        final session =
            ProviderScope.containerOf(context).read(activeGameSessionProvider);
        expect(session.isOnlineFirebase, isFalse);
        expect(session.room?.players.length, 2);
        expect(session.publicRound?.isInitialPairsPhase, isTrue);
        expect(session.ownHand.length, inInclusiveRange(24, 25));
        expect(find.textContaining('جرّب تختار ورقتين'), findsOneWidget);
        expect(find.byTooltip('تلميح'), findsOneWidget);
        expect(find.byTooltip('ترتيب الورق'), findsOneWidget);
        await _saveCapture(tester, boundaryKey, 'table-$viewport');

        await tester.tap(find.byTooltip('تكبير الورق'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('تصغير الورق'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('the twenty-fifth card can be reached and selected',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final cards = ShayebDartRulesEngine.makeDeck().take(25).toList();
    int? selected;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Center(
      child: SizedBox(
          height: 143,
          child: AnimatedCardFan(
            cards: cards,
            selectedIndex: null,
            expanded: true,
            showPairHints: true,
            reducedMotion: true,
            onCardSelected: (index) => selected = index,
          )),
    ))));
    await tester.pumpAndSettle();
    final last = find.byKey(ValueKey('hand_pos_${cards.last.id}'));
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    await tester.tap(last);
    expect(selected, 24);
  });
}

Future<void> _saveCapture(
    WidgetTester tester, GlobalKey key, String name) async {
  if (!_capture) return;
  await tester.pump(const Duration(milliseconds: 300));
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('design/production/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
