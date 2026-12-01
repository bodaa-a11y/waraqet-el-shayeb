// Smoke test: the engine copy bundled with the Edge Functions
// (supabase/functions/_shared/engine) plays complete rounds end-to-end.
// Runs on Node >= 22.6 (native TypeScript type stripping).
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  makeRound,
  discardPair,
  confirmInitialPairs,
  drawCard,
  findFirstPairCardIds,
  hasResolvablePair,
  assertRoundInvariants,
  publicView,
  roundPoints,
  generateRoomCode,
} from "../functions/_shared/engine/index.ts";

function resolvePairsFor(round, actorId) {
  let current = round;
  let pairGuard = 0;
  while (hasResolvablePair(current.hands[actorId] ?? []) && pairGuard++ < 30) {
    const pair = findFirstPairCardIds(current.hands[actorId]);
    assert.ok(pair, `expected pair for ${actorId}`);
    current = discardPair(current, {
      actorId,
      cardIds: pair,
      expectedVersion: current.version,
    });
    assertRoundInvariants(current);
  }
  return current;
}

for (const n of [2, 3, 4, 5, 6]) {
  test(`edge engine: full ${n}-player manual-pair round finishes with exactly one loser`, () => {
    const players = Array.from({ length: n }, (_, i) => `p${i + 1}`);
    let round = makeRound(players, { roundNumber: 1, direction: "clockwise", turnTimerSeconds: 45 });
    assert.equal(round.phase, "RESOLVING_INITIAL_PAIRS");
    assert.equal(round.discarded.length, 0);
    assert.equal(publicView(round).discardCount, 0);
    const totalDealt = Object.values(round.hands).reduce((sum, hand) => sum + hand.length, 0);
    assert.equal(totalDealt, 49, "all 49 cards must be dealt before any pair removal");
    assertRoundInvariants(round);

    for (const pid of players) {
      round = resolvePairsFor(round, pid);
      if (round.status === "playing" && !round.initialPairsDone.includes(pid)) {
        round = confirmInitialPairs(round, {
          actorId: pid,
          expectedVersion: round.version,
        });
      }
      assertRoundInvariants(round);
    }

    let guard = 0;
    while (round.status === "playing" && guard++ < 20000) {
      if (round.phase === "RESOLVING_PAIRS" && round.pendingPairPlayerId) {
        round = resolvePairsFor(round, round.pendingPairPlayerId);
      } else if (round.phase === "WAITING_FOR_DRAW") {
        const target = publicView(round).drawTargetId;
        const targetCount = round.hands[target].length;
        round = drawCard(round, {
          actorId: round.currentPlayerId,
          cardIndex: Math.floor(Math.random() * targetCount),
          expectedVersion: round.version,
        });
        assertRoundInvariants(round);
      } else {
        assert.fail(`Unexpected phase during play: ${round.phase}`);
      }
    }
    assert.equal(round.status, "finished");
    assert.ok(round.loserId, "loser assigned");
    const pub = publicView(round);
    assert.ok(!JSON.stringify(pub).includes('"hands"'), "public view must not leak hands");
    const pts = roundPoints(round.finishOrder);
    assert.equal(Object.keys(pts).length, n);
  });
}

test("edge engine: room codes are 6 chars from the safe alphabet", () => {
  for (let i = 0; i < 200; i++) {
    assert.match(generateRoomCode(6), /^[A-Z0-9]{6}$/);
  }
});

