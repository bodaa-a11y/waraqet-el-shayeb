import { createDeck, DECK_SIZE } from "./deck.ts";
import { dealCards } from "./deal.ts";
import { type RandomInt, secureRandomInt, shuffle } from "./shuffle.ts";
import { nextActive } from "./turns.ts";
import {
  GameRuleError,
  RANKS,
  SUITS,
  type Card,
  type ConfirmInitialPairsAction,
  type Direction,
  type DiscardPairAction,
  type DrawAction,
  type PlayerId,
  type PublicRoundState,
  type RoundState,
  type Suit,
} from "./types.ts";

function assertPlayers(players: readonly PlayerId[]): void {
  if (players.length < 2 || players.length > 6) {
    throw new GameRuleError("player_count", "A room must have 2–6 players");
  }
  if (
    players.some((id) => typeof id !== "string" || id.length < 1) ||
    new Set(players).size !== players.length
  ) {
    throw new GameRuleError("invalid_players", "Player IDs must be unique and nonempty");
  }
}

export interface StartRoundOptions {
  roundNumber?: number;
  order?: readonly PlayerId[];
  direction?: Direction;
  oldKingSuit?: Suit;
  kingSuit?: Suit;
  id?: string;
  turnTimerSeconds?: number;
  nowMs?: number;
  rand?: RandomInt;
  shuffleInitialFinishTies?: boolean;
}

/** Returns true iff `hand` contains at least two non-King cards sharing a rank. */
export function hasResolvablePair(hand: readonly Card[]): boolean {
  const counts = new Map<string, number>();
  for (const card of hand) {
    if (card.rank === "K") continue;
    const next = (counts.get(card.rank) ?? 0) + 1;
    if (next >= 2) return true;
    counts.set(card.rank, next);
  }
  return false;
}

/** Finds the first matching pair of card IDs in `hand` (ignoring "K"), or null if none exist. */
export function findFirstPairCardIds(hand: readonly Card[]): [string, string] | null {
  const firstSeen = new Map<string, Card>();
  for (const card of hand) {
    if (card.rank === "K") continue;
    const match = firstSeen.get(card.rank);
    if (match) {
      return [match.id, card.id];
    }
    firstSeen.set(card.rank, card);
  }
  return null;
}

function resolveEffectivePhase(round: RoundState): NonNullable<RoundState["phase"]> {
  if (round.phase) return round.phase;
  return round.status === "finished" ? "ROUND_COMPLETED" : "WAITING_FOR_DRAW";
}

function selectFirstActivePlayer(
  playerOrder: readonly PlayerId[],
  hands: Readonly<Record<PlayerId, readonly Card[]>>,
  roundNumber: number,
): PlayerId | null {
  const startIdx = Math.max(0, roundNumber - 1) % playerOrder.length;
  for (let k = 0; k < playerOrder.length; k++) {
    const candidate = playerOrder[(startIdx + k) % playerOrder.length]!;
    if ((hands[candidate]?.length ?? 0) > 0) {
      return candidate;
    }
  }
  return null;
}

/**
 * Canonical round initializer (Egyptian Manual-Pairs Rule):
 * - Generates and shuffles the 49-card Egyptian deck using `rand` (defaults to `secureRandomInt`).
 * - Deals ALL 49 cards round-robin via `dealCards`.
 * - NEVER auto-removes initial pairs: starts in `RESOLVING_INITIAL_PAIRS` so each player
 *   inspects their own full hand, manually discards pairs, and confirms completion.
 */
