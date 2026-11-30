import { test } from "node:test";
import assert from "node:assert/strict";
import {
  makeRound,
  discardPair,
  confirmInitialPairs,
  drawCard,
  autoDrawOnTimeout,
  findFirstPairCardIds,
  hasResolvablePair,
  publicView,
  assertRoundInvariants,
  GameRuleError,
} from "../functions/_shared/engine/index.ts";

function makeDeterministicRand() {
  let s = 123456789;
  return (max) => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s % max;
  };
}

test("Acceptance #1 & #2: deals all 49 cards intact without auto-removing pairs", () => {
  const players = ["p1", "p2", "p3", "p4"];
  const round = makeRound(players, { roundNumber: 1, rand: makeDeterministicRand() });

  assert.equal(round.phase, "RESOLVING_INITIAL_PAIRS");
  assert.equal(round.status, "playing");
  assert.equal(round.currentPlayerId, null);
  assert.equal(round.discarded.length, 0);
  assert.equal(publicView(round).drawTargetId, null);

  const allCards = players.flatMap((p) => round.hands[p]);
  assert.equal(allCards.length, 49);
  assert.equal(allCards.filter((c) => c.rank === "K").length, 1);
  assert.equal(allCards.find((c) => c.rank === "K")?.id, "K:hearts");
  assert.ok(players.some((p) => hasResolvablePair(round.hands[p])));
  assertRoundInvariants(round);
});

test("Acceptance #4, #5 & #6: validates manual pairs, rejects mismatch/King/duplicates, and handles 4-of-a-kind", () => {
  // Craft a controlled RESOLVING_INITIAL_PAIRS round where p1 has 4 sevens + 9S + KH and p2 has 9H
  let round = {
    id: "controlled_r1",
    roundNumber: 1,
    playerOrder: ["p1", "p2"],
    direction: "clockwise",
    hands: {
      p1: [
        { id: "7:hearts", rank: "7", suit: "hearts" },
        { id: "7:diamonds", rank: "7", suit: "diamonds" },
        { id: "7:clubs", rank: "7", suit: "clubs" },
        { id: "7:spades", rank: "7", suit: "spades" },
        { id: "9:spades", rank: "9", suit: "spades" },
        { id: "K:hearts", rank: "K", suit: "hearts" },
      ],
      p2: [{ id: "9:hearts", rank: "9", suit: "hearts" }],
    },
    discarded: [
      // Fill the rest of the 49-card deck cleanly? Even simpler: build full 49-card invariants!
    ],
    finishOrder: [],
    initialPairsDone: [],
    pendingPairPlayerId: null,
    currentPlayerId: null,
    turnNumber: 0,
    version: 0,
    status: "playing",
    phase: "RESOLVING_INITIAL_PAIRS",
    turnTimerSeconds: 45,
    turnDeadlineMs: null,
    loserId: null,
    lastMove: null,
  };

  // Fill discarded with all remaining valid pairs so assertRoundInvariants passes 49/49!
  const inHands = new Set([...round.hands.p1, ...round.hands.p2].map((c) => c.id));
  const ranks = ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q"];
  const suits = ["hearts", "diamonds", "clubs", "spades"];
  for (const r of ranks) {
    for (const s of suits) {
      const id = `${r}:${s}`;
      if (!inHands.has(id)) {
        round.discarded.push({ id, rank: r, suit: s });
      }
    }
  }
  assertRoundInvariants(round);

  // Acceptance #7: draw blocked during RESOLVING_INITIAL_PAIRS
  assert.throws(
    () => drawCard(round, { actorId: "p1", cardIndex: 0, expectedVersion: 0 }),
    (err) => err instanceof GameRuleError && err.code === "initial_pairs_pending",
  );

  // Acceptance #5: mismatched ranks rejected
  assert.throws(
    () =>
      discardPair(round, {
        actorId: "p1",
        cardIds: ["7:hearts", "9:spades"],
        expectedVersion: 0,
      }),
    (err) => err instanceof GameRuleError && err.code === "rank_mismatch",
  );

  // Duplicate card rejected
  assert.throws(
    () =>
      discardPair(round, {
        actorId: "p1",
        cardIds: ["7:hearts", "7:hearts"],
        expectedVersion: 0,
      }),
    (err) => err instanceof GameRuleError && err.code === "duplicate_card",
  );

  // King cannot be discarded
  assert.throws(
    () =>
      discardPair(round, {
        actorId: "p1",
        cardIds: ["K:hearts", "9:spades"],
        expectedVersion: 0,
      }),
    (err) => err instanceof GameRuleError && err.code === "cannot_discard_king",
  );

  // Card not in actor's hand rejected
  assert.throws(
    () =>
      discardPair(round, {
        actorId: "p1",
        cardIds: ["9:hearts", "9:spades"],
        expectedVersion: 0,
      }),
    (err) => err instanceof GameRuleError && err.code === "card_not_in_hand",
  );

  // Cannot confirm while pairs remain
  assert.throws(
    () => confirmInitialPairs(round, { actorId: "p1", expectedVersion: 0 }),
    (err) => err instanceof GameRuleError && err.code === "pairs_remaining",
  );

  // Acceptance #6: 4-of-a-kind requires TWO separate manual discards
  const afterFirstPair = discardPair(round, {
    actorId: "p1",
    cardIds: ["7:hearts", "7:diamonds"],
    expectedVersion: 0,
  });
  assert.equal(afterFirstPair.version, 1);
  assert.equal(afterFirstPair.hands.p1.length, 4);

  // Stale version duplicate request rejected
  assert.throws(
    () =>
      discardPair(afterFirstPair, {
        actorId: "p1",
        cardIds: ["7:clubs", "7:spades"],
        expectedVersion: 0,
      }),
    (err) => err instanceof GameRuleError && err.code === "stale_version",
  );

  // Still cannot confirm while second pair of 7s remains
  assert.throws(
    () => confirmInitialPairs(afterFirstPair, { actorId: "p1", expectedVersion: 1 }),
    (err) => err instanceof GameRuleError && err.code === "pairs_remaining",
  );

  // Second manual pair discard removes remaining two 7s
  const afterSecondPair = discardPair(afterFirstPair, {
    actorId: "p1",
    cardIds: ["7:clubs", "7:spades"],
    expectedVersion: 1,
  });
  assert.equal(afterSecondPair.hands.p1.length, 2); // 9S and KH remain
  assert.equal(hasResolvablePair(afterSecondPair.hands.p1), false);

  // p1 confirms; still stays in RESOLVING_INITIAL_PAIRS until p2 confirms
  const p1Done = confirmInitialPairs(afterSecondPair, { actorId: "p1", expectedVersion: 2 });
  assert.equal(p1Done.phase, "RESOLVING_INITIAL_PAIRS");
  assert.deepEqual(p1Done.initialPairsDone, ["p1"]);

  // Duplicate confirm rejected
  assert.throws(
    () => confirmInitialPairs(p1Done, { actorId: "p1", expectedVersion: 3 }),
    (err) => err instanceof GameRuleError && err.code === "already_confirmed",
  );

  // Draw STILL rejected while p2 has not confirmed
  assert.throws(
    () => drawCard(p1Done, { actorId: "p1", cardIndex: 0, expectedVersion: 3 }),
    (err) => err instanceof GameRuleError && err.code === "initial_pairs_pending",
  );

  // p2 confirms -> enters WAITING_FOR_DRAW
  const drawPhase = confirmInitialPairs(p1Done, { actorId: "p2", expectedVersion: 3 });
  assert.equal(drawPhase.phase, "WAITING_FOR_DRAW");
  assert.equal(drawPhase.currentPlayerId, "p1");
  assert.equal(publicView(drawPhase).drawTargetId, "p2");

  // Acceptance #8 & #9: p1 draws 9:hearts from p2, forming 9S + 9H without auto-removing!
  const afterDraw = drawCard(drawPhase, {
    actorId: "p1",
    cardIndex: 0,
    expectedVersion: drawPhase.version,
  });
  assert.equal(afterDraw.phase, "RESOLVING_PAIRS");
  assert.equal(afterDraw.pendingPairPlayerId, "p1");
  assert.equal(afterDraw.currentPlayerId, "p1");
  assert.equal(afterDraw.hands.p1.length, 3); // 9S, KH, 9H still in hand!
  assert.equal(afterDraw.hands.p2.length, 0);

  // Next draw blocked until manual discard resolves the created pair
  assert.throws(
    () =>
      drawCard(afterDraw, {
        actorId: "p1",
        cardIndex: 0,
        expectedVersion: afterDraw.version,
      }),
    (err) => err instanceof GameRuleError && err.code === "pair_resolution_pending",
  );

  // Acceptance #10: Manual discard of 9S+9H leaves K:hearts as the only card and completes round
  const completed = discardPair(afterDraw, {
    actorId: "p1",
    cardIds: ["9:spades", "9:hearts"],
    expectedVersion: afterDraw.version,
  });
  assert.equal(completed.status, "finished");
  assert.equal(completed.phase, "ROUND_COMPLETED");
  assert.equal(completed.loserId, "p1");
  assert.deepEqual(completed.hands.p1.map((c) => c.id), ["K:hearts"]);
  assert.equal(completed.discarded.length, 48);
  assertRoundInvariants(completed);
});

