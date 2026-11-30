# ورقة الشايب — V6 Verification & Acceptance Report (`v1.1.0+2`)

## 1. Verified Automated Checks (Observed Outputs)

### A. Backend Engine, PGlite SQL Migrations (1–8), RPCs & RLS (`node --test`)
Command executed:
```powershell
node --test supabase/tests/sql_and_rls.test.mjs supabase/tests/edge_engine_smoke.test.mjs supabase/tests/predeploy_regressions.test.mjs supabase/tests/manual_gameplay_acceptance.test.mjs
```
Observed result: **`26/26 passed`, `0 failed` (`duration_ms 4496.458`)**
- `supabase/tests/edge_engine_smoke.test.mjs` (`6/6`): Full manual-pair rounds across `2..6` players dealing all 49 cards initially (`discarded.length === 0`, `phase === "RESOLVING_INITIAL_PAIRS"`), manual initial pairs + `confirmInitialPairs`, post-draw `RESOLVING_PAIRS` manual removal, `assertRoundInvariants`, room code alphabet.
- `supabase/tests/manual_gameplay_acceptance.test.mjs` (`3/3`):
  - All 49 cards dealt intact (`48` non-Kings + `K:hearts`), `0` auto-discards, `currentPlayerId === null` during `RESOLVING_INITIAL_PAIRS`.
  - Server-authoritative rejections for `rank_mismatch`, `duplicate_card`, `cannot_discard_king`, `card_not_in_hand`, `stale_version`, `pairs_remaining`, `already_confirmed`, `initial_pairs_pending` (draw blocked before initial confirmation), `pair_resolution_pending` (draw blocked until post-draw pair manually discarded).
  - 4-of-a-kind verified requiring two separate `discardPair` calls before `confirmInitialPairs` succeeds.
  - Post-draw newly created pair enters `RESOLVING_PAIRS` keeping `currentPlayerId` on drawer until `discardPair` runs; `autoDrawOnTimeout` resolves `RESOLVING_PAIRS` cleanly.
- `supabase/tests/predeploy_regressions.test.mjs` (`7/7`): Upload size/duration checks, Storage MIME/bucket validation, challenge mode enforcement, internal SQL error masking.
- `supabase/tests/sql_and_rls.test.mjs` (`10/10` in PGlite): Includes `10. Migration 8: Full 2-player online manual-pair round via rpc_commit_round & RLS hand isolation`, verifying `20260101000008_manual_pair_actions.sql` (`start_game`, `discard_pair`, `confirm_initial_pairs`, `draw_card`), idempotency (`alreadyApplied: true` on duplicate `actionId`), private `player_hands` RLS isolation, and completion state `ROUND_COMPLETED`.

### B. Pure Dart Engine & Soft Acoustic WAV Verification (`dart.exe`)
Command executed:
```powershell
dart.exe test\pure_dart_engine_test.dart
```
Observed result: **`ok 1` .. `ok 11` passed (TAP `1..11`, exit code `0`)**
- 49-card deck with single `K:hearts`; manual validation (`hasResolvablePair`, `findFirstPair`, `isValidManualPair`, `removeSpecificPair` two-step 4-of-a-kind removal); N-1..0 scoring & tie-breakers; Arabic nickname/impersonation checks; 30 challenges; JSON contract models; 100 complete manual-pair rounds across `2..6` players; **all 16 soft acoustic WAV files verified with valid RIFF/WAVE headers and 16-bit PCM peak amplitude `<= 0.25`**; Dual Theme/Avatar JPEGs; `GameAnimationCoordinator` states; mobile launcher icon & Manifest checks.

### C. Flutter Static Analyzer (`flutter analyze --no-pub`)
Command executed on all 11 touched/test files (`game_controller.dart`, `sound_service.dart`, `game_table_screen.dart`, `playing_card_widget.dart`, `animated_card_fan.dart`, `dart_rules_engine.dart`, `room_models.dart`, `shayeb_game_bridge.dart`, `manual_pairs_and_audio_test.dart`, `dual_game_themes_test.dart`, `game_visual_effects_test.dart`):
Observed result: **`No issues found! (ran in 2.3s)` (exit code `0`)**