export function makeRound(
  playerOrder: readonly PlayerId[],
  options: StartRoundOptions = {},
): RoundState {
  assertPlayers(playerOrder);
  const direction = options.direction ?? "clockwise";
  if (direction !== "clockwise" && direction !== "counterclockwise") {
    throw new GameRuleError("direction", "Invalid draw direction");
  }
  const rand = options.rand ?? secureRandomInt;
  const kingSuit = options.oldKingSuit ?? options.kingSuit ?? "hearts";
  const roundNumber = options.roundNumber ?? 1;

  const shuffledDeck = shuffle(createDeck(kingSuit), rand);
  const dealt = dealCards(shuffledDeck, playerOrder.length);

  const mutableHands: Record<PlayerId, Card[]> = {};
  playerOrder.forEach((p, idx) => {
    mutableHands[p] = [...dealt[idx]!];
  });

  const timerSecs = options.turnTimerSeconds ?? 45;

  const state: RoundState = {
    id: options.id ?? crypto.randomUUID(),
    roundNumber,
    playerOrder: [...playerOrder],
    direction,
    hands: mutableHands,
    discarded: [],
    finishOrder: [],
    initialPairsDone: [],
    pendingPairPlayerId: null,
    currentPlayerId: null,
    turnNumber: 0,
    version: 0,
    status: "playing",
    phase: "RESOLVING_INITIAL_PAIRS",
    turnTimerSeconds: timerSecs,
    turnDeadlineMs: null,
    loserId: null,
    lastMove: null,
  };

  assertRoundInvariants(state);
  return state;
}

/** Archive A `startRound` adapter returning the canonical `RoundState`. */
export function startRound(
  opts: StartRoundOptions & { order: readonly PlayerId[] },
): RoundState {
  return makeRound(opts.order, {
    ...opts,
    shuffleInitialFinishTies: opts.shuffleInitialFinishTies ?? true,
  });
}

/** Next active player in a stable seating order, excluding `from`. */
export function nextActiveNeighbor(round: RoundState, from: PlayerId): PlayerId | null {
  return nextActive(
    round.playerOrder,
    from,
    round.direction,
    (uid) => (round.hands[uid]?.length ?? 0) > 0,
  );
}

/** Server-determined draw target for the current turn. */
export function drawTarget(round: RoundState): PlayerId {
  const phase = resolveEffectivePhase(round);
  if (round.status !== "playing" || phase !== "WAITING_FOR_DRAW" || !round.currentPlayerId) {
    throw new GameRuleError("round_finished", "No draw is pending");
  }
  const target = nextActiveNeighbor(round, round.currentPlayerId);
  if (!target) {
    throw new GameRuleError("no_target", "No eligible target");
  }
  return target;
}

function transitionAfterAllInitialPairsDone(
  round: RoundState,
  hands: Readonly<Record<PlayerId, readonly Card[]>>,
  discarded: Card[],
  finishOrder: PlayerId[],
  initialPairsDone: PlayerId[],
  lastMove: NonNullable<RoundState["lastMove"]>,
  nowMs: number,
): RoundState {
  const active = round.playerOrder.filter((p) => hands[p]!.length > 0);
  if (active.length < 1) {
    throw new Error("King cannot disappear from all hands");
  }

  const finished = active.length === 1;
  if (finished && !finishOrder.includes(active[0]!)) {
    finishOrder.push(active[0]!);
  }

  const firstPlayer = finished
    ? null
    : selectFirstActivePlayer(round.playerOrder, hands, round.roundNumber ?? 1);
  if (!finished && !firstPlayer) {
    throw new Error("No valid starting player after initial pairs");
  }

  const timerSecs = round.turnTimerSeconds ?? 45;
  const next: RoundState = {
    ...round,
    hands,
    discarded,
    finishOrder,
    initialPairsDone,
    pendingPairPlayerId: null,
    currentPlayerId: firstPlayer,
    version: round.version + 1,
    status: finished ? "finished" : "playing",
    phase: finished ? "ROUND_COMPLETED" : "WAITING_FOR_DRAW",
    turnDeadlineMs: finished || timerSecs <= 0 ? null : nowMs + timerSecs * 1000,
    loserId: finished ? active[0]! : null,
    lastMove,
  };
  assertRoundInvariants(next);
  return next;
}

