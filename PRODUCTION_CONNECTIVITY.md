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
