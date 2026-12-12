import { readFile } from "node:fs/promises";
import { randomUUID } from "node:crypto";
import assert from "node:assert/strict";
import { test } from "node:test";
import { PGlite } from "@electric-sql/pglite";
import { executeRoomAction, play, plan, start, special, sweep, valid, view } from "../functions/basra/rules.mjs";

const deck = Array.from({length: 52}, (_, i) => i);
test("Basra validates disjoint sums, rejects overlaps, and scores special sweeps", () => {
  const floor = [9, 3, 5, 17, 43, 12];
  assert.equal(valid(22, floor, [9, 3, 5, 17, 43]), true);
  assert.equal(valid(22, floor, [9, 3, 5]), false);
  assert.equal(valid(22, floor, [9, 3, 5, 17, 17, 43]), false);
  assert.equal(valid(22, floor, [9, 3, 5, 17, 43, 11]), false);
  assert.equal(sweep(10, [3], [3]), false);
  assert.equal(sweep(19, [3, 5], [3, 5]), true);
  assert.equal(sweep(19, [12], [12]), false);
});

for (const seats of [2, 4]) for (const scoring of ["traditional", "count"]) {
  test("Basra server round with " + seats + " seats and " + scoring + " scoring", () => {
    let s = start({seats, scoring, target: 500}, null, deck);
    assert.equal(s.floor.some(special), false);
    assert.throws(() => play(s, (s.turn + 1) % seats, s.hands[s.turn][0], []), /invalid move/);
    while (!s.points) {
      const c = s.hands[s.turn][0];
      s = play(s, s.turn, c, plan(c, s.floor));
      const all = [...s.stock, ...s.floor, ...s.hands.flat(), ...s.piles.flat()];
      assert.equal(all.length, 52);
      assert.equal(new Set(all).size, 52);
    }
    assert.deepEqual(s.points, s.totals);
    if (scoring === "count") assert.equal(s.points[0] + s.points[1], 52);
    const next = start({seats, scoring, target: 500}, s, [...deck].reverse());
    assert.equal(next.dealer, 1);
    assert.deepEqual(next.totals, s.totals);
  });
}

for (const seats of [2, 4]) test("Basra " + seats + "-seat room isolation, revisions, private hands and reconnect", async () => {
  const db = new PGlite();
  try {
    await db.exec("create role anon; create role authenticated; create role service_role; create schema private; create schema auth;");
    await db.exec("create function auth.uid() returns uuid language sql stable as $$select current_setting('request.jwt.claim.sub', true)::uuid$$;");
    await db.exec(await readFile(new URL("../migrations/20260101000015_basra_rooms.sql", import.meta.url), "utf8"));
    const host = randomUUID(), peer = randomUUID(), outsider = randomUUID();
    const call = async (fields) => (await db.query(
      "select public.rpc_basra_room($1::jsonb) as room", [JSON.stringify(fields)]
    )).rows[0].room;
    const created = await call({op: "create", actor: host, name: "Host", code: "ABCDEF23", seats, scoring: "count", target: 101});
    let joined = await call({op: "join", actor: peer, name: "Peer", code: created.code});
    if (seats === 4) {
      assert.throws(() => executeRoomAction(joined, host, {op: "start", version: joined.version}, () => deck), /invalid deal/);
      joined = await call({op: "join", actor: randomUUID(), name: "Partner", code: created.code});
      joined = await call({op: "join", actor: randomUUID(), name: "Guest", code: created.code});
    }
    await assert.rejects(call({op: "join", actor: outsider, code: created.code}), /basra_full/);
    await assert.rejects(call({op: "read", actor: outsider, roomId: created.id}), /basra_forbidden/);
    await db.exec("set role authenticated");
    await db.query("select set_config('request.jwt.claim.sub',$1,false)", [outsider]);
    assert.equal((await db.query("select id from public.basra_rooms")).rows.length, 0);
    await db.query("select set_config('request.jwt.claim.sub',$1,false)", [peer]);
    assert.equal((await db.query("select id from public.basra_rooms")).rows.length, 1);
    await assert.rejects(db.query("select * from private.basra_state"), /permission denied/);
    await assert.rejects(call({op: "read", actor: peer, roomId: created.id}), /permission denied/);
    await db.exec("reset role");
    const begin = {op: "start", version: joined.version};
    assert.throws(() => executeRoomAction(joined, peer, begin, () => deck), /basra_forbidden/);
    const dealt = executeRoomAction(joined, host, begin, () => deck);
    const action = randomUUID();
    const save = {op: "save", actor: host, roomId: created.id, table: dealt, version: joined.version, actionId: action};
    const stored = await call(save);
    assert.equal(stored.version, joined.version + 1);
    assert.equal((await call(save)).version, stored.version);
    await assert.rejects(call({...save, actionId: randomUUID()}), /basra_stale/);
    const rejoined = await call({op: "read", actor: peer, roomId: created.id});
    const first = view(stored.table, 0);
    const second = view(rejoined.table, 1);
    assert.deepEqual(second.floor, first.floor);
    assert.deepEqual(second.counts, first.counts);
    assert.equal(first.hands, undefined);
    assert.equal(first.stock, 48 - 4 * seats);
    assert.ok(second.hand.every((card) => !first.hand.includes(card)));
    let live = stored;
    let moves = 0;
    while (live.table.points === null) {
      const active = live.members[live.table.turn].uid;
      const inactive = live.members[(live.table.turn + 1) % seats].uid;
      const card = live.table.hands[live.table.turn][0];
      const command = {op: "move", version: live.version, card, capture: plan(card, live.table.floor)};
      assert.throws(() => executeRoomAction(live, inactive, command, () => deck), /invalid move/);
      const reduced = executeRoomAction(live, active, command, () => deck);
      live = await call({op: "save", actor: active, roomId: created.id,
        table: reduced, version: live.version, actionId: randomUUID()});
      if (++moves % 8 === 0) {
        const recovered = await call({op: "read", actor: inactive, roomId: created.id});
        assert.equal(recovered.version, live.version);
        assert.deepEqual(view(recovered.table, 0).floor, view(live.table, 1).floor);
      }
    }
    assert.equal(moves, 48);
    assert.equal(live.table.points[0] + live.table.points[1], 52);
  } finally {
    await db.close();
  }
});


test("Basra challenge completion and skip are restricted to the losing team", () => {
  const members = ["host", "north", "partner", "south"].map(uid => ({uid}));
  const room = {members, version: 8, table: {challenge: {side: 1, status: "pending"}}};
  const input = {op: "challenge", version: 8, status: "completed"};
  assert.throws(() => executeRoomAction(room, "host", input), /basra_forbidden/);
  assert.throws(() => executeRoomAction(room, "stranger", input), /basra_forbidden/);
  assert.throws(() => executeRoomAction(room, "south", {...input, version: 7}), /basra_stale/);
  assert.equal(executeRoomAction(room, "south", input).challenge.status, "completed");
  assert.equal(executeRoomAction(room, "north", {...input, status:"skipped"}).challenge.status, "skipped");
  assert.throws(() => executeRoomAction(room, "north", {...input, status:"proof"}), /invalid move/);
  assert.equal(room.table.challenge.status, "pending");
});