/**
 * Manual server-authoritative discard of ONE pair (2 distinct non-King cards
 * of identical rank belonging to `action.actorId`).
 * Permitted ONLY during `RESOLVING_INITIAL_PAIRS` (before actor confirms)
 * or `RESOLVING_PAIRS` (for `pendingPairPlayerId`).
 */
export function discardPair(
  round: RoundState,
  action: DiscardPairAction,
  nowMs = Date.now(),
): RoundState {
  if (round.status !== "playing") {
    throw new GameRuleError("round_finished", "الجولة خلصت خلاص");
  }
  if (round.version !== action.expectedVersion) {
    throw new GameRuleError("stale_version", "حالة اللعب اتغيرت، حدّث وجرّب تاني");
  }
  if (!round.playerOrder.includes(action.actorId)) {
    throw new GameRuleError("forbidden", "إنت مش مشارك في الجولة دي");
  }

  const phase = resolveEffectivePhase(round);
  const initialPairsDone = [...(round.initialPairsDone ?? [])];

  if (phase === "RESOLVING_INITIAL_PAIRS") {
    if (initialPairsDone.includes(action.actorId)) {
      throw new GameRuleError("already_confirmed", "أنت خلصت تنزيل أجوازك بالفعل");
    }
  } else if (phase === "RESOLVING_PAIRS") {
    if (round.pendingPairPlayerId !== action.actorId) {
      throw new GameRuleError("not_your_turn", "مش دورك تنزّل جوز دلوقتي");
    }
  } else {
    throw new GameRuleError("invalid_phase", "مينفعش تنزل جوز في المرحلة دي");
  }

  if (!Array.isArray(action.cardIds) || action.cardIds.length !== 2) {
    throw new GameRuleError("invalid_cards", "لازم تختار ورقتين بالظبط");
  }
  const [idA, idB] = action.cardIds;
  if (!idA || !idB || idA === idB) {
    throw new GameRuleError("duplicate_card", "مينفعش تختار نفس الورقة مرتين");
  }

  const actorHand = [...(round.hands[action.actorId] ?? [])];
  const cardA = actorHand.find((c) => c.id === idA);
  const cardB = actorHand.find((c) => c.id === idB);
  if (!cardA || !cardB) {
    throw new GameRuleError("card_not_in_hand", "الورق المختار مش في إيدك");
  }
  if (cardA.rank === "K" || cardB.rank === "K") {
    throw new GameRuleError("cannot_discard_king", "ورقة الشايب مالهاش جوز ومينفعش تنزل!");
  }
  if (cardA.rank !== cardB.rank) {
    throw new GameRuleError("rank_mismatch", "الورقتين لازم يكونوا من نفس الرقم");
  }

  const nextActorHand = actorHand.filter((c) => c.id !== idA && c.id !== idB);
  const hands: Record<PlayerId, readonly Card[]> = {
    ...round.hands,
    [action.actorId]: nextActorHand,
  };
  const discarded = [...round.discarded, cardA, cardB];
  const finishOrder = [...round.finishOrder];
  const newlyFinished: PlayerId[] = [];

  if (nextActorHand.length === 0 && !finishOrder.includes(action.actorId)) {
    finishOrder.push(action.actorId);
    newlyFinished.push(action.actorId);
  }

  const moveSummary = {
    action: "discard_pair" as const,
    actorId: action.actorId,
    targetId: null,
    pairsRemoved: 1,
    finishedPlayerIds: newlyFinished,
    turnNumber: round.turnNumber,
  };

  if (phase === "RESOLVING_INITIAL_PAIRS") {
    // Auto-confirm initial phase if player just emptied their entire hand (0 cards remain)
    if (nextActorHand.length === 0 && !initialPairsDone.includes(action.actorId)) {
      initialPairsDone.push(action.actorId);
    }
    if (initialPairsDone.length === round.playerOrder.length) {
      return transitionAfterAllInitialPairsDone(
        round,
        hands,
        discarded,
        finishOrder,
        initialPairsDone,
        moveSummary,
        nowMs,
      );
    }

    const next: RoundState = {
      ...round,
      hands,
      discarded,
      finishOrder,
      initialPairsDone,
      pendingPairPlayerId: null,
      version: round.version + 1,
      status: "playing",
      phase: "RESOLVING_INITIAL_PAIRS",
      lastMove: moveSummary,
    };
    assertRoundInvariants(next);
    return next;
  }

  // phase === "RESOLVING_PAIRS"
  const active = round.playerOrder.filter((p) => hands[p]!.length > 0);
  if (active.length < 1) {
    throw new Error("King cannot disappear from all hands");
  }

  const actorStillHasPair = hasResolvablePair(nextActorHand);
  if (actorStillHasPair) {
    const timerSecs = round.turnTimerSeconds ?? 45;
    const next: RoundState = {
      ...round,
      hands,
      discarded,
      finishOrder,
      initialPairsDone,
      pendingPairPlayerId: action.actorId,
      currentPlayerId: action.actorId,
      version: round.version + 1,
      status: "playing",
      phase: "RESOLVING_PAIRS",
      turnDeadlineMs: timerSecs <= 0 ? null : nowMs + timerSecs * 1000,
      lastMove: moveSummary,
    };
    assertRoundInvariants(next);
    return next;
  }

  const finished = active.length === 1;
  const loserId = finished ? active[0]! : null;
  if (loserId && !finishOrder.includes(loserId)) {
    finishOrder.push(loserId);
  }

  const workingRound: RoundState = { ...round, hands };
  const nextPlayerId = finished ? null : nextActiveNeighbor(workingRound, action.actorId);
  if (!finished && nextPlayerId === null) {
    throw new Error("No valid next player");
  }

  const timerSecs = round.turnTimerSeconds ?? 45;
  const next: RoundState = {
    ...round,
    hands,
    discarded,
    finishOrder,
    initialPairsDone,
    pendingPairPlayerId: null,
    currentPlayerId: nextPlayerId,
    version: round.version + 1,
    status: finished ? "finished" : "playing",
    phase: finished ? "ROUND_COMPLETED" : "WAITING_FOR_DRAW",
    turnDeadlineMs: finished || timerSecs <= 0 ? null : nowMs + timerSecs * 1000,
    loserId,
    lastMove: moveSummary,
  };
  assertRoundInvariants(next);
  return next;
}