### D. Flutter Widget, RTL UI & Acceptance Tests (`flutter test`)
Command executed after the final code edit:
```powershell
flutter test test\shayeb_engine_and_ui_test.dart test\dual_game_themes_test.dart test\game_visual_effects_test.dart test\manual_pairs_and_audio_test.dart
```
Observed result: **`20/20 passed`, `0 failed` (`+20: All tests passed!`)**
- `test/manual_pairs_and_audio_test.dart`:
  - Audio (`Acceptance #12`): `ShayebSoundService.defaultVolume == 0.12`, `PlayerProfile.soundVolume == 0.12`, `cardSelect` & `kingSuspense` muted (`isEventAudible == false`), legacy `0.78` (`shayeb_sound_vol_schema: 1`) migrated safely to `0.12` (schema bumped to `2`), while quiet user settings (`0.25`) are preserved.
  - UI & Gameplay (`Acceptance #1–#10` at mobile `430x932` & wide `1280x800`): 49 cards dealt initially without auto-removal, draw blocked in initial phase, mismatched card warning (`Key('pair_mismatch_warning')`), King protection, graphical vector checkmarks (`ValueKey('card_match_check_<id>')`) on BOTH selected matching cards, **«نزّل الزوج»** (`Key('btn_discard_pair')`) discarding only the selected 2 cards with discard animation, **«خلصت تنزيل»** (`Key('btn_confirm_initial_pairs')`) once no pairs remain, bots completing Stage 3 automatically, post-draw `RESOLVING_PAIRS` blocking next draw until manual discard and then advancing turn, and final `ROUND_COMPLETED` with 48 discarded cards + `K:hearts` loser.
- `test/shayeb_engine_and_ui_test.dart`, `test/dual_game_themes_test.dart`, `test/game_visual_effects_test.dart`: Theme switching (`ahwaClassic` Figma cafe aesthetic & `nileRoyal`), RTL splash & navigation flows, face-down card secrecy, and responsive `430x932` & `1280x800` layouts with zero overflow exceptions.

### E. Android Release APK (`v1.1.0+2`)
Command executed:
```powershell
flutter build apk --release --dart-define=SUPABASE_URL=https://lzmpwjfgrtlypticedic.supabase.co --dart-define=SUPABASE_ANON_KEY=sb_publishable_xYJ1BQgVUUiEVmLvcE3q2Q_hmmRTBxX
```
Observed result: **`Built build\app\outputs\flutter-apk\app-release.apk (57.8MB)`** (`60,605,939 bytes`).

---

## 2. Acceptance Checklist Summary

| # | Requirement | Status | Verification Scope |
|---|---|---|---|
| 1 | All 49 cards dealt before any pair disappears | Verified | Backend TS (`node --test`), PGlite, Dart & Flutter Widget tests |
| 2 | No human player pairs auto-removed | Verified | Backend TS, Dart simulation, Flutter `GameTableScreen` UI test |
| 3 | Two selected matching cards show vector checkmarks | Verified | Flutter `GameTableScreen` + `PlayingCardWidget` UI test (`card_match_check_<id>`) |
| 4 | Tapping «نزّل الزوج» removes exactly those two cards | Verified | Backend `discardPair` + Flutter UI `btn_discard_pair` test |
| 5 | Selecting different ranks (or King) is rejected | Verified | Backend `rank_mismatch`/`cannot_discard_king` + UI `pair_mismatch_warning` |
| 6 | Four-of-a-kind requires two separate manual removals | Verified | Backend TS + Dart `removeSpecificPair` test |
| 7 | Players cannot draw before initial phase finishes | Verified | Backend `initial_pairs_pending` + Flutter controller/UI test |
| 8 | New pair created after draw requires manual removal | Verified | Backend `RESOLVING_PAIRS` + Flutter controller test |
| 9 | Turn advances cleanly after manual removal | Verified | Backend TS + PGlite + Flutter controller test |
| 10 | Single `K:hearts` remains until loser is determined | Verified | Backend (`2..6` players), Dart (100 rounds), Flutter (2-player UI/controller) |
| 11 | Two real online players complete a full game | Partially Verified (Local DB / Mock Clock) | Full 2-player round verified against PostgreSQL Migrations 1–8, RPCs & RLS in PGlite; **live hosted deployment not run** |
| 12 | Sounds comfortable at default volume & migration | Verified Objectively | Default `0.12`, schema migration, muted `cardSelect`, 16 WAV peaks `<= 0.25` |

---

## 3. Untested Live Scenarios (Explicit Scope Boundary)
1. **Hosted Supabase Deployment (Migration 8 & Edge Function `game`):**
   - Remote DB passwords and `SUPABASE_SERVICE_ROLE_KEY` are intentionally excluded from this environment. Therefore `supabase db push` (applying `20260101000008_manual_pair_actions.sql`) and `supabase functions deploy game` against the hosted project `lzmpwjfgrtlypticedic` were **not** executed against production servers. Local PostgreSQL compatibility was verified in full via PGlite.
2. **Live Two-Device Network Playtest:**
   - Online Realtime synchronization across two physical Android devices over cellular/Wi-Fi networks has **not** been tested live; online round state, RPC locking, idempotency, and RLS isolation were tested locally in PGlite + TypeScript Edge logic.
3. **Subjective Physical Speaker Listening Check:**
   - Objective waveform amplitudes (`peak <= 0.25`), default gain (`0.12`), cooldown throttling (`110ms`), muted `cardSelect`, and preference migration are verified in code and automated tests; subjective listening on physical phone speakers awaits manual APK installation on device.
