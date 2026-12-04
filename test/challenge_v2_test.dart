import 'dart:io';
import 'dart:ui' as ui;

import 'package:el_shayeb_online/features/challenges/domain/challenge_v2.dart';
import 'package:el_shayeb_online/features/challenges/presentation/challenge_v2_panel.dart';
import 'package:el_shayeb_online/theme/cafe_style.dart';
import 'package:el_shayeb_online/theme/shayeb_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _prompt = ChallengePromptV2(
  id: 'test',
  title: 'راديو القهوة',
  description: 'قدّم نشرة أخبار عن آخر قطعة بسكوت على الترابيزة.',
  category: 'voice',
  seconds: 20,
);

ChallengeOfferV2 _offer({required bool mine, bool revealed = false}) =>
    ChallengeOfferV2(
      revision: 'offer-1',
      status: revealed ? 'revealed' : 'offered',
      level: 'fun',
      loserId: 'loser',
      round: 2,
      mine: mine,
      votesFor: 0,
      votesAgainst: 0,
      eligibleVoters: 1,
      redrawCount: 0,
      pickedSlot: revealed ? 1 : null,
      prompt: revealed ? _prompt : null,
    );

const _capture = bool.fromEnvironment('CAPTURE_CHALLENGE_V2');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('catalog provides 150 unique prompts with 50 in each level', () async {
    final catalog = await ChallengePromptV2.loadCatalog();
    expect(catalog.length, 150);
    expect(catalog.map((item) => item.id).toSet(), hasLength(150));
    expect(catalog.map((item) => item.description).toSet(), hasLength(150));
    for (final level in challengeLevels.keys) {
      final prompts = catalog.where((prompt) => prompt.level == level);
      expect(prompts, hasLength(50));
      expect(prompts.map((prompt) => prompt.category).toSet(), hasLength(5));
    }
  });

  testWidgets(
      'small screen shows three hidden cards and only reveals after choice',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    if (_capture) {
      await tester.runAsync(() async {
        final font = FontLoader('NotoSansArabic')
          ..addFont(
              rootBundle.load('assets/identity/fonts/NotoSansArabic.ttf'));
        await font.load();
      });
    }
    final boundary = GlobalKey();
    final actions = <String>[];
    await tester.pumpWidget(RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme:
            _capture ? ShayebTheme.buildTheme() : ThemeData(fontFamily: 'Ahem'),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: Cafe.night,
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: ChallengeV2Panel(
                offer: _offer(mine: true),
                loserName: 'علي',
                roundResult: 'الجولة ٢ من ٥ • الفايز حسن • الشايب مع علي',
                reducedMotion: true,
                onAction: (op, revision, {slot, approved}) async {
                  actions.add('$op:$revision:$slot');
                  return _offer(mine: true, revealed: true);
                },
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byTooltip('اقلب كارت الحكم 1'), findsOneWidget);
    expect(find.byTooltip('اقلب كارت الحكم 2'), findsOneWidget);
    expect(find.byTooltip('اقلب كارت الحكم 3'), findsOneWidget);
    expect(find.text(_prompt.title), findsNothing);
    final choice = find.byKey(const ValueKey('challenge-slot-1'));
    expect(tester.getSize(choice).width, greaterThanOrEqualTo(48));
    await _save(tester, boundary, 'challenge-hidden-320x568');
    await tester.tap(choice);
    await tester.pumpAndSettle();
    expect(actions, ['choose:offer-1:1']);
    expect(find.text(_prompt.title), findsOneWidget);
    expect(find.text('تخطّي الحكم'), findsOneWidget);
    expect(find.text('بدّل الكروت'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _save(tester, boundary, 'challenge-revealed-320x568');
  });

  testWidgets('spectators see closed cards without a selection action',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: SingleChildScrollView(
              child: ChallengeV2Panel(
        offer: _offer(mine: false),
        loserName: 'علي',
        roundResult: 'الجولة ٢',
        reducedMotion: true,
        onAction: (op, revision, {slot, approved}) async =>
            throw StateError('Spectators may not select a card'),
      ))),
    ));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      final button = tester.widget<TextButton>(
        find.byKey(ValueKey('challenge-slot-$i')),
      );
      expect(button.onPressed, isNull);
    }
    expect(find.text('تخطّي الحكم'), findsNothing);
  });
}

Future<void> _save(WidgetTester tester, GlobalKey boundary, String name) async {
  if (!_capture) return;
  await tester.runAsync(() async {
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 1);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = await Directory('design/production').create(recursive: true);
      await File('${dir.path}/$name.png')
          .writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