/**
 * Player confirms «خلصت تنزيل» at the end of Stage 3 (`RESOLVING_INITIAL_PAIRS`).
 * Rejected by the server if any resolvable pair still remains in the player's hand.
 */
export function confirmInitialPairs(
  round: RoundState,
  action: ConfirmInitialPairsAction,
  nowMs = Date.now(),
): RoundState {
  if (round.status !== "playing") {
    throw new GameRuleError("round_finished", "الجولة خلصت خلاص");
  }
  if (round.version !== action.expectedVersion) {
    throw new GameRuleError("stale_version", "حالة اللعب اتغيرت، حدّث وجرّب تاني");
  }
  if (resolveEffectivePhase(round) !== "RESOLVING_INITIAL_PAIRS") {
    throw new GameRuleError("invalid_phase", "مرحلة تنزيل الأجواز الأولية خلصت");
  }
  if (!round.playerOrder.includes(action.actorId)) {
    throw new GameRuleError("forbidden", "إنت مش مشارك في الجولة دي");
  }

  const initialPairsDone = [...(round.initialPairsDone ?? [])];
  if (initialPairsDone.includes(action.actorId)) {
    throw new GameRuleError("already_confirmed", "أنت أكّدت بالفعل");
  }

  const actorHand = round.hands[action.actorId] ?? [];
  if (hasResolvablePair(actorHand)) {
    throw new GameRuleError("pairs_remaining", "لسه معاك جوز في إيدك، نزّله الأول");
  }

  initialPairsDone.push(action.actorId);

  const moveSummary = {
    action: "confirm_initial_pairs" as const,
    actorId: action.actorId,
    targetId: null,
    pairsRemoved: 0,
    finishedPlayerIds: [] as PlayerId[],
    turnNumber: round.turnNumber,
  };

  if (initialPairsDone.length === round.playerOrder.length) {
    return transitionAfterAllInitialPairsDone(
      round,
      { ...round.hands },
      [...round.discarded],
      [...round.finishOrder],
      initialPairsDone,
      moveSummary,
      nowMs,
    );
  }

  const next: RoundState = {
    ...round,
    initialPairsDone,
    version: round.version + 1,
    lastMove: moveSummary,
  };
  assertRoundInvariants(next);
  return next;
}

