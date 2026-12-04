import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';

if (!process.argv.includes('--live')) {
  throw new Error('Pass --live to create temporary QA guest sessions and private rooms.');
}

const config = await readFile(new URL('../lib/config/supabase_config.dart', import.meta.url), 'utf8');
const defaults = [...config.matchAll(/defaultValue:\s*'([^']+)'/g)].map((match) => match[1]);
const base = process.env.SUPABASE_URL ?? defaults[0];
const key = process.env.SUPABASE_ANON_KEY ?? defaults[1];
const runId = randomUUID().slice(0, 8);

async function request(path, { session, body } = {}) {
  const response = await fetch(new URL(path, base), {
    method: body === undefined ? 'GET' : 'POST',
    body: body === undefined ? undefined : JSON.stringify(body),
    headers: {
      apikey: key,
      'content-type': 'application/json',
      ...(session && { authorization: 'Bearer ' + session.token }),
    },
    signal: AbortSignal.timeout(20000),
  });
  const data = await response.json();
  if (!response.ok) {
    throw new Error(`${body?.action ?? path}: HTTP ${response.status} ${data.code ?? data.error_code ?? ''} ${data.error ?? data.message ?? ''}`);
  }
  return data;
}

const game = (session, action, fields = {}) =>
  request('/functions/v1/game', { session, body: { action, ...fields } });

function subscribe(session, roomId, filters = [['chat_messages', 'INSERT']]) {
  const url = new URL('/realtime/v1/websocket', base.replace(/^https:/, 'wss:'));
  url.searchParams.set('apikey', key);
  url.searchParams.set('vsn', '1.0.0');
  const socket = new WebSocket(url);
  const topic = 'realtime:production-qa-' + randomUUID();
  const events = [];
  const lifecycle = [];
  const ready = new Promise((resolve, reject) => {
    const timeout = setTimeout(() => {
      socket.close();
      reject(new Error('Realtime subscription timed out'));
    }, 15000);
    socket.addEventListener('open', () => socket.send(JSON.stringify({
      topic, event: 'phx_join', ref: '1',
      payload: {
        access_token: session.token,
        config: { broadcast: { self: false }, presence: { enabled: false },
          postgres_changes: filters.map(([table, event, column = 'room_id']) => ({ event, schema: 'public',
            table, filter: column + '=eq.' + roomId })) },
      },
    })), { once: true });
    socket.addEventListener('message', ({ data }) => {
      const item = JSON.parse(data);
      lifecycle.push(item.event === 'system' ? (item.payload.status + ': ' + item.payload.message) : item.event);
      if (item.event === 'phx_reply' && item.ref === '1') {
        clearTimeout(timeout);
        if (item.payload.status === 'ok' && item.payload.response.postgres_changes?.length === filters.length) {
          resolve();
        } else {
          socket.close();
          reject(new Error('Realtime did not acknowledge the room filters'));
        }
      } else if (item.event === 'postgres_changes') {
        events.push(item.payload.data.record);
      }
    });
    socket.addEventListener('error', () => {
      clearTimeout(timeout);
      reject(new Error('Realtime WebSocket transport failed'));
    }, { once: true });
  });
  return { socket, ready, events, lifecycle };
}

async function waitForChat(connection, text, type) {
  await waitForRealtime(connection, (record) => record.text === text && record.type === type, type);
}

async function waitForRealtime(connection, matches, description) {
  for (let attempt = 0; attempt < 30; attempt++) {
    if (connection.events.some(matches)) return;
    await new Promise((resolve) => setTimeout(resolve, 300));
  }
  throw new Error('Realtime did not deliver ' + description + ' (' + connection.lifecycle.join(', ') + ')');
}

function findPair(cards) {
  const firstByRank = new Map();
  for (const card of cards) {
    if (card.rank === 'K') continue;
    if (firstByRank.has(card.rank)) return [firstByRank.get(card.rank), card.id];
    firstByRank.set(card.rank, card.id);
  }
  return null;
}

const realtimeOnly = process.argv.includes('--realtime-only');
const challengeV2 = process.argv.includes('--challenge-v2');
const filter = process.argv.slice(2).find((argument) => /^--seats=[2-6]$/.test(argument));
const sizes = realtimeOnly ? [2] : filter ? [Number(filter.at(-1))] : [2, 3, 4, 5, 6];
const guestCount = Math.max(...sizes);
const guests = [];
for (let i = 0; i < guestCount; i++) {
  const session = await request('/auth/v1/signup', { body: {} });
  assert.ok(session.user?.is_anonymous);
  guests.push({ uid: session.user.id, token: session.access_token, nickname: 'QA ' + runId + ' ' + (i + 1) });
}

