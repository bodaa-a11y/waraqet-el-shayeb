import { test, describe, before } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { PGlite } from "@electric-sql/pglite";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const migrationsDir = path.resolve(__dirname, "../migrations");

describe("Supabase PostgreSQL Migrations, RPCs & RLS Test Suite", () => {
  let db;

  const userA = "11111111-1111-4111-8111-111111111111";
  const userB = "22222222-2222-4222-8222-222222222222";
  const userC = "33333333-3333-4333-8333-333333333333";

  before(async () => {
    db = new PGlite();

    // Setup mock Supabase roles and auth schema
    await db.exec(`
      do $$ begin
        if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon; end if;
        if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated; end if;
        if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role; end if;
      end $$;

      create publication supabase_realtime;

      create schema if not exists auth;
      create table if not exists auth.users (
        id uuid primary key,
        email text,
        created_at timestamptz default now()
      );
      insert into auth.users (id, email) values
        ('${userA}', 'userA@example.com'),
        ('${userB}', 'userB@example.com'),
        ('${userC}', 'userC@example.com');

      -- Mock auth.uid() function returning current session context
      create or replace function auth.uid() returns uuid language sql stable as $$
        select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
      $$;

      -- Mock storage schema for bucket creation
      create schema if not exists storage;
      create table if not exists storage.buckets (
        id text primary key,
        name text,
        public boolean default false,
        file_size_limit bigint,
        allowed_mime_types text[]
      );
      create table if not exists storage.objects (
        id uuid primary key default gen_random_uuid(),
        bucket_id text references storage.buckets(id),
        name text,
        owner uuid,
        metadata jsonb default '{}'::jsonb,
        created_at timestamptz default now()
      );
    `);

    // Apply the same ordered migrations used by the hosted project.
    const files = fs.readdirSync(migrationsDir)
      .filter((f) => f.endsWith(".sql"))
      .sort();

    for (const f of files) {
      const sql = fs.readFileSync(path.join(migrationsDir, f), "utf8");
      await db.exec(sql);
    }
  });

  test("Edge Function reads are explicit without widening player grants", async () => {
    const { rows } = await db.query(`
      select
        has_table_privilege('service_role', 'public.player_hands', 'SELECT') as can_read_hand,
        has_table_privilege('service_role', 'public.game_actions', 'SELECT') as can_replay_action,
        has_table_privilege('service_role', 'public.player_hands', 'UPDATE') as can_write_hand,
        has_table_privilege('anon', 'public.player_hands', 'SELECT') as anon_can_read_hand,
        has_table_privilege('authenticated', 'public.game_secrets', 'SELECT') as player_can_read_secrets,
        relrowsecurity as hand_rls
      from pg_class where oid = 'public.player_hands'::regclass
    `);
    assert.deepEqual(rows[0], {
      can_read_hand: true, can_replay_action: true, can_write_hand: false,
      anon_can_read_hand: false, player_can_read_secrets: false, hand_rls: true,
    });
  });

  test("1. Profiles: Can save player profile and enforce nickname rules", async () => {
    // Valid profile
    const res = await db.query(
      `select public.rpc_save_profile($1) as val`,
      [JSON.stringify({ uid: userA, nickname: "المعلم أحمد", avatarId: "avatar_1" })]
    );
    assert.equal(res.rows[0].val.ok, true);

    // Profile exists in table
    const check = await db.query(`select nickname, avatar_id from public.profiles where id = $1`, [userA]);
    assert.equal(check.rows[0].nickname, "المعلم أحمد");
    assert.equal(check.rows[0].avatar_id, "avatar_1");

    // Rejects forbidden system nickname
    await assert.rejects(
      async () => {
        await db.query(`select public.rpc_save_profile($1)`, [
          JSON.stringify({ uid: userA, nickname: "admin" })
        ]);
      },
      /الاسم ده محجوز للنظام/
    );
  });

  test("2. Rooms: Create private room, join with valid code, reject join without code", async () => {
    // Player A creates private room
    const createRes = await db.query(`select public.rpc_create_room($1) as val`, [
      JSON.stringify({
        uid: userA,
        nickname: "المعلم أحمد",
        avatarId: "avatar_1",
        code: "SH7K29",
        title: "قعدة المعلم",
        maxPlayers: 3,
        totalRounds: 3,
        visibility: "private"
      })
    ]);
    const { roomId, code } = createRes.rows[0].val;
    assert.equal(code, "SH7K29");
    assert.ok(roomId);

    // Player B attempts to join private room using ONLY roomId without code -> rejected
    await assert.rejects(
      async () => {
        await db.query(`select public.rpc_join_room($1)`, [
          JSON.stringify({
            uid: userB,
            roomId: roomId,
            code: "",
            nickname: "كريم",
            avatarId: "avatar_2"
          })
        ]);
      },
      /القعدة الخاصة لازم تدخلها بالكود/
    );

    // Player B joins with correct code -> succeeds
    const joinRes = await db.query(`select public.rpc_join_room($1) as val`, [
      JSON.stringify({
        uid: userB,
        code: "SH7K29",
        nickname: "كريم",
        avatarId: "avatar_2"
      })
    ]);
    assert.equal(joinRes.rows[0].val.roomId, roomId);

    // Both players appear in room_players
    const players = await db.query(
      `select user_id, nickname, seat, ready from public.room_players where room_id = $1 order by seat`,
      [roomId]
    );
    assert.equal(players.rows.length, 2);
    assert.equal(players.rows[0].user_id, userA);
    assert.equal(players.rows[0].ready, true); // host starts ready
    assert.equal(players.rows[1].user_id, userB);
    assert.equal(players.rows[1].ready, false);
  });

  test("3. Readiness & Start Game validation", async () => {
    const roomRow = await db.query(`select id from public.rooms where code = 'SH7K29'`);
    const roomId = roomRow.rows[0].id;

    // Player B marks ready
    await db.query(`select public.rpc_set_ready($1)`, [
      JSON.stringify({ uid: userB, roomId, ready: true })
    ]);

    const pB = await db.query(`select ready from public.room_players where room_id = $1 and user_id = $2`, [roomId, userB]);
    assert.equal(pB.rows[0].ready, true);

    // Host A starts game via commit
    const actionId = "start_action_001";
    const commitRes = await db.query(`select public.rpc_commit_round($1) as val`, [
      JSON.stringify({
        uid: userA,
        roomId,
        actionType: "start_game",
        actionId,
        playerOrder: [userA, userB],
        expectedRoundVersion: null,
        round: {
          roundId: "round_test_1",
          roundNumber: 1,
          version: 0,
          status: "playing",
          publicState: { turnNumber: 0, currentPlayerId: userA, drawTargetId: userB },
          secretState: { dummy: true },
          hands: {
            [userA]: [{ id: "c1", suit: "hearts", rank: "A" }],
            [userB]: [{ id: "c2", suit: "diamonds", rank: "A" }]
          }
        },
        newDiscards: [],
        messages: [{ text: "اللعبة بدأت!", eventType: "match_started" }],
        completion: null,
        result: { ok: true }
      })
    ]);
    assert.equal(commitRes.rows[0].val.ok, true);

    // Idempotency: repeating same actionId returns previous result
    const repeatRes = await db.query(`select public.rpc_commit_round($1) as val`, [
      JSON.stringify({
        uid: userA,
        roomId,
        actionType: "start_game",
        actionId,
        playerOrder: [userA, userB],
        round: { roundId: "round_test_1", roundNumber: 1, version: 0, status: "playing", publicState: {}, secretState: {}, hands: {} }
      })
    ]);
    assert.equal(repeatRes.rows[0].val.alreadyApplied, true);
  });

  test("4. RLS Hand Privacy: Player A cannot read Player B's hand", async () => {
    const roomRow = await db.query(`select id from public.rooms where code = 'SH7K29'`);
    const roomId = roomRow.rows[0].id;

    await db.exec(`set role authenticated; set "request.jwt.claim.sub" = '${userA}';`);
    try {
      // Player A reads their own hand -> 1 card
      const myHand = await db.query(`select * from public.player_hands where room_id = $1 and user_id = $2`, [roomId, userA]);
      assert.equal(myHand.rows.length, 1);
      assert.equal(myHand.rows[0].cards[0].id, "c1");

      // Player A tries to query Player B's hand -> RLS returns 0 rows!
      const opponentHand = await db.query(`select * from public.player_hands where room_id = $1 and user_id = $2`, [roomId, userB]);
      assert.equal(opponentHand.rows.length, 0);
    } finally {
      await db.exec(`reset role; reset "request.jwt.claim.sub";`);
    }
  });

  test("5. Chat: Player can send message; rate limiting and system impersonation blocked", async () => {
    const roomRow = await db.query(`select id from public.rooms where code = 'SH7K29'`);
    const roomId = roomRow.rows[0].id;

    // Valid message
    const msgRes = await db.query(`select public.rpc_send_chat($1) as val`, [
      JSON.stringify({ uid: userA, roomId, text: "مساء الخير يا رجالة!", type: "user" })
    ]);
    assert.ok(msgRes.rows[0].val.messageId);

    // Rapid spam within 750ms -> rejected with rate limit
    await assert.rejects(
      async () => {
        await db.query(`select public.rpc_send_chat($1)`, [
          JSON.stringify({ uid: userA, roomId, text: "سبام سريع", type: "user" })
        ]);
      },
      /بالراحة يا معلم، استنى لحظة بين الرسايل/
    );

    // Client attempting to send forged type='system' message -> rejected
    await assert.rejects(
      async () => {
        await db.query(`select public.rpc_send_chat($1)`, [
          JSON.stringify({ uid: userA, roomId, text: "تزوير نظام", type: "system" })
        ]);
      },
      /نوع الرسالة غير متاح/
    );
  });

  test("6. Challenges: 30 challenges seeded and assignable", async () => {
    const countRes = await db.query(`select count(*) from public.challenges where enabled = true`);
    assert.equal(Number(countRes.rows[0].count), 30);
  });

  test("7. Discarded pairs RLS, blocked client mutations, stats/leaderboard & rematch cleanup", async () => {
    const createRes = await db.query(`select public.rpc_create_room($1) as val`, [
      JSON.stringify({
        uid: userA,
        nickname: "المعلم أحمد",
        avatarId: "avatar_1",
        code: "LB1RND",
        title: "قعدة الحسم",
        maxPlayers: 2,
        totalRounds: 1,
        challengeMode: "every_round",
        visibility: "private"
      })
    ]);
    const roomId = createRes.rows[0].val.roomId;

    await db.query(`select public.rpc_join_room($1)`, [
      JSON.stringify({ uid: userB, code: "LB1RND", nickname: "كريم", avatarId: "avatar_2" })
    ]);
    await db.query(`select public.rpc_set_ready($1)`, [
      JSON.stringify({ uid: userB, roomId, ready: true })
    ]);

    // Start round 1 with an initial discarded pair
    await db.query(`select public.rpc_commit_round($1)`, [
      JSON.stringify({
        uid: userA,
        roomId,
        actionType: "start_game",
        actionId: "lb_start_01",
        playerOrder: [userA, userB],
        expectedRoundVersion: null,
        round: {
          roundId: "round_lb_1",
          roundNumber: 1,
          version: 0,
          status: "playing",
          publicState: { turnNumber: 0, currentPlayerId: userA, drawTargetId: userB },
          secretState: { id: "round_lb_1", version: 0 },
          hands: {
            [userA]: [{ id: "8S", suit: "spades", rank: "8" }],
            [userB]: [{ id: "KH", suit: "hearts", rank: "K", isShayeb: true }]
          }
        },
        newDiscards: [
          {
            turnNumber: 0,
            userId: null,
            cards: [{ id: "7H", suit: "hearts", rank: "7" }, { id: "7D", suit: "diamonds", rank: "7" }]
          }
        ],
        messages: [],
        completion: null,
        result: { ok: true }
      })
    ]);

    // During active round: discarded_pairs hidden, game_secrets/chat insert/stats update blocked
    await db.exec(`set role authenticated; set "request.jwt.claim.sub" = '${userA}';`);
    try {
      const hiddenDiscards = await db.query(
        `select * from public.discarded_pairs where room_id = $1`,
        [roomId]
      );
      assert.equal(hiddenDiscards.rows.length, 0);

      await assert.rejects(
        () => db.query(`select * from public.game_secrets where room_id = $1`, [roomId]),
        /permission denied/
      );
      await assert.rejects(
        () => db.query(
          `insert into public.chat_messages (room_id, sender_id, sender_nickname, sender_avatar, type, text)
           values ($1, $2, 'مخترق', 'avatar_1', 'system', 'فوز وهمي')`,
          [roomId, userA]
        ),
        /permission denied/
      );
      await assert.rejects(
        () => db.query(`update public.profiles set total_points = 9999 where id = $1`, [userA]),
        /permission denied/
      );
    } finally {
      await db.exec(`reset role; reset "request.jwt.claim.sub";`);
    }

    // Complete round 1 (which also finishes the 1-round match)
    const finRes = await db.query(`select public.rpc_commit_round($1) as val`, [
      JSON.stringify({
        uid: userA,
        roomId,
        actionType: "draw_card",
        actionId: "lb_draw_fin",
        playerOrder: null,
        expectedRoundVersion: 0,
        round: {
          roundId: "round_lb_1",
          roundNumber: 1,
          version: 1,
          status: "finished",
          publicState: { turnNumber: 1, status: "finished", loserId: userB, finishOrder: [userA, userB] },
          secretState: { id: "round_lb_1", version: 1, status: "finished" },
          hands: {
            [userA]: [],
            [userB]: [{ id: "KH", suit: "hearts", rank: "K", isShayeb: true }]
          }
        },
        newDiscards: [
          {
            turnNumber: 1,
            userId: userA,
            cards: [{ id: "8S", suit: "spades", rank: "8" }, { id: "8C", suit: "clubs", rank: "8" }]
          }
        ],
        messages: [],
        completion: {
          loserId: userB,
          winnerId: userA,
          finishOrder: [userA, userB],
          points: { [userA]: 10, [userB]: 0 }
        },
        result: { applied: true, roundFinished: true }
      })
    ]);
    assert.equal(finRes.rows[0].val.matchOver, true);
    assert.ok(finRes.rows[0].val.instanceId);

    // Verify challenge auto-assignment & lifetime stats updates
    const assignRows = await db.query(
      `select loser_id, status from public.challenge_assignments where room_id = $1`,
      [roomId]
    );
    assert.equal(assignRows.rows.length, 1);
    assert.equal(assignRows.rows[0].loser_id, userB);
    assert.equal(assignRows.rows[0].status, "pending");

    const profRows = await db.query(
      `select id, games_played, rounds_played, rounds_won, rounds_lost, matches_won, total_points
         from public.profiles where id in ($1, $2) order by total_points desc`,
      [userA, userB]
    );
    assert.equal(profRows.rows[0].id, userA);
    assert.equal(profRows.rows[0].games_played, 1);
    assert.equal(profRows.rows[0].rounds_played, 1);
    assert.equal(profRows.rows[0].matches_won, 1);
    assert.equal(profRows.rows[0].total_points, 10);
    assert.equal(profRows.rows[1].id, userB);
    assert.equal(profRows.rows[1].rounds_lost, 1);

    // After round finishes: authenticated player sees discarded_pairs & full leaderboard view
    await db.exec(`set role authenticated; set "request.jwt.claim.sub" = '${userB}';`);
    try {
      const revealedDiscards = await db.query(
        `select turn_number from public.discarded_pairs where room_id = $1 order by turn_number`,
        [roomId]
      );
      assert.equal(revealedDiscards.rows.length, 2);

      const board = await db.query(`select id, total_points, rank from public.leaderboard order by rank`);
      assert.equal(board.rows.length, 2);
      assert.equal(board.rows[0].id, userA);
      assert.equal(board.rows[0].total_points, 10);
    } finally {
      await db.exec(`reset role; reset "request.jwt.claim.sub";`);
    }

    // Rematch clears stale hands/state/secrets and increments match_number
    const rematchRes = await db.query(`select public.rpc_restart_match($1) as val`, [
      JSON.stringify({ uid: userA, roomId })
    ]);
    assert.equal(rematchRes.rows[0].val.ok, true);

    const roomAfter = await db.query(`select status, round_number, match_number from public.rooms where id = $1`, [roomId]);
    assert.equal(roomAfter.rows[0].status, "waiting");
    assert.equal(roomAfter.rows[0].round_number, 0);
    assert.equal(roomAfter.rows[0].match_number, 2);

    const leftoverHands = await db.query(`select count(*) from public.player_hands where room_id = $1`, [roomId]);
    const leftoverStates = await db.query(`select count(*) from public.game_states where room_id = $1`, [roomId]);
    const leftoverSecrets = await db.query(`select count(*) from public.game_secrets where room_id = $1`, [roomId]);
    assert.equal(Number(leftoverHands.rows[0].count), 0);
    assert.equal(Number(leftoverStates.rows[0].count), 0);
    assert.equal(Number(leftoverSecrets.rows[0].count), 0);
  });

  test("8. Pre-deploy Migration 7: Challenge mode enforcement & loser-only action", async () => {
    // A. Disabled challenge_mode blocks rpc_assign_challenge
    const disCreate = await db.query(`select public.rpc_create_room($1) as val`, [
      JSON.stringify({
        uid: userA, nickname: "أحمد", avatarId: "avatar_1",
        code: "CHDIS1", maxPlayers: 2, totalRounds: 1, challengeMode: "disabled"
      })
    ]);
    const disRoomId = disCreate.rows[0].val.roomId;
    await db.query(`select public.rpc_join_room($1)`, [
      JSON.stringify({ uid: userB, code: "CHDIS1", nickname: "كريم", avatarId: "avatar_2" })
    ]);
    await db.query(`select public.rpc_set_ready($1)`, [
      JSON.stringify({ uid: userB, roomId: disRoomId, ready: true })
    ]);
    await db.query(`select public.rpc_commit_round($1)`, [
      JSON.stringify({
        uid: userA, roomId: disRoomId, actionType: "start_game", actionId: "dis_start_action_01",
        playerOrder: [userA, userB], expectedRoundVersion: null,
        round: {
          roundId: "r_dis_1", roundNumber: 1, version: 1, status: "finished",
          publicState: { status: "finished", loserId: userB, finishOrder: [userA, userB] },
          secretState: { id: "r_dis_1", status: "finished" },
          hands: { [userA]: [], [userB]: [] }
        },
        newDiscards: [], messages: [],
        completion: { loserId: userB, winnerId: userA, finishOrder: [userA, userB], points: { [userA]: 5, [userB]: 0 } }
      })
    ]);
    await assert.rejects(
      () => db.query(`select public.rpc_assign_challenge($1)`, [JSON.stringify({ uid: userA, roomId: disRoomId })]),
      /نظام الأحكام مقفول في القعدة دي دلوقتي/
    );

    // B. end_of_match blocks mid-match rpc_assign_challenge while status = round_results
    const eomCreate = await db.query(`select public.rpc_create_room($1) as val`, [
      JSON.stringify({
        uid: userA, nickname: "أحمد", avatarId: "avatar_1",
        code: "CHEOM1", maxPlayers: 2, totalRounds: 3, challengeMode: "end_of_match"
      })
    ]);
    const eomRoomId = eomCreate.rows[0].val.roomId;
    await db.query(`select public.rpc_join_room($1)`, [
      JSON.stringify({ uid: userB, code: "CHEOM1", nickname: "كريم", avatarId: "avatar_2" })
    ]);
    await db.query(`select public.rpc_set_ready($1)`, [
      JSON.stringify({ uid: userB, roomId: eomRoomId, ready: true })
    ]);
    await db.query(`select public.rpc_commit_round($1)`, [
      JSON.stringify({
        uid: userA, roomId: eomRoomId, actionType: "start_game", actionId: "eom_start_action_01",
        playerOrder: [userA, userB], expectedRoundVersion: null,
        round: {
          roundId: "r_eom_1", roundNumber: 1, version: 1, status: "finished",
          publicState: { status: "finished", loserId: userB, finishOrder: [userA, userB] },
          secretState: { id: "r_eom_1", status: "finished" },
          hands: { [userA]: [], [userB]: [] }
        },
        newDiscards: [], messages: [],
        completion: { loserId: userB, winnerId: userA, finishOrder: [userA, userB], points: { [userA]: 5, [userB]: 0 } }
      })
    ]);
    await assert.rejects(
      () => db.query(`select public.rpc_assign_challenge($1)`, [JSON.stringify({ uid: userA, roomId: eomRoomId })]),
      /نظام الأحكام مقفول في القعدة دي دلوقتي/
    );

    // C. Host cannot override or complete loser's challenge
    const losCreate = await db.query(`select public.rpc_create_room($1) as val`, [
      JSON.stringify({
        uid: userA, nickname: "أحمد", avatarId: "avatar_1",
        code: "CHLOS1", maxPlayers: 2, totalRounds: 1, challengeMode: "every_round"
      })
    ]);
    const losRoomId = losCreate.rows[0].val.roomId;
    await db.query(`select public.rpc_join_room($1)`, [
      JSON.stringify({ uid: userB, code: "CHLOS1", nickname: "كريم", avatarId: "avatar_2" })
    ]);
    await db.query(`select public.rpc_set_ready($1)`, [
      JSON.stringify({ uid: userB, roomId: losRoomId, ready: true })
    ]);
    await db.query(`select public.rpc_commit_round($1)`, [
      JSON.stringify({
        uid: userA, roomId: losRoomId, actionType: "start_game", actionId: "los_start_action_01",
        playerOrder: [userA, userB], expectedRoundVersion: null,
        round: {
          roundId: "r_los_1", roundNumber: 1, version: 1, status: "finished",
          publicState: { status: "finished", loserId: userB, finishOrder: [userA, userB] },
          secretState: { id: "r_los_1", status: "finished" },
          hands: { [userA]: [], [userB]: [] }
        },
        newDiscards: [], messages: [],
        completion: { loserId: userB, winnerId: userA, finishOrder: [userA, userB], points: { [userA]: 5, [userB]: 0 } }
      })
    ]);

    await assert.rejects(
      () => db.query(`select public.rpc_challenge_action($1)`, [
        JSON.stringify({ uid: userA, roomId: losRoomId, action: "complete", proofText: "تجاوز المضيف" })
      ]),
      /اللاعب اللي لبس الشايب بس هو اللي ينفذ أو يغير الحكم/
    );

    const loserRes = await db.query(`select public.rpc_challenge_action($1) as val`, [
      JSON.stringify({ uid: userB, roomId: losRoomId, action: "complete", proofText: "نفذته بنفسي" })
    ]);
    assert.equal(loserRes.rows[0].val.status, "completed");
  });

  test("9. Pre-deploy Migration 7: Storage metadata verification & 7-day media retention", async () => {
    const medCreate = await db.query(`select public.rpc_create_room($1) as val`, [
      JSON.stringify({
        uid: userA, nickname: "أحمد", avatarId: "avatar_1",
        code: "MED7D1", maxPlayers: 2, totalRounds: 1
      })
    ]);
    const roomId = medCreate.rows[0].val.roomId;
    await db.query(`select public.rpc_join_room($1)`, [
      JSON.stringify({ uid: userB, code: "MED7D1", nickname: "كريم", avatarId: "avatar_2" })
    ]);

    const goodPath = `${roomId}/${userB}/11111111-2222-4333-8444-555555555555.webp`;
    const spoofMimePath = `${roomId}/${userB}/22222222-3333-4444-8555-666666666666.png`;

    await db.query(
      `insert into storage.objects (bucket_id, name, owner, metadata) values
       ('shayeb-media', $1, $3, '{"size": 12000, "mimetype": "image/webp"}'::jsonb),
       ('shayeb-media', $2, $3, '{"size": 12000, "mimetype": "image/webp"}'::jsonb)`,
      [goodPath, spoofMimePath, userB]
    );

    // Rejects mismatched Storage metadata MIME
    await assert.rejects(
      () => db.query(`select public.rpc_attach_media($1)`, [
        JSON.stringify({
          uid: userB, roomId, kind: "image", bucket: "shayeb-media",
          path: spoofMimePath, mimeType: "image/png", sizeBytes: 12000
        })
      ]),
      /بيانات الملف الفعلية لا تطابق المطلوب/
    );

    // Rejects wrong bucket
    await assert.rejects(
      () => db.query(`select public.rpc_attach_media($1)`, [
        JSON.stringify({
          uid: userB, roomId, kind: "image", bucket: "other-bucket",
          path: goodPath, mimeType: "image/webp", sizeBytes: 12000
        })
      ]),
      /مسار الملف غير مسموح/
    );

    // Succeeds when bucket, path, and real Storage metadata match
    const attachRes = await db.query(`select public.rpc_attach_media($1) as val`, [
      JSON.stringify({
        uid: userB, roomId, kind: "image", bucket: "shayeb-media",
        path: goodPath, mimeType: "image/webp", sizeBytes: 12000
      })
    ]);
    const mediaId = attachRes.rows[0].val.mediaId;
    assert.ok(mediaId);

    const mediaRow = await db.query(
      `select expires_at > now() + interval '6 days' as retained from public.media_attachments where id = $1`,
      [mediaId]
    );
    assert.equal(mediaRow.rows[0].retained, true);

    const evMsgs = await db.query(
      `select type, media_id from public.chat_messages where room_id = $1 and media_id = $2`,
      [roomId, mediaId]
    );
    assert.equal(evMsgs.rows.length, 1);
    assert.equal(evMsgs.rows[0].type, "evidence");

    // Closing the room does NOT mark media expired early
    await db.query(`update public.rooms set status = 'closed' where id = $1`, [roomId]);
    const notExpired = await db.query(`select public.rpc_list_expired_media('{}'::jsonb) as val`);
    assert.equal(notExpired.rows[0].val.length, 0);

    // Once expires_at passes, rpc_list_expired_media returns it
    await db.query(`update public.media_attachments set expires_at = now() - interval '1 hour' where id = $1`, [mediaId]);
    const expired = await db.query(`select public.rpc_list_expired_media('{}'::jsonb) as val`);
    assert.equal(expired.rows[0].val.length, 1);
    assert.equal(expired.rows[0].val[0].id, mediaId);
  });

  test("10. Migration 8: Full 2-player online manual-pair round via rpc_commit_round & RLS hand isolation", async () => {
    const engine = await import("../functions/_shared/engine/index.ts");
    const createRes = await db.query(`select public.rpc_create_room($1) as val`, [
      JSON.stringify({
        uid: userA,
        nickname: "المعلم أ",
        avatarId: "avatar_1",
        code: "ONL2P8",
        title: "قعدة أونلاين كاملة",
        maxPlayers: 2,
        totalRounds: 1,
        challengeMode: "every_round",
        visibility: "private",
      }),
    ]);
    const roomId = createRes.rows[0].val.roomId;

    await db.query(`select public.rpc_join_room($1)`, [
      JSON.stringify({ uid: userB, code: "ONL2P8", nickname: "اللاعب ب", avatarId: "avatar_2" }),
    ]);
    await db.query(`select public.rpc_set_ready($1)`, [
      JSON.stringify({ uid: userB, roomId, ready: true }),
    ]);

    let s = 424242;
    const rand = (max) => {
      s = (s * 1664525 + 1013904223) >>> 0;
      return s % max;
    };

    const playerOrder = [userA, userB];
    let round = engine.makeRound(playerOrder, {
      roundNumber: 1,
      direction: "clockwise",
      turnTimerSeconds: 45,
      rand,
    });
    assert.equal(round.phase, "RESOLVING_INITIAL_PAIRS");

    const commitAction = async ({ uid, actionType, actionId, expectedVersion, nextRound, prevDiscardLen }) => {
      const pub = engine.publicView(nextRound);
      const newCards = nextRound.discarded.slice(prevDiscardLen);
      const newDiscards = [];
      for (let i = 0; i < newCards.length; i += 2) {
        newDiscards.push({
          turnNumber: nextRound.turnNumber,
          userId: uid,
          cards: [newCards[i], newCards[i + 1]],
        });
      }
      const completion =
        nextRound.status === "finished" && nextRound.loserId
          ? {
              loserId: nextRound.loserId,
              winnerId: nextRound.finishOrder[0] || null,
              finishOrder: nextRound.finishOrder,
              points: engine.roundPoints(nextRound.finishOrder),
            }
          : null;
      const res = await db.query(`select public.rpc_commit_round($1) as val`, [
        JSON.stringify({
          uid,
          roomId,
          actionType,
          actionId,
          playerOrder: actionType === "start_game" ? playerOrder : null,
          expectedRoundVersion: expectedVersion,
          round: {
            roundId: nextRound.id,
            roundNumber: 1,
            version: nextRound.version,
            status: nextRound.status,
            publicState: pub,
            secretState: nextRound,
            hands: nextRound.hands,
          },
          newDiscards,
          messages: [],
          completion,
          result: { applied: true, alreadyApplied: false, version: nextRound.version, phase: nextRound.phase },
        }),
      ]);
      return res.rows[0].val;
    };

    await commitAction({
      uid: userA,
      actionType: "start_game",
      actionId: "onl_start_1",
      expectedVersion: null,
      nextRound: round,
      prevDiscardLen: 0,
    });

    // Verify RLS: userA can only see their own private hand, never userB's hand
    await db.exec(`set role authenticated; set "request.jwt.claim.sub" = '${userA}';`);
    try {
      const visibleHands = await db.query(
        `select user_id, jsonb_array_length(cards) as cnt from public.player_hands where room_id = $1`,
        [roomId],
      );
      assert.equal(visibleHands.rows.length, 1);
      assert.equal(visibleHands.rows[0].user_id, userA);
      assert.equal(Number(visibleHands.rows[0].cnt), round.hands[userA].length);
    } finally {
      await db.exec(`reset role; reset "request.jwt.claim.sub";`);
    }

    let step = 0;
    let verifiedIdempotency = false;
    for (const pid of playerOrder) {
      while (engine.hasResolvablePair(round.hands[pid])) {
        const pair = engine.findFirstPairCardIds(round.hands[pid]);
        const prevVer = round.version;
        const prevLen = round.discarded.length;
        round = engine.discardPair(round, { actorId: pid, cardIds: pair, expectedVersion: prevVer });
        const actId = `onl_dp_${step++}`;
        const commitVal = await commitAction({
          uid: pid,
          actionType: "discard_pair",
          actionId: actId,
          expectedVersion: prevVer,
          nextRound: round,
          prevDiscardLen: prevLen,
        });
        assert.equal(commitVal.applied, true);
        if (!verifiedIdempotency) {
          const dupVal = await commitAction({
            uid: pid,
            actionType: "discard_pair",
            actionId: actId,
            expectedVersion: prevVer,
            nextRound: round,
            prevDiscardLen: prevLen,
          });
          assert.equal(dupVal.alreadyApplied, true);
          assert.equal(dupVal.applied, false);
          verifiedIdempotency = true;
        }
      }
      const prevVer = round.version;
      const prevLen = round.discarded.length;
      round = engine.confirmInitialPairs(round, { actorId: pid, expectedVersion: prevVer });
      await commitAction({
        uid: pid,
        actionType: "confirm_initial_pairs",
        actionId: `onl_confirm_${step++}`,
        expectedVersion: prevVer,
        nextRound: round,
        prevDiscardLen: prevLen,
      });
    }

    assert.ok(verifiedIdempotency, "at least one manual initial pair must have tested idempotency");
    let guard = 0;
    while (round.status === "playing" && guard++ < 1000) {
      if (round.phase === "RESOLVING_PAIRS" && round.pendingPairPlayerId) {
        const pid = round.pendingPairPlayerId;
        const pair = engine.findFirstPairCardIds(round.hands[pid]);
        const prevVer = round.version;
        const prevLen = round.discarded.length;
        round = engine.discardPair(round, { actorId: pid, cardIds: pair, expectedVersion: prevVer });
        await commitAction({
          uid: pid,
          actionType: "discard_pair",
          actionId: `onl_post_${step++}`,
          expectedVersion: prevVer,
          nextRound: round,
          prevDiscardLen: prevLen,
        });
      } else {
        const actor = round.currentPlayerId;
        const target = engine.publicView(round).drawTargetId;
        const cardIndex = rand(round.hands[target].length);
        const prevVer = round.version;
        const prevLen = round.discarded.length;
        round = engine.drawCard(round, { actorId: actor, cardIndex, expectedVersion: prevVer });
        await commitAction({
          uid: actor,
          actionType: "draw_card",
          actionId: `onl_draw_${step++}`,
          expectedVersion: prevVer,
          nextRound: round,
          prevDiscardLen: prevLen,
        });
      }
    }

    assert.equal(round.status, "finished");
    assert.ok(round.loserId === userA || round.loserId === userB);
    const gsFinal = await db.query(
      `select status, (public_state->>'phase') as phase from public.game_states where room_id = $1`,
      [roomId],
    );
    assert.equal(gsFinal.rows[0].status, "finished");
    assert.equal(gsFinal.rows[0].phase, "ROUND_COMPLETED");
  });
  test("Challenge V2 keeps cards hidden, enforces consent actions and preserves five fresh rounds", async () => {
    const catalog = await db.query(`
      select level, count(*)::int as num, count(distinct description)::int as unique_prompts
      from private.challenge_v2_catalog group by level order by level
    `);
    assert.deepEqual(catalog.rows, ["awkward", "bold", "fun"].map((level) => ({
      level, num: 50, unique_prompts: 50,
    })));
    const privileges = await db.query(`
      select has_function_privilege('authenticated','public.rpc_challenge_v2(jsonb)','execute') as player,
             has_function_privilege('service_role','public.rpc_challenge_v2(jsonb)','execute') as edge,
             has_table_privilege('authenticated','private.challenge_v2_offers','select') as private_offers
    `);
    assert.equal(privileges.rows[0].player, false);
    assert.equal(privileges.rows[0].edge, true);
    assert.equal(privileges.rows[0].private_offers, false);

    async function rpc(name, payload) {
      const result = await db.query(`select public.${name}($1::jsonb) as val`, [JSON.stringify(payload)]);
      return result.rows[0].val;
    }
    const { roomId } = await rpc("rpc_create_room_v2", {
      uid: userA, nickname: "معلم التحدي", code: "WVRV22", maxPlayers: 2,
      totalRounds: 5, challengeLevel: "bold", challengeMode: "every_round",
      customChallenges: [{title: "اختراع القعدة", description: "اعمل إعلان كوميدي للكرسي", seconds: 15}],
    });
    await rpc("rpc_join_room", { uid: userB, roomId, code: "WVRV22", nickname: "صاحب القعدة" });
    const roomInfo = await db.query(`
      select r.challenge_mode, r.challenge_v2_level, c.title
      from public.rooms r join private.challenge_v2_custom c on c.room_id=r.id
      where r.id=$1
    `, [roomId]);
    assert.deepEqual(roomInfo.rows[0], {
      challenge_mode: "disabled", challenge_v2_level: "bold", title: "اختراع القعدة",
    });


    const copied = (await db.query(
      "select description from private.challenge_v2_catalog where level='bold' order by id limit 1"
    )).rows[0].description.replaceAll(' ', '  ');
    await db.query(
      "insert into private.challenge_v2_custom(room_id,title,description,seconds) values($1,'حكم مكرر',$2,15)",
      [roomId, copied]
    );

    const act = (uid, op = "read", revision, extra) =>
      rpc("rpc_challenge_v2", { uid, roomId, op, revision, ...extra });

    assert.deepEqual(await act(userA), { active: false });
    await assert.rejects(() => act(userC), /مش عضو/);

    for (let round = 1; round <= 5; round++) {
      await db.query(`
        update public.rooms set status=$1, last_loser_id=$2, round_number=$3 where id=$4
      `, [round === 5 ? "finished" : "round_results", userB, round, roomId]);
      const first = await act(userB);
      const spectator = await act(userA);
      assert.equal(first.round, round);
      assert.equal(first.mine, true);
      assert.equal(spectator.mine, false);
      assert.equal(spectator.revision, first.revision);
      assert.equal(first.challenge, null);
      assert.equal(first.pickedSlot, null);
      assert.equal(first.slots, undefined);
      await assert.rejects(() => act(userA, "choose", first.revision, {slot: 0}), /صاحب الحكم/);

      const swap1 = await act(userB, "redraw", first.revision);
      const swap2 = await act(userB, "redraw", swap1.revision);
      assert.notEqual(swap2.revision, first.revision);
      await assert.rejects(() => act(userB, "choose", first.revision, {slot: 0}), /اتغيّرت/);
      await assert.rejects(() => act(userB, "redraw", swap2.revision), /مش متاحة/);
      const chosen = await act(userB, "choose", swap2.revision, {slot: 1});
      assert.equal(chosen.status, "revealed");
      assert.equal(chosen.pickedSlot, 1);
      assert.ok(chosen.challenge.title);
      assert.deepEqual((await act(userA)).challenge, chosen.challenge);
      if (round === 1) {
        const running = await act(userB, "timer", swap2.revision);
        assert.ok(Date.parse(running.deadline) > Date.now());
        assert.equal((await act(userA)).deadline, running.deadline);
        const vote = await act(userB, "submit", swap2.revision);
        assert.equal(vote.status, "voting");
        await assert.rejects(() => act(userB, "vote", swap2.revision, {approved: true}), /مش متاحة/);
        const decided = await act(userA, "vote", swap2.revision, {approved: true});
        assert.equal(decided.status, "completed");
        assert.equal(decided.votesFor, 1);
        assert.equal(decided.myVote, true);
      } else {
        assert.equal((await act(userB, "skip", swap2.revision)).status, "skipped");
      }
    }
    const used = await db.query(`
      select count(*)::int as num, count(distinct challenge_id)::int as unique_ids
      from private.challenge_v2_used where room_id=$1
    `, [roomId]);
    assert.deepEqual(used.rows[0], {num: 45, unique_ids: 45});
    const repeatedCustom = await db.query(
      "select 1 from private.challenge_v2_used u join private.challenge_v2_custom c on c.id=u.challenge_id where u.room_id=$1 and c.title='حكم مكرر'",
      [roomId]
    );
    assert.equal(repeatedCustom.rows.length, 0);

  });


  test("Two authenticated clients discover and join both games without revealing private rooms", async () => {
    const publication = await db.query(
      "select tablename from pg_publication_tables where pubname='supabase_realtime' and tablename in ('open_game_rooms','basra_chat') order by tablename",
    );
    assert.deepEqual(publication.rows.map(row => row.tablename), ['basra_chat','open_game_rooms']);
    const rpc = async (name, payload) =>
      (await db.query('select public.' + name + '($1::jsonb) as val', [JSON.stringify(payload)])).rows[0].val;
    const list = async (actor, ids) => {
      await db.exec("set role authenticated");
      try {
        await db.query("select set_config('request.jwt.claim.sub',$1,false)", [actor]);
        return (await db.query(
          'select * from public.open_game_rooms where listed and id=any($1::uuid[]) order by game_type',
          [ids],
        )).rows;
      } finally {
        await db.exec('reset role; reset "request.jwt.claim.sub"');
      }
    };
    const shayeb = await rpc('rpc_create_room', {
      uid: userA, code: 'DIRS22', nickname: 'معلم القهوة', title: 'قعدة الشايب',
      visibility: 'public', maxPlayers: 3, challengeMode: 'friends',
    });
    const hiddenShayeb = await rpc('rpc_create_room', {
      uid: userA, code: 'DIRS23', nickname: 'معلم القهوة', visibility: 'private',
    });
    const basra = await rpc('rpc_basra_room', {
      op: 'create', actor: userA, code: 'BRROOM22', name: 'معلم القهوة', title: 'قعدة الباصرة',
      visibility: 'public', seats: 2, target: 101, scoring: 'count', challengeMode: 'friends',
    });
    const hiddenBasra = await rpc('rpc_basra_room', {
      op: 'create', actor: userA, code: 'BRROOM23', name: 'معلم القهوة',
      visibility: 'private', seats: 2, target: 101, scoring: 'count',
    });
    const ids = [shayeb.roomId, hiddenShayeb.roomId, basra.id, hiddenBasra.id];
    const rooms = await list(userB, ids);
    assert.deepEqual(rooms.map(r => [r.game_type, r.title, r.host_nickname, r.player_count, r.max_players]), [
      ['basra','قعدة الباصرة','معلم القهوة',1,2],
      ['shayeb','قعدة الشايب','معلم القهوة',1,3],
    ]);
    assert.equal('code' in rooms[0], false);
    assert.deepEqual((await list(userA, ids)).map(r => r.id), rooms.map(r => r.id));
    await assert.rejects(rpc('rpc_join_room', {uid:userB, roomId:hiddenShayeb.roomId, nickname:'ضيف القعدة'}));
    await assert.rejects(rpc('rpc_basra_room', {op:'join_public', actor:userB, roomId:hiddenBasra.id}), /basra_forbidden/);
    await rpc('rpc_join_room', {uid:userB, roomId:shayeb.roomId, nickname:'ضيف القعدة'});
    const joined = await rpc('rpc_basra_room', {op:'join_public', actor:userB, roomId:basra.id, name:'ضيف القعدة'});
    assert.equal(joined.challengeMode, 'friends');
    assert.equal(await rpc('rpc_basra_voice', {roomId:basra.id, actor:userB}), true);
    assert.equal(await rpc('rpc_basra_voice', {roomId:basra.id, actor:userC}), false);
    assert.deepEqual((await list(userB, ids)).map(r => [r.id,r.player_count]), [[shayeb.roomId,2]]);
    const logs = await db.query("select * from public.chat_messages where room_id=$1",[shayeb.roomId]);
    assert.deepEqual(logs.rows, []);
    await assert.rejects(rpc('rpc_basra_room', {op:'send_chat',actor:userC,roomId:basra.id,text:'hello'}), /basra_forbidden/);
    await rpc('rpc_basra_room', {op:'send_chat', actor:userB, roomId:basra.id, text:'أهلا يا معلم'});
    await db.exec("set role authenticated");
    try {
      await db.query("select set_config('request.jwt.claim.sub',$1,false)", [userA]);
      assert.deepEqual((await db.query("select body,sender_id from public.basra_chat where room_id=$1",[basra.id])).rows,
        [{body:'أهلا يا معلم',sender_id:userB}]);
      await db.query("select set_config('request.jwt.claim.sub',$1,false)", [userC]);
      assert.deepEqual((await db.query("select body from public.basra_chat where room_id=$1",[basra.id])).rows,[]);
    } finally {
      await db.exec('reset role; reset "request.jwt.claim.sub"');
    }

    await rpc('rpc_basra_room', {
      op:'save', actor:userA, roomId:basra.id, version:joined.version,
      actionId:'11111111-1111-4111-8111-222222222222', table:{points:[10,5]},
    });
    const recovered = await rpc('rpc_basra_room', {op:'read',actor:userB,roomId:basra.id});
    assert.deepEqual(recovered.table.challenge, {
      title:'حكم من الصحاب',description:'اتفقوا على الحكم مع بعض',side:1,status:'pending',
    });

    await db.query("update public.rooms set expires_at=now()-interval '1 minute' where id=$1",[shayeb.roomId]);
    assert.deepEqual(await list(userB, ids), []);
    await assert.rejects(rpc('rpc_join_room', {uid:userC, roomId:shayeb.roomId, nickname:'ضيف تالت'}), /انتهى/);
    await db.query("update public.rooms set expires_at=now()+interval '10 minutes' where id=$1",[shayeb.roomId]);
    assert.equal((await list(userB, ids)).length, 1);
    await db.query("update public.rooms set status='closed' where id=$1",[shayeb.roomId]);
    assert.deepEqual(await list(userB, ids), []);
    await db.query("select private.apply_round_completion($1,'round-1',$2::jsonb)", [
      shayeb.roomId, JSON.stringify({loserId:userB,winnerId:userA,finishOrder:[userA,userB],points:{[userA]:1,[userB]:0}}),
    ]);
    await db.exec("set role authenticated");
    try {
      await db.query("select set_config('request.jwt.claim.sub',$1,false)", [userB]);
      const result = (await db.query("select public.rpc_get_room_bundle($1) as val",[shayeb.roomId])).rows[0].val;
      assert.equal(result.challengeMode,'friends');
      assert.equal(result.activeChallenge.challenge.description,'اتفقوا على الحكم مع بعض');
      assert.deepEqual(result.messages,[]);
    } finally {
      await db.exec('reset role; reset "request.jwt.claim.sub"');
    }
    await assert.rejects(rpc('rpc_challenge_action',{uid:userB,roomId:shayeb.roomId,action:'redraw'}), /من غير مرفقات/);
    assert.equal((await rpc('rpc_challenge_action',{uid:userB,roomId:shayeb.roomId,action:'complete'})).status,'completed');
    await db.query("delete from public.rooms where id=$1",[shayeb.roomId]);
    assert.equal((await db.query("select id from public.open_game_rooms where id=$1",[shayeb.roomId])).rows.length, 0);
    await rpc('rpc_basra_room', {op:'leave',actor:userA,roomId:basra.id});
    await assert.rejects(rpc('rpc_basra_room', {op:'read',actor:userB,roomId:basra.id}), /basra_missing/);
  });

  test("Migration 13: single-trip action context, set-based commit & RLS-enforced rpc_get_room_bundle", async () => {
    const engine = await import("../functions/_shared/engine/index.ts");
    const createRes = await db.query(`select public.rpc_create_room($1) as val`, [
      JSON.stringify({
        uid: userA,
        nickname: "المعلم أ",
        avatarId: "avatar_1",
        code: "M13RLS",
        title: "قعدة السرعة",
        maxPlayers: 2,
        totalRounds: 1,
        challengeMode: "disabled",
        visibility: "private",
      }),
    ]);
    const roomId = createRes.rows[0].val.roomId;

    await db.query(`select public.rpc_join_room($1)`, [
      JSON.stringify({ uid: userB, code: "M13RLS", nickname: "اللاعب ب", avatarId: "avatar_2" }),
    ]);
    await db.query(`select public.rpc_set_ready($1)`, [
      JSON.stringify({ uid: userB, roomId, ready: true }),
    ]);

    const playerOrder = [userA, userB];
    const r0 = engine.makeRound(playerOrder, { roundNumber: 1, direction: "clockwise" });
    await db.query(`select public.rpc_commit_round($1)`, [
      JSON.stringify({
        uid: userA,
        roomId,
        actionType: "start_game",
        actionId: "m13_start_01",
        playerOrder,
        expectedRoundVersion: null,
        round: {
          roundId: r0.id,
          roundNumber: 1,
          version: r0.version,
          status: r0.status,
          publicState: engine.publicView(r0),
          secretState: r0,
          hands: r0.hands,
        },
        newDiscards: [],
        messages: [],
        completion: null,
        result: { ok: true, roundId: r0.id, version: r0.version },
      }),
    ]);

    // 1. Fresh actionId returns alreadyApplied: false + full secret context
    const ctxFresh = await db.query(`select public.rpc_get_game_action_context($1) as val`, [
      JSON.stringify({ roomId, uid: userA, actionId: "m13_dp_new" }),
    ]);
    assert.equal(ctxFresh.rows[0].val.alreadyApplied, false);
    assert.equal(ctxFresh.rows[0].val.secret.id, r0.id);

    // 2. Previously committed actionId short-circuits idempotently
    const ctxDup = await db.query(`select public.rpc_get_game_action_context($1) as val`, [
      JSON.stringify({ roomId, uid: userA, actionId: "m13_start_01" }),
    ]);
    assert.equal(ctxDup.rows[0].val.alreadyApplied, true);
    assert.equal(ctxDup.rows[0].val.priorResult.roundId, r0.id);

    // 3. Another player reusing userA's actionId is rejected
    await assert.rejects(
      () => db.query(`select public.rpc_get_game_action_context($1)`, [
        JSON.stringify({ roomId, uid: userB, actionId: "m13_start_01" }),
      ]),
      /الحركة دي تخص لاعب تاني/,
    );

    // 4. rpc_get_room_bundle under userA's authenticated RLS sees only userA's cards
    await db.exec(`set role authenticated; set "request.jwt.claim.sub" = '${userA}';`);
    try {
      const bRes = await db.query(`select public.rpc_get_room_bundle($1) as val`, [roomId]);
      const bundle = bRes.rows[0].val;
      assert.ok(bundle);
      assert.equal(bundle.code, "M13RLS");
      assert.equal(bundle.ownHand.length, r0.hands[userA].length);
      assert.deepEqual(
        bundle.ownHand.map((c) => c.id),
        r0.hands[userA].map((c) => c.id),
      );
      assert.equal(bundle.handVersion, 0);
      assert.equal(bundle.publicRound.phase, "RESOLVING_INITIAL_PAIRS");
    } finally {
      await db.exec(`reset role; reset "request.jwt.claim.sub";`);
    }

    // 5. Non-member userC receives null from rpc_get_room_bundle
    await db.exec(`set role authenticated; set "request.jwt.claim.sub" = '${userC}';`);
    try {
      const cRes = await db.query(`select public.rpc_get_room_bundle($1) as val`, [roomId]);
      assert.equal(cRes.rows[0].val, null);
    } finally {
      await db.exec(`reset role; reset "request.jwt.claim.sub";`);
    }
  });
});