/**
 * Server-authoritative draw transition:
 * - Permitted ONLY in `WAITING_FOR_DRAW`.
 * - Transfers the chosen face-down card to `action.actorId` WITHOUT auto-removing pairs.
 * - If the drawn card creates a pair in `actorId`'s hand, enters `RESOLVING_PAIRS` and
 *   keeps `currentPlayerId === actorId` until they manually discard it!
 */
export function drawCard(round: RoundState, action: DrawAction, nowMs = Date.now()): RoundState {
  if (round.status !== "playing") {
    throw new GameRuleError("round_finished", "Round already ended");
  }
  const phase = resolveEffectivePhase(round);
  if (phase === "RESOLVING_INITIAL_PAIRS") {
    throw new GameRuleError(
      "initial_pairs_pending",
      "استنى لما كل اللعيبة يخلصوا تنزيل أجوازهم الأول",
    );
  }
  if (phase !== "WAITING_FOR_DRAW") {
    throw new GameRuleError(
      "pair_resolution_pending",
      "لازم تنزّل الجوز اللي معاك الأول قبل السحب الجاي",
    );
  }
  if (round.version !== action.expectedVersion) {
    throw new GameRuleError("stale_version", "Turn state changed; refresh and retry");
  }
  if (round.currentPlayerId !== action.actorId) {
    throw new GameRuleError("not_your_turn", "It is not your turn");
  }
  if (!Number.isSafeInteger(action.cardIndex)) {
    throw new GameRuleError("invalid_index", "Card position must be an integer");
  }
  const targetId = nextActiveNeighbor(round, action.actorId);
  if (!targetId) {
    throw new GameRuleError("no_target", "There is no eligible target");
  }
  const opponentHand = round.hands[targetId]!;
  if (action.cardIndex < 0 || action.cardIndex >= opponentHand.length) {
    throw new GameRuleError("invalid_index", "Selected card position is not valid");
  }

  const drawn = opponentHand[action.cardIndex]!;
  const targetHand = opponentHand.filter((_, i) => i !== action.cardIndex);
  const newActorHand = [...round.hands[action.actorId]!, drawn];
  const hands: Record<PlayerId, readonly Card[]> = {
    ...round.hands,
    [targetId]: targetHand,
    [action.actorId]: newActorHand,
  };
  const discarded = [...round.discarded];
  const finishOrder = [...round.finishOrder];
  const newlyFinished: PlayerId[] = [];

  if (targetHand.length === 0 && !finishOrder.includes(targetId)) {
    finishOrder.push(targetId);
    newlyFinished.push(targetId);
  }

  const active = round.playerOrder.filter((p) => hands[p]!.length > 0);
  if (active.length < 1) {
    throw new Error("King cannot disappear from all hands");
  }

  const createdPair = hasResolvablePair(newActorHand);
  const timerSecs = round.turnTimerSeconds ?? 45;

  if (createdPair) {
    const next: RoundState = {
      ...round,
      hands,
      discarded,
      finishOrder,
      initialPairsDone: round.initialPairsDone ?? round.playerOrder,
      pendingPairPlayerId: action.actorId,
      currentPlayerId: action.actorId,
      turnNumber: round.turnNumber + 1,
      version: round.version + 1,
      status: "playing",
      phase: "RESOLVING_PAIRS",
      turnDeadlineMs: timerSecs <= 0 ? null : nowMs + timerSecs * 1000,
      loserId: null,
      lastMove: {
        action: "draw",
        actorId: action.actorId,
        targetId,
        pairsRemoved: 0,
        finishedPlayerIds: newlyFinished,
        turnNumber: round.turnNumber + 1,
      },
    };
    assertRoundInvariants(next);
    return next;
  }

  const finished = active.length === 1;
  const loserId = finished ? active[0]! : null;
  if (loserId && !finishOrder.includes(loserId)) {
    finishOrder.push(loserId);
  }

  const workingRound: RoundState = { ...round, hands };
  const nextPlayerId = finished ? null : nextActiveNeighbor(workingRound, action.actorId);
  if (!finished && nextPlayerId === null) {
    throw new Error("No valid next player");
  }

  const next: RoundState = {
    ...round,
    hands,
    discarded,
    finishOrder,
    initialPairsDone: round.initialPairsDone ?? round.playerOrder,
    pendingPairPlayerId: null,
    currentPlayerId: nextPlayerId,
    turnNumber: round.turnNumber + 1,
    version: round.version + 1,
    status: finished ? "finished" : "playing",
    phase: finished ? "ROUND_COMPLETED" : "WAITING_FOR_DRAW",
    turnDeadlineMs: finished || timerSecs <= 0 ? null : nowMs + timerSecs * 1000,
    loserId,
    lastMove: {
      action: "draw",
      actorId: action.actorId,
      targetId,
      pairsRemoved: 0,
      finishedPlayerIds: newlyFinished,
      turnNumber: round.turnNumber + 1,
    },
  };
  assertRoundInvariants(next);
  return next;
}

