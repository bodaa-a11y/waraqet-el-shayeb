import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'identity_preview/home.dart';
import 'identity_preview/style.dart';
import 'identity_preview/table.dart';

void main() => runApp(const IdentityPreviewApp());

class IdentityPreviewApp extends StatelessWidget {
  const IdentityPreviewApp({super.key, this.screen});

  final String? screen;

  @override
  Widget build(BuildContext context) {
    final initialScreen = screen ?? Uri.base.queryParameters['screen'];

    return MaterialApp(
      title: 'ورقة الشايب',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar', 'EG'),
      supportedLocales: const [Locale('ar', 'EG')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'NotoSansArabic',
        colorScheme: ColorScheme.fromSeed(seedColor: Cafe.wine),
      ),
      home: switch (initialScreen) {
        'table' || 'draw' => IdentityTable(
            startInDrawPhase: initialScreen == 'draw',
            returnScreen: (_) => const IdentityHome(),
          ),
        _ => const IdentityHome(),
      },
    );
  }
}
