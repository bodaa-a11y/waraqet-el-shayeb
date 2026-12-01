# Waraqet El Shayeb identity preview

This is the design review requested before rolling the new identity out to the production screens. The preview runs from `lib/identity_preview.dart` with scripted local game states. The app still enters through `lib/main.dart` for production play.

## Preview changes

- Rebuilt the Arabic RTL home and table views around matte burgundy, copper, cream and dark walnut.
- Drew original SVG navigation artwork, a walnut and felt table, a patterned card back and J, Q and K court illustrations. The Shayeb wears an Egyptian tarboosh.
- Added a private-hand pair suggestion service with stable disjoint groups. The table shows markers at deal time, lets the player select and discard a legal pair and includes hint, sort and expand controls.
- Added a second table state with the draw target, sample turn timer and five indistinguishable card backs. Tapping one slot draws a card and closes the other slots. The online and practice buttons on the home screen lead to these two review states.

## Run the review

From the repository root, run `flutter run -d chrome -t lib/identity_preview.dart`. Open the practice button for initial pairs or the online button for the draw state. The `screen=table` and `screen=draw` query parameters also open these states directly.

The PNGs in this folder are real Flutter web screenshots captured in Chrome at 390 × 844 and 360 × 640 CSS pixels at 2× pixel density. To refresh them from Windows with Node.js 22 or newer and Chrome installed, run:

```powershell
flutter build web --no-web-resources-cdn --no-wasm-dry-run -t lib/identity_preview.dart
node scripts/capture_identity_preview.mjs
```

## Verification

| Check | Result |
| --- | --- |
| Focused Flutter tests | 5 passed. Covered disjoint pairs, three and four matching cards, small-screen initial badges and manual removal, 2–6 player seat rendering, and hidden draw slots. |
| Static analysis of the changed Dart files | Passed with no issues. |
| Full Flutter test suite | 25 tests passed and two existing suites failed to load. The cinematic tests use obsolete widget arguments. The standalone Dart harness resolves an incorrect asset path under the Flutter test runner. |
| Full Flutter analysis | Still reports existing issues, including the obsolete cinematic test arguments. |
| Standalone Dart engine harness | 11 checks passed, including 100 simulated manual-pair rounds across 2–6 players. |
| Local Supabase tests | 26 passed, including private-hand isolation, manual pair actions and complete engine rounds for 2–6 seats. |
| Legacy Firebase rules engine suite | 28 passed, including a simulated five-round match. |

The approval scope here is home and table. The preview uses a sample timer and fixture opponents. The production rollout, interactive tutorial, audio, animation, live multiplayer playthrough, video and release APK are pending.