/** Archive A `applyDraw` adapter over canonical `drawCard`. */
export function applyDraw(
  state: RoundState,
  uid: PlayerId,
  position: number,
): { state: RoundState; event: NonNullable<RoundState["lastMove"]> & { roundCompleted: boolean; loserUid: PlayerId | null } } {
  const next = drawCard(state, {
    actorId: uid,
    cardIndex: position,
    expectedVersion: state.version,
  });
  return {
    state: next,
    event: {
      ...next.lastMove!,
      roundCompleted: next.status === "finished",
      loserUid: next.loserId,
    },
  };
}

/** Archive A random legal card index selector for turn timer auto-play. */
export function autoDrawPosition(round: RoundState, rand: RandomInt = secureRandomInt): number {
  const targetId = drawTarget(round);
  return rand(round.hands[targetId]!.length);
}

/**
 * Auto-resolves a timed-out turn so an AFK player never deadlocks the table:
 * - If in `WAITING_FOR_DRAW`: draws a random legal card, and if that forms a pair, discards it cleanly.
 * - If in `RESOLVING_PAIRS`: discards the pending pair cleanly so play advances.
 */
export function autoDrawOnTimeout(
  round: RoundState,
  expectedVersion: number,
  nowMs = Date.now(),
  rand: RandomInt = secureRandomInt,
): RoundState {
  if (round.status !== "playing") {
    throw new GameRuleError("round_finished", "Round is not active");
  }
  if (round.version !== expectedVersion) {
    throw new GameRuleError("stale_version", "Turn version already advanced");
  }
  const phase = resolveEffectivePhase(round);
  if (phase === "RESOLVING_PAIRS") {
    const actor = round.pendingPairPlayerId;
    if (!actor) throw new GameRuleError("invalid_phase", "No pending pair player");
    const pair = findFirstPairCardIds(round.hands[actor] ?? []);
    if (!pair) throw new GameRuleError("invalid_phase", "No resolvable pair found");
    return discardPair(
      round,
      { actorId: actor, cardIds: pair, expectedVersion },
      nowMs,
    );
  }

  if (phase !== "WAITING_FOR_DRAW" || !round.currentPlayerId) {
    throw new GameRuleError("invalid_phase", "No timed turn is active");
  }
  const randomIndex = autoDrawPosition(round, rand);
  let next = drawCard(
    round,
    {
      actorId: round.currentPlayerId,
      cardIndex: randomIndex,
      expectedVersion,
    },
    nowMs,
  );
  if (next.phase === "RESOLVING_PAIRS" && next.pendingPairPlayerId) {
    const pair = findFirstPairCardIds(next.hands[next.pendingPairPlayerId] ?? []);
    if (pair) {
      next = discardPair(
        next,
        {
          actorId: next.pendingPairPlayerId,
          cardIds: pair,
          expectedVersion: next.version,
        },
        nowMs,
      );
    }
  }
  return next;
}

