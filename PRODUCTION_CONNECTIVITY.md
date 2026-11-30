# Production connectivity incident

## Before the fix

The production project `lzmpwjfgrtlypticedic` was healthy and accepted the app's existing public API key. Android's main manifest already requested `android.permission.INTERNET`. Production probes returned the following results:

| Surface | Before |
| --- | --- |
| Auth health | HTTP 200 |
| Guest signup | HTTP 422, `anonymous_provider_disabled` |
| Game and media functions | HTTP 404, `NOT_FOUND` |
| Rooms Data API | HTTP 404, `PGRST205` |
| Hosted migration history | No app migrations applied |

After initial provisioning, a live game could create a room and start the round, but the Edge snapshot returned empty hands. A read-only SQL query confirmed missing `service_role` SELECT grants on the game tables. PostgREST player-side RLS continued to scope private hands by owner. The same query confirmed the Realtime publication contained the room, game, hand and chat tables and had an active replication slot.

## Production changes

- Applied the eight original database migrations, then added migration `20260101000009` for the explicit server-side SELECT grants. The application database and Supabase plan stayed on the same production project.
- Deployed `game` and `media`, enabled anonymous sign-ins and redeployed `game` to report snapshot query failures through the normal sanitized error path.
- Added Flutter connection status, online retry and automatic reconnect with bounded backoff. Reconnection keeps the last rendered public and private state while fresh room, chat and matching round/hand versions load. It reuses the existing Auth session and room membership.
- Restored the obsolete animation test fixtures and wrapped the raw Dart invariant harness in the normal Flutter runner. The harness verifies packaged assets from the repository root.

## Repeat the checks

From the repository root:

```powershell
node scripts/probe_production.mjs
node scripts/smoke_production.mjs --live
flutter analyze
flutter test --concurrency=1
npm.cmd --prefix supabase/tests test
npm.cmd --prefix functions test
```

The production smoke script creates six temporary guest accounts and private rooms, tests two through six game clients, and plays the two-seat match through five rounds. Realtime reconnect checks use an authenticated WebSocket reopened from the same test runner. This is a protocol-level test from one network. Two physical devices on independent networks require a separate acceptance run.

## Verified results

- Live test clients created and joined a private room by code, confirmed the full 49-card deal, manually discarded pairs, drew hidden cards and completed all five rounds with the expected cumulative scores.
- Live Realtime delivered chat, a reaction, a public game version change and only the authenticated subscriber’s private hand update. Closing and reopening the socket with the same guest session preserved the dealt cards and score state.
- Flutter analysis reported no issues. The workspace test run passed 31 tests, including five local identity-preview tests outside the P0 branch. The Supabase suite passed 27 tests and the Firebase compatibility suite passed 28.
- The 58.4 MiB Android test APK installed on the Pixel emulator, resumed its main activity, and had the INTERNET permission granted. Android reports the repository’s debug certificate, which is intended for sideloading tests.
- The test APK was published as a separate GitHub prerelease and its unauthenticated direct download returned HTTP 200. SHA-256: `cde4b11349ba74f2a6b652b37ef4cd0158c6c668e865804eb6d6f4f9c549658f`.
- The production Flutter web UI created a two-seat private lobby and displayed its connected status. A cellular-peer check was arranged separately.
- The public v1.1.0 APK and the P0 test APK have the same Android signing certificate, allowing an in-place update for installs of that published build.
- Live production rooms with 3, 4, 5 and 6 authenticated seats each completed one game round. Expected total points were 3, 6, 10 and 15 respectively.
- Compiled and installed the exact P0 source as a second APK. Its SHA-256 was 197c6bcfe9b326d34bd3567f41e072484874227a0eadd7db729437ca5aa2304d.
- The user reported the APK working. The scheduled two-network game did not yet produce a joined peer in the computer lobby.
