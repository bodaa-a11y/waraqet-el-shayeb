# Multi-game implementation and release verification

## Player features

- The Arabic RTL game-selection lobby opens after onboarding. Shayeb retains its existing home, routes, identity, rooms, rules, and challenge catalog. Basra has an original shaded SVG tile. Estimation and Crazy Eights are labeled as upcoming.
- Basra supports two players or four players in opposite-seat partnerships. Players manually select the card they want to play and the floor cards they want to capture. Legal candidates are highlighted, and the confirmation control checks complete, disjoint captures. The hand stays above the bottom safe area while the table scrolls.
- The Egyptian rules use a 52-card deck, four-card batches, rank matches and numerical sums, Jack and Seven of Diamonds sweeps, and the last-capturer rule. Traditional scoring includes 30 for majority with carry on a tie, 10 per Basra, and bonuses for point cards. Simplified scoring awards one point per captured card. Available match targets are 51, 101, 151, and 201. The Egyptian rule reference was [Pagat](https://www.pagat.com/fishing/basra.html).
- The interactive Arabic tutorial practices rank, disjoint sums, Jack, and Seven of Diamonds. Offline bots use three local difficulties and distinct Egyptian personalities with timed thinking and play. Each bot receives its own hand and public information only.
- Basra includes private online rooms, code sharing, a host-controlled deal, turn and capture checks at the server, member-only snapshots, revision checks, Realtime updates, periodic reconciliation, and restoring the most recent room with the same account. Basra reuses the existing player identity and music interface. Voice remains available through the existing Shayeb integration.
- The implementation adds no runtime libraries, paid services, or generative AI.

## Local backend review

- Review `supabase/migrations/20260101000015_basra_rooms.sql` and `supabase/functions/basra/` together. The migration adds a public notification table with membership RLS and a private game-state table. Client snapshots expose only the caller's hand, and only the service role can commit revised state.
- Review the local authentication and Realtime publication settings. After review, apply the migration and enable the Basra Edge Function in a staging project before a two-network rehearsal. The production project and existing Shayeb schema were untouched.
- Locally, two and four simulated authenticated seats each completed a 48-move database-backed Basra round. The tests check join limits, host permissions, hand privacy, illegal turns, replay of the last action, stale writes, and recovering the same floor and revision. Seeded Flutter and Node tests also exercised both scoring modes, and the Flutter engine completed matches to a configured target.
- Physical verification is still needed for install and upgrade, staging Basra on two and four devices, packet loss and cellular/Wi-Fi handoffs, Shayeb Agora audio in both directions, push to talk, token renewal, and radio/music ducking. The Android Debug Bridge found zero devices. The 390 × 844 screenshots were captured from the Flutter renderer with bundled Arabic fonts.

## APK packaging

Android native-library compression preserves the full Agora SDK in the standard builds. Libraries are extracted at install time. The optional trim candidate uses the existing Flutter/Iris SDK while excluding optional Agora video extensions. The native Android voice-only SDK was evaluated as an alternative, and the Flutter/Iris implementation remains in place until a replacement can be validated. The delivered images and audio assets remain intact. Native libraries accounted for most of the baseline size, while compressed WAV effects accounted for little of the package. See [Android JNI packaging](https://developer.android.com/reference/tools/gradle-api/8.5/com/android/build/api/dsl/JniLibsPackaging) and [Agora Flutter application size optimization](https://docs.agora.io/en/realtime-media/rtc/build/optimize-and-operate/app-size-optimization/flutter).

The existing Android release configuration uses a debug certificate for sideload testing. A publishing key and a compatible update signature are required for distribution. Use the standard APK on test devices first and treat the trimmed variant as a voice acceptance build.

## Build and test evidence

- `build/platform_flutter_analyze.log`
- `build/platform_flutter_test.log`
- `build/platform_supabase_test.log`
- `build/platform_firebase_test.log`
- `build/platform_deno_check.log`
- `build/platform-delivery/` contains the APKs and Flutter screenshots.


## Final results

| Check | Result |
| --- | --- |
| Flutter analysis | Clean |
| Flutter regression suite | 61 passing |
| Supabase rules, Edge behavior, migrations and RLS | 36 passing |
| Legacy Firebase engine and security suite | 28 passing |
| Deno static checks for Basra, Shayeb, voice and media | Clean |
| Flutter screenshot capture at 390 × 844 | Passed |
| Standard split release and opt-in Agora trim build | Passed |

| APK | Bytes | MB (decimal) | MiB |
| --- | ---: | ---: | ---: |
| Standard ARM64 | 56,123,580 | 56.12 | 53.52 |
| Standard ARMv7 | 52,318,358 | 52.32 | 49.89 |
| Standard x86-64 | 39,730,406 | 39.73 | 37.89 |
| Optional Agora trim ARM64 | 40,550,457 | 40.55 | 38.67 |

The baseline ARM64 APK was 103,162,575 bytes. Standard packaging reduced it by about 45.6%. ZIP inspection confirmed that the candidate excludes exactly the ten optional video extensions in the build configuration. The Agora RTC core, Flutter wrapper, Iris, AAC, echo cancellation and noise suppression libraries are present. All four APK signatures and ABIs were checked. The SHA-256 values are in `build/platform-delivery/APK_CHECKSUMS.json`.

To reproduce, use `flutter build apk --release --split-per-abi --no-pub`. For the voice acceptance variant, add `--android-project-arg shayebTrimAgoraVideo=true`. The normal build stays above 50 MB until the optional variant passes device voice validation.

The 16 KB page-size x86-64 Android emulator reported a successful install and a cold launch of the first full-SDK release candidate. It disconnected during startup after a splash screenshot was captured. Physical Android install, microphone and two-network verification remain open. No backend deployment, push, or merge took place.

A second emulator run did not finish Android boot within the smoke-test retry window. Final APK gameplay and gameplay video remain unverified.