/** Everyone in finishing order, loser last. Only valid when round is finished. */
export function fullRanking(round: RoundState): PlayerId[] {
  if (round.status !== "finished" || !round.loserId) {
    throw new GameRuleError("round_active", "Round is not complete");
  }
  return [...round.finishOrder];
}

/**
 * Sanitized public view safe to broadcast to all room members.
 * Never includes `hands`, `discarded` card objects, or secret card identities.
 */
export function publicView(round: RoundState): PublicRoundState {
  const handCounts: Record<PlayerId, number> = {};
  for (const playerId of round.playerOrder) {
    handCounts[playerId] = round.hands[playerId]!.length;
  }
  const phase = resolveEffectivePhase(round);
  return {
    id: round.id,
    playerOrder: [...round.playerOrder],
    direction: round.direction,
    handCounts,
    finishOrder: [...round.finishOrder],
    initialPairsDone: [...(round.initialPairsDone ?? [])],
    pendingPairPlayerId: round.pendingPairPlayerId ?? null,
    currentPlayerId: round.currentPlayerId,
    drawTargetId:
      phase === "WAITING_FOR_DRAW" && round.currentPlayerId
        ? nextActiveNeighbor(round, round.currentPlayerId)
        : null,
    turnNumber: round.turnNumber,
    version: round.version,
    status: round.status,
    phase,
    turnDeadlineMs: round.turnDeadlineMs ?? null,
    loserId: round.loserId,
    discardCount: round.discarded.length,
    lastMove: round.lastMove,
  };
}

/**
 * Verifies all mathematical, phase, and security invariants of an El Shayeb round.
 * Supports manual initial pair removal (`RESOLVING_INITIAL_PAIRS`),
 * drawing (`WAITING_FOR_DRAW`), post-draw manual pair resolution (`RESOLVING_PAIRS`),
 * and finished round state (`ROUND_COMPLETED`).
 */
