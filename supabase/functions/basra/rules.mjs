export const rank = (card) => card % 13 + 1;
export const komi = (card) => card === 19;
export const special = (card) => rank(card) === 11 || komi(card);
const team = (seat) => seat % 2;
const partitions = (n, low = 1) => n === 0 ? [[]] :
  Array.from({ length: Math.max(0, n - low + 1) }, (_, i) => i + low)
    .flatMap((x) => partitions(n - x, x).map((tail) => [x, ...tail]));
const patterns = Array.from({ length: 11 }, (_, i) => partitions(i));

function groups(card, floor) {
  if (special(card)) return floor.length ? [floor] : [];
  const n = rank(card);
  if (n > 10) return floor.filter((c) => rank(c) === n).map((c) => [c]);
  const byRank = Array.from({ length: 11 }, (_, value) => floor.filter((c) => rank(c) === value));
  return patterns[n].flatMap((pattern) => {
    const offset = Array(11).fill(0);
    const group = pattern.map((r) => byRank[r][offset[r]++]);
    return group.includes(undefined) ? [] : [group];
  });
}

export function plan(card, floor) {
  let left = [...floor];
  const captured = [];
  while (true) {
    const [group] = groups(card, left).sort((a, b) => b.length - a.length);
    if (!group) return captured;
    captured.push(...group);
    left = left.filter((c) => !group.includes(c));
  }
}

export function valid(card, floor, selected) {
  if (!Array.isArray(selected) || selected.length > floor.length ||
      new Set(selected).size !== selected.length || selected.some((c) => !floor.includes(c))) return false;
  if (special(card)) return selected.length === floor.length;
  if (groups(card, floor.filter((c) => !selected.includes(c))).length) return false;
  const n = rank(card);
  if (n > 10) return selected.every((c) => rank(c) === n);
  const counts = Array(11).fill(0);
  for (const c of selected) {
    if (rank(c) > n) return false;
    counts[rank(c)]++;
  }
  const seen = new Set();
  function partition() {
    const low = counts.findIndex((count) => count > 0);
    if (low < 0) return true;
    const key = counts.join("");
    if (seen.has(key)) return false;
    seen.add(key);
    for (const pattern of patterns[n]) {
      if (pattern[0] !== low) continue;
      const used = [];
      for (const r of pattern) {
        if (!counts[r]) break;
        counts[r]--;
        used.push(r);
      }
      const ok = used.length === pattern.length && partition();
      for (const r of used) counts[r]++;
      if (ok) return true;
    }
    return false;
  }
  return partition();
}

export function sweep(card, floor, captured) {
  return floor.length > 0 && captured.length === floor.length && rank(card) !== 11 &&
    (!komi(card) || floor.every((c) => rank(c) <= 10) &&
      floor.reduce((sum, c) => sum + rank(c), 0) <= 10);
}

const bonus = (card) => card === 22 ? 3 : card === 27 ? 2 :
  rank(card) === 1 || rank(card) === 11 ? 1 : 0;

function deal(s) {
  for (let i = 0; i < 4; i++) {
    for (let offset = 1; offset <= s.seats; offset++) {
      s.hands[(s.dealer + offset) % s.seats].push(s.stock.shift());
    }
  }
}

export function start(settings, previous, deck) {
  if (deck.length !== 52 || new Set(deck).size !== 52 ||
      deck.some((c) => !Number.isInteger(c) || c < 0 || c >= 52) ||
      previous && (!previous.points || previous.winner !== null)) throw new Error("invalid deal");
  const s = {
    ...settings, dealer: ((previous?.dealer ?? -1) + 1) % settings.seats,
    round: (previous?.round ?? 0) + 1, floor: [], stock: [...deck],
    hands: Array.from({ length: settings.seats }, () => []), piles: [[], []],
    basras: [0, 0], totals: previous ? [...previous.totals] : [0, 0],
    carry: previous?.carry ?? 0, points: null, winner: null,
    lastCard: null, lastCapture: null, lastBasra: false,
  };
  s.turn = (s.dealer + 1) % s.seats;
  deal(s);
  const buried = [];
  while (s.floor.length < 4) {
    const card = s.stock.shift();
    (special(card) ? buried : s.floor).push(card);
  }
  s.stock.push(...buried);
  return s;
}

export function play(old, seat, card, capture) {
  if (!old || old.points || old.turn !== seat ||
      !old.hands[seat]?.includes(card) || !valid(card, old.floor, capture)) throw new Error("invalid move");
  const s = structuredClone(old);
  const side = team(seat);
  s.hands[seat] = s.hands[seat].filter((c) => c !== card);
  s.lastCard = card;
  s.lastBasra = sweep(card, s.floor, capture);
  if (capture.length) {
    s.floor = s.floor.filter((c) => !capture.includes(c));
    s.piles[side].push(card, ...capture);
    s.lastCapture = side;
    if (s.lastBasra) s.basras[side]++;
  } else s.floor.push(card);
  s.turn = (seat + 1) % s.seats;
  if (s.hands.some((h) => h.length)) return s;
  if (s.stock.length) {
    deal(s);
    return s;
  }
  s.piles[s.lastCapture ?? side].push(...s.floor);
  s.floor = [];
  const counts = s.piles.map((p) => p.length);
  const tie = counts[0] === counts[1];
  s.points = s.scoring === "count" ? counts : s.piles.map((pile, i) =>
    pile.reduce((sum, c) => sum + bonus(c), 0) + s.basras[i] * 10 +
      (counts[i] > counts[1 - i] ? 30 + s.carry : 0));
  s.carry = s.scoring === "traditional" && tie ? s.carry + 30 : 0;
  s.totals = s.totals.map((previous, i) => previous + s.points[i]);
  if (Math.max(...s.totals) >= s.target && s.totals[0] !== s.totals[1]) {
    s.winner = s.totals[0] > s.totals[1] ? 0 : 1;
  }
  return s;
}

export function view(s, seat) {
  if (!s) return null;
  return {
    seat, seats: s.seats, scoring: s.scoring, target: s.target, turn: s.turn,
    dealer: s.dealer, round: s.round, stock: s.stock.length, floor: [...s.floor],
    hand: [...s.hands[seat]], counts: s.hands.map((h) => h.length),
    piles: s.piles.map((p) => p.length), basras: s.basras, totals: s.totals,
    points: s.points, carry: s.carry, lastCard: s.lastCard, lastBasra: s.lastBasra,
    winner: s.winner, challenge: s.challenge ?? null,
  };
}

/// Validate the authenticated player's command against the latest locked
/// revision. The caller commits the returned state through the database CAS.
export function executeRoomAction(room, actor, command, deckForRound) {
  const seat = room.members.findIndex((member) => member.uid === actor);
  if (seat < 0) throw new Error("basra_forbidden");
  if (room.version !== command.version) throw new Error("basra_stale");
  if (command.op === "move") return play(room.table, seat, command.card, command.capture);
  if (command.op === "challenge") {
    const challenge = room.table?.challenge;
    if (!challenge || challenge.side !== team(seat)) throw new Error("basra_forbidden");
    if (challenge.status !== "pending" || !["completed", "skipped"].includes(command.status)) {
      throw new Error("invalid move");
    }
    return {...room.table, challenge: {...challenge, status: command.status}};
  }
  if (seat !== 0) throw new Error("basra_forbidden");
  if (!["start", "next"].includes(command.op) || room.members.length !== room.seats ||
      (command.op === "start") !== (room.table === null)) throw new Error("invalid deal");
  return start(
    {seats: room.seats, scoring: room.scoring, target: room.target},
    room.table, deckForRound(),
  );
}
