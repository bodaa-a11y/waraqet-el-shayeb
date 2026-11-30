# Challenge V2 test report

Tested on 2026-11-30 against production Supabase and an isolated Flutter checkout.

## Production multiplayer

- Two independent guest sessions played five full rounds. The test checked 49 dealt cards, manual pairs, legal face-down draws, cumulative scoring, and the last remaining king in each round. Each round also completed its Challenge V2 checks.
- A separate six-player room completed a real round and its challenge. Five other players voted, and the server returned the expected tally.
- A disconnected Realtime client rejoined with the same private hand and scores. The test also received room changes, messages, and reactions.
- The challenge test checked that spectators receive no prompt before selection, someone other than the loser cannot open a card, and both clients see the same revealed prompt and deadline. It also verified redraw, skip, and that revealed challenges did not repeat.
- The [connectivity report](PRODUCTION_CONNECTIVITY.md) documents the earlier production runs with three, four, and five clients.

## Automated checks

| Check | Result |
| --- | --- |
| Flutter analysis | No issues found |
| Flutter tests | 37 passed |
| Supabase engine, SQL and RLS | 28 passed |
| Legacy Firebase compatibility suite | 28 passed |
| Production migration rollout | 00010, 00011 and 00012 applied |
| Android release build | Version 1.3.0+4 built and signed with the same certificate as the previous APK |
| GitHub download | HTTP 200 and a matching SHA-256 digest |
| Android emulator | The published APK installed over the earlier app and reported version 1.3.0+4 |

The Flutter tests exercised 320, 360, 390 and 430 px layouts, including a 25-card hand, RTL, hidden-card semantics, and loser-only selection. The SQL tests also checked that normalized custom prompts cannot duplicate a catalog prompt.

## Downloads and images

- [Android APK](https://github.com/bodaa-a11y/waraqet-el-shayeb/releases/download/v1.3.0-challenge-test/waraqet-el-shayeb-challenge-v2.apk)
- APK source commit `69d90b3db6bc8312ea37bdeadf3ce322b4fcac00`. SHA-256 `a5989d607e81cdbdb568b9695dc203c8878049f0144ae6d49b732f8019bc615b`.
- Flutter-rendered screenshots at 320 × 568 with the production theme and a controlled challenge fixture. [Three closed cards](design/production/challenge-hidden-320x568.png) and [Revealed card](design/production/challenge-revealed-320x568.png).
- [Home and table screenshots](design/production/README.md)

## Verification scope

The hosted acceptance runs used separate authenticated clients through the real Edge Function and Realtime transport. They did not use two physical phones on different networks. Native recording and delivery to WhatsApp or TikTok were not verified on physical hardware.

In the released game, the built-in turn-timeout fallback can still resolve pairs when the timer expires. Regular initial and post-draw player turns were tested with manual discard.