export function assertRoundInvariants(round: RoundState): void {
  assertPlayers(round.playerOrder);
  if (round.direction !== "clockwise" && round.direction !== "counterclockwise") {
    throw new Error("Invalid direction");
  }
  if (!Number.isSafeInteger(round.version) || round.version < 0) {
    throw new Error("Invalid version");
  }
  if (!Number.isSafeInteger(round.turnNumber) || round.turnNumber < 0) {
    throw new Error("Invalid turn number");
  }
  if (round.discarded.length % 2 !== 0) {
    throw new Error("Discard pile must contain complete pairs");
  }

  const phase = resolveEffectivePhase(round);
  const initialPairsDone = round.initialPairsDone ?? [];
  const pendingPairId = round.pendingPairPlayerId ?? null;

  const unique = new Set<string>();
  let cardCount = 0;
  let kingCount = 0;

  for (const p of round.playerOrder) {
    const hand = round.hands[p];
    if (!hand) throw new Error(`Missing hand for player ${p}`);
    for (const card of hand) {
      if (card.rank === "K") kingCount++;
      if (unique.has(card.id)) throw new Error(`Duplicated card ${card.id}`);
      if (
        !RANKS.includes(card.rank) ||
        !SUITS.includes(card.suit) ||
        card.id !== `${card.rank}:${card.suit}`
      ) {
        throw new Error("Invalid card");
      }
      unique.add(card.id);
      cardCount++;
    }

    const pairRemaining = hasResolvablePair(hand);
    if (phase === "RESOLVING_INITIAL_PAIRS") {
      if (initialPairsDone.includes(p) && pairRemaining) {
        throw new Error("Confirmed player still holds a resolvable pair");
      }
    } else if (phase === "RESOLVING_PAIRS") {
      if (p !== pendingPairId && pairRemaining) {
        throw new Error("Non-pending player holds a resolvable pair");
      }
    } else if (pairRemaining) {
      throw new Error("Resolvable pair left in hand");
    }
  }

  for (let i = 0; i < round.discarded.length; i += 2) {
    const a = round.discarded[i]!;
    const b = round.discarded[i + 1]!;
    if (a.rank !== b.rank || a.rank === "K") throw new Error("Invalid discard pair");
    for (const card of [a, b]) {
      if (
        !RANKS.includes(card.rank) ||
        !SUITS.includes(card.suit) ||
        card.id !== `${card.rank}:${card.suit}`
      ) {
        throw new Error("Invalid discard card");
      }
      if (unique.has(card.id)) throw new Error(`Duplicated card ${card.id}`);
      unique.add(card.id);
      cardCount++;
    }
  }

  if (cardCount !== DECK_SIZE || unique.size !== DECK_SIZE || kingCount !== 1) {
    throw new Error("Card conservation violated");
  }
  if (new Set(round.finishOrder).size !== round.finishOrder.length) {
    throw new Error("Duplicate finishing player");
  }
  if (round.finishOrder.some((p) => !round.playerOrder.includes(p))) {
    throw new Error("Unknown finishing player");
  }
  if (new Set(initialPairsDone).size !== initialPairsDone.length) {
    throw new Error("Duplicate initialPairsDone entry");
  }

  const active = round.playerOrder.filter((p) => round.hands[p]!.length > 0);
  if (round.status === "playing") {
    if (round.loserId !== null) throw new Error("Playing round cannot have loser");
    if (round.finishOrder.length + active.length !== round.playerOrder.length) {
      throw new Error("Player accounting error");
    }

    if (phase === "RESOLVING_INITIAL_PAIRS") {
      if (active.length < 2) throw new Error("Initial phase needs at least two active players");
      if (round.currentPlayerId !== null || pendingPairId !== null) {
        throw new Error("Draw turn cannot be active during initial pairs");
      }
    } else if (phase === "RESOLVING_PAIRS") {
      if (!pendingPairId || round.currentPlayerId !== pendingPairId) {
        throw new Error("Pending pair resolver missing");
      }
      if (!hasResolvablePair(round.hands[pendingPairId]!)) {
        throw new Error("Pending pair resolver has no pair");
      }
      if (active.length < 1) {
        throw new Error("Playing round needs at least one active player");
      }
    } else {
      if (active.length < 2) throw new Error("Playing round needs at least two active players");
      if (!round.currentPlayerId || !active.includes(round.currentPlayerId)) {
        throw new Error("Active player missing");
      }
      if (pendingPairId !== null) {
        throw new Error("Unexpected pendingPairPlayerId in draw phase");
      }
    }
  } else {
    if (active.length !== 1 || round.currentPlayerId !== null || pendingPairId !== null) {
      throw new Error("Invalid finished round state");
    }
    if (round.loserId !== active[0]) throw new Error("Loser must be last active player");
    if (
      round.hands[active[0]!]!.length !== 1 ||
      round.hands[active[0]!]![0]!.rank !== "K"
    ) {
      throw new Error("Loser must hold only the King");
    }
    if (
      round.finishOrder.length !== round.playerOrder.length ||
      round.finishOrder.at(-1) !== round.loserId
    ) {
      throw new Error("Finished round ranking is incorrect");
    }
  }

  for (const p of round.playerOrder) {
    if (p !== round.loserId && round.finishOrder.includes(p) && round.hands[p]!.length !== 0) {
      throw new Error("Finished player still has cards");
    }
  }
}

export const assertInvariants = assertRoundInvariants;