test("Acceptance: timeout auto-resolves RESOLVING_PAIRS cleanly", () => {
  const rand = makeDeterministicRand();
  let round = makeRound(["p1", "p2", "p3"], { roundNumber: 1, rand });
  for (const pid of ["p1", "p2", "p3"]) {
    while (hasResolvablePair(round.hands[pid])) {
      round = discardPair(round, {
        actorId: pid,
        cardIds: findFirstPairCardIds(round.hands[pid]),
        expectedVersion: round.version,
      });
    }
    round = confirmInitialPairs(round, { actorId: pid, expectedVersion: round.version });
  }

  let sawResolvingPairsTimeout = false;
  let guard = 0;
  while (round.status === "playing" && guard++ < 5000) {
    // Also exercise autoDrawOnTimeout directly when paused in RESOLVING_PAIRS
    if (round.phase === "WAITING_FOR_DRAW") {
      const target = publicView(round).drawTargetId;
      const drawnStep = drawCard(round, {
        actorId: round.currentPlayerId,
        cardIndex: rand(round.hands[target].length),
        expectedVersion: round.version,
      });
      if (drawnStep.phase === "RESOLVING_PAIRS") {
        sawResolvingPairsTimeout = true;
        round = autoDrawOnTimeout(drawnStep, drawnStep.version, Date.now(), rand);
      } else {
        round = drawnStep;
      }
    } else {
      round = autoDrawOnTimeout(round, round.version, Date.now(), rand);
    }
    assertRoundInvariants(round);
  }
  assert.ok(sawResolvingPairsTimeout, "should exercise autoDrawOnTimeout in RESOLVING_PAIRS");
  assert.equal(round.status, "finished");
  assert.ok(round.loserId);
  assert.deepEqual(round.hands[round.loserId].map((c) => c.id), ["K:hearts"]);
});