async function exerciseRoom(seats) {
  const players = guests.slice(0, seats);
  const [host, guest] = players;
  const rounds = seats === 2 ? 5 : 1;
  const { roomId, code } = await game(host, 'createRoom', {
    nickname: host.nickname, title: 'QA ' + runId + ' ' + seats,
    maxPlayers: seats, totalRounds: rounds, challengeMode: challengeV2 ? 'every_round' : 'disabled',
    ...(challengeV2 && {
      challengeLevel: 'awkward',
      customChallenges: [{ title: 'إذاعة القعدة', description: 'اعمل نشرة أخبار عن ورق اللعب.', seconds: 15 }],
    }),
    direction: seats % 2 === 0 ? 'clockwise' : 'counterclockwise',
    visibility: 'private', turnTimerSeconds: 0,
  });
  assert.ok(roomId && code);
  const state = (session) => game(session, 'getRoomState', { roomId });
  const makeMove = (session, action, round, fields = {}) => game(session, action, {
    roomId, expectedVersion: round.version, actionId: randomUUID(), ...fields,
  });

  for (const player of players.slice(1)) {
    const joined = await game(player, 'joinRoomByCode', { code, nickname: player.nickname });
    assert.equal(joined.roomId, roomId);
    await game(player, 'setPlayerReady', { roomId, ready: true });
  }
  await game(host, 'startGame', { roomId });
  console.log('Production room started with ' + seats + ' authenticated clients and code-based joins.');

  if (seats === 2) {
    const before = await state(guest);
    const authRows = await request('/rest/v1/player_hands?select=user_id,cards&room_id=eq.' + roomId, { session: guest });
    assert.deepEqual(authRows.map((row) => row.user_id), [guest.uid]);
    assert.ok(before.ownHand.length > 0, 'Private snapshot should contain the dealt cards');
    assert.deepEqual(before.ownHand, authRows[0].cards);
    const original = subscribe(guest, roomId);
    try {
      await original.ready;
      await new Promise((resolve) => setTimeout(resolve, 1000));
      await game(host, 'sendRoomMessage', { roomId, text: 'QA message ' + runId, type: 'user' });
      await waitForChat(original, 'QA message ' + runId, 'user');
    } finally {
      original.socket.close();
    }
    const resumed = subscribe(guest, roomId, [
      ['chat_messages', 'INSERT'], ['game_states', 'UPDATE'], ['player_hands', 'UPDATE'],
    ]);
    try {
      await resumed.ready;
      const after = await state(guest);
      assert.deepEqual(after.ownHand, before.ownHand);
      assert.deepEqual(after.scores, before.scores);
      await new Promise((resolve) => setTimeout(resolve, 1100));
      await game(host, 'sendRoomMessage', { roomId, text: 'QA reaction ' + runId, type: 'reaction' });
      await waitForChat(resumed, 'QA reaction ' + runId, 'reaction');
      console.log('Production Realtime: message, socket rejoin, same private hand and scores, and reaction delivered.');
      if (realtimeOnly) {
        const hostState = await state(host);
        const pair = findPair(hostState.ownHand);
        const round = hostState.publicRound;
        if (pair) {
          await makeMove(host, 'discardPair', round, { cardIds: pair });
        } else {
          await makeMove(host, 'confirmInitialPairs', round);
        }
        await waitForRealtime(resumed, (record) => record.public_state?.version === round.version + 1, 'game state update');
        await waitForRealtime(resumed, (record) => record.user_id === guest.uid && record.version === round.version + 1, 'private hand update');
        assert.ok(!resumed.events.some((record) => record.user_id === host.uid && Array.isArray(record.cards)));
        console.log('Production Realtime: other-player action updated the public state and only the subscriber’s private hand.');
        return;
      }
    } finally {
      resumed.socket.close();
    }
  }

  const usedChallenges = new Set();
  let actions = 0;
  for (let roundNumber = 1; roundNumber <= rounds; roundNumber++) {
    const dealt = await Promise.all(players.map(state));
    const cards = dealt.flatMap((snapshot) => snapshot.ownHand);
    assert.equal(cards.length, 49);
    assert.equal(new Set(cards.map((card) => card.id)).size, 49);
    assert.deepEqual(cards.filter((card) => card.rank === 'K').map((card) => card.suit), ['hearts']);

    let snapshot = dealt[0];
    while (snapshot.room.status === 'playing') {
      const round = snapshot.publicRound;
      const actorId = round.phase === 'RESOLVING_INITIAL_PAIRS'
        ? round.playerOrder.find((uid) => !round.initialPairsDone.includes(uid))
        : (round.pendingPairPlayerId ?? round.currentPlayerId);
      const actor = players.find((player) => player.uid === actorId);
      assert.ok(actor, 'Missing actor for phase ' + round.phase);
      if (round.phase === 'WAITING_FOR_DRAW') {
        await makeMove(actor, 'drawCard', round, { cardIndex: Math.floor(Math.random() * round.handCounts[round.drawTargetId]) });
      } else {
        const privateState = await state(actor);
        const pair = findPair(privateState.ownHand);
        if (pair) {
          await makeMove(actor, 'discardPair', round, { cardIds: pair });
        } else {
          assert.equal(round.phase, 'RESOLVING_INITIAL_PAIRS');
          await makeMove(actor, 'confirmInitialPairs', round);
        }
      }
      assert.ok(++actions < 1000, 'Room failed to complete within 1000 legal moves');
      snapshot = await state(host);
    }

    assert.ok(snapshot.publicRound.loserId);
    assert.equal(Object.values(snapshot.publicRound.handCounts).reduce((sum, value) => sum + value, 0), 1);
    const points = Object.values(snapshot.scores).reduce((sum, value) => sum + value, 0);
    assert.equal(points, roundNumber * seats * (seats - 1) / 2);
    assert.equal(snapshot.room.status, roundNumber === rounds ? 'finished' : 'round_results');
    console.log(`Production room ${seats} seats: round ${roundNumber}/${rounds} finished, cumulative score ${points}.`);
    if (challengeV2) {
      const loser = players.find((player) => player.uid === snapshot.publicRound.loserId);
      const otherPlayers = players.filter((player) => player.uid !== loser.uid);
      const [other] = otherPlayers;
      const action = (session, op, revision, options) =>
        game(session, 'challengeV2', { roomId, op, revision, ...options });
      const closed = (await state(loser)).challengeV2;
      assert.equal(closed.status, 'offered');
      assert.equal(closed.mine, true);
      assert.equal(closed.challenge, null);
      assert.equal(closed.slots, undefined);
      assert.equal((await state(other)).challengeV2.mine, false);
      await assert.rejects(action(other, 'choose', closed.revision, { slot: 0 }), /HTTP 403/);
      const connection = roundNumber === 1 ? subscribe(other, roomId, [['rooms', 'UPDATE', 'id']]) : null;
      try {
        if (connection) await connection.ready;
        const fresh = await action(loser, 'redraw', closed.revision);
        assert.notEqual(fresh.revision, closed.revision);
        const revealed = await action(loser, 'choose', fresh.revision, { slot: 1 });
        assert.equal(revealed.status, 'revealed');
        assert.equal(revealed.pickedSlot, 1);
        assert.ok(revealed.challenge?.description);
        assert.ok(!usedChallenges.has(revealed.challenge.id));
        usedChallenges.add(revealed.challenge.id);
        if (connection) await waitForRealtime(connection, (event) => event.id === roomId, 'challenge room update');
        assert.deepEqual((await state(other)).challengeV2.challenge, revealed.challenge);
        if (roundNumber === 2) {
          assert.equal((await action(loser, 'skip', fresh.revision)).status, 'skipped');
        } else {
          const clock = await action(loser, 'timer', fresh.revision);
          assert.ok(Date.parse(clock.deadline) > Date.now());
          assert.equal((await action(loser, 'submit', fresh.revision)).status, 'voting');
          for (const voter of otherPlayers) {
            await action(voter, 'vote', fresh.revision, { approved: voter === other });
          }
          const result = (await state(loser)).challengeV2;
          assert.equal(result.status, 'completed');
          assert.equal(result.votesFor, 1);
          assert.equal(result.votesAgainst, otherPlayers.length - 1);
        }
      } finally {
        connection?.socket.close();
      }
      console.log(`Production Challenge V2: verified round ${roundNumber}/${rounds} for ${seats} players.`);
    }
    if (roundNumber < rounds) await game(host, 'advanceToNextRound', { roomId });
  }
}

for (const seats of sizes) {
  await exerciseRoom(seats);
}
