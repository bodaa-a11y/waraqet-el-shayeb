import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';

if (!process.argv.includes('--live')) {
  throw new Error('Pass --live to benchmark against hosted Supabase + live Egyptian radio streams.');
}

const config = await readFile(new URL('../lib/config/supabase_config.dart', import.meta.url), 'utf8');
const defaults = [...config.matchAll(/defaultValue:\s*'([^']+)'/g)].map((m) => m[1]);
const base = process.env.SUPABASE_URL ?? defaults[0];
const key = process.env.SUPABASE_ANON_KEY ?? defaults[1];

async function req(path, { session, body } = {}) {
  const t0 = performance.now();
  const res = await fetch(new URL(path, base), {
    method: body === undefined ? 'GET' : 'POST',
    body: body === undefined ? undefined : JSON.stringify(body),
    headers: {
      apikey: key,
      'content-type': 'application/json',
      ...(session && { authorization: `Bearer ${session.token}` }),
    },
    signal: AbortSignal.timeout(20000),
  });
  const ms = Math.round(performance.now() - t0);
  const text = await res.text();
  const data = text ? JSON.parse(text) : null;
  if (!res.ok) {
    throw new Error(`${path} HTTP ${res.status}: ${text}`);
  }
  return { data, ms };
}

const game = (session, action, fields = {}) =>
  req('/functions/v1/game', { session, body: { action, ...fields } });

async function signup(label) {
  const { data, ms } = await req('/auth/v1/signup', { body: {} });
  return {
    label,
    uid: data.user.id,
    token: data.access_token,
    ms,
  };
}

function findFirstPair(cards) {
  const seen = new Map();
  for (const c of cards) {
    if (!c || (c.rank === 'K' && c.suit === 'hearts')) continue;
    const prev = seen.get(c.rank);
    if (prev) return [prev.id, c.id];
    seen.set(c.rank, c);
  }
  return null;
}

function connectSyncSocket(session, roomId) {
  const url = new URL('/realtime/v1/websocket', base.replace(/^https:/, 'wss:'));
  url.searchParams.set('apikey', key);
  url.searchParams.set('vsn', '1.0.0');
  const socket = new WebSocket(url);

  const walTopic = `realtime:bench-wal-${randomUUID()}`;
  const bcastTopic = `realtime:room_sync:${roomId}`;
  const walEvents = [];
  const broadcastEvents = [];

  let walOk = false;
  let bcastOk = false;
  let resolveReady;
  let rejectReady;
  const ready = new Promise((resolve, reject) => {
    resolveReady = resolve;
    rejectReady = reject;
  });
  const timer = setTimeout(() => {
    socket.close();
    rejectReady(new Error('Realtime connect timed out'));
  }, 15000);

  socket.addEventListener('open', () => {
    socket.send(
      JSON.stringify({
        topic: walTopic,
        event: 'phx_join',
        ref: '1',
        payload: {
          access_token: session.token,
          config: {
            broadcast: { self: false },
            presence: { enabled: false },
            postgres_changes: [
              { event: '*', schema: 'public', table: 'game_states', filter: `room_id=eq.${roomId}` },
            ],
          },
        },
      }),
    );
    socket.send(
      JSON.stringify({
        topic: bcastTopic,
        event: 'phx_join',
        ref: '2',
        payload: {
          access_token: session.token,
          config: { broadcast: { self: true }, presence: { enabled: false } },
        },
      }),
    );
  });

  socket.addEventListener('message', ({ data }) => {
    const msg = JSON.parse(data);
    if (msg.event === 'phx_reply') {
      if (msg.ref === '1' && msg.payload?.status === 'ok') walOk = true;
      if (msg.ref === '2' && msg.payload?.status === 'ok') bcastOk = true;
      if (walOk && bcastOk) {
        clearTimeout(timer);
        resolveReady();
      }
    } else if (msg.event === 'postgres_changes') {
      walEvents.push({ at: performance.now(), record: msg.payload?.data?.record });
    } else if (msg.event === 'broadcast' && msg.payload?.event === 'round_delta') {
      broadcastEvents.push({ at: performance.now(), payload: msg.payload?.payload });
    }
  });

  socket.addEventListener('error', () => {
    clearTimeout(timer);
    rejectReady(new Error('Realtime socket error'));
  });

  return { socket, ready, walEvents, broadcastEvents };
}

async function waitFor(fn, timeoutMs = 8000) {
  const deadline = performance.now() + timeoutMs;
  while (performance.now() < deadline) {
    const val = fn();
    if (val) return val;
    await new Promise((r) => setTimeout(r, 25));
  }
  return null;
}

const report = {
  baseline: {
    edge_getRoomState_ms: 2179,
    discardPair_http_ms: 1531,
    discardPair_wal_e2e_ms: 2026,
  },
  after: {},
  functionalChecks: {},
  radioStreams: [],
};

const host = await signup('BenchHost');
const guest = await signup('BenchGuest');
let roomId = null;

try {
  const created = await game(host, 'createRoom', {
    nickname: host.label,
    avatarId: 'avatar_1',
    title: 'Benchmark Room',
    maxPlayers: 2,
    totalRounds: 5,
    direction: 'clockwise',
    visibility: 'private',
    challengeMode: 'every_round',
    turnTimerSeconds: 45,
  });
  roomId = created.data.roomId;
  report.after.createRoom_ms = created.ms;

  const joined = await game(guest, 'joinRoom', {
    code: created.data.code,
    nickname: guest.label,
    avatarId: 'avatar_2',
  });
  report.after.joinRoom_ms = joined.ms;

  const readyRes = await game(guest, 'setReady', { roomId, ready: true });
  report.after.setReady_ms = readyRes.ms;

  const startRes = await game(host, 'startGame', { roomId });
  report.after.startGame_ms = startRes.ms;
  assert.ok(startRes.data.publicRound, 'startGame HTTP response must include publicRound');
  assert.ok(Array.isArray(startRes.data.ownHand), 'startGame HTTP response must include ownHand');

  // Compare rpc_get_room_bundle vs Edge getRoomState (warm calls)
  const bundle1 = await req('/rest/v1/rpc/rpc_get_room_bundle', {
    session: host,
    body: { p_room: roomId },
  });
  const bundle2 = await req('/rest/v1/rpc/rpc_get_room_bundle', {
    session: guest,
    body: { p_room: roomId },
  });
  const edgeGet = await game(host, 'getRoomState', { roomId });
  report.after.rpc_get_room_bundle_ms = bundle1.ms;
  report.after.rpc_get_room_bundle_warm_ms = bundle2.ms;
  report.after.edge_getRoomState_ms = edgeGet.ms;

  assert.equal(bundle1.data.players.length, 2);
  assert.ok(bundle1.data.ownHand.length >= 24);
  assert.ok(bundle2.data.ownHand.length >= 24);
  const hostIds = new Set(bundle1.data.ownHand.map((c) => c.id));
  for (const c of bundle2.data.ownHand) {
    assert.equal(hostIds.has(c.id), false, 'RLS leaked cards between players');
  }
  report.functionalChecks.singleRoundtripBundleAndRls = true;

  // Connect Client B WebSocket (Broadcast + Postgres WAL)
  const wsGuest = connectSyncSocket(guest, roomId);
  await wsGuest.ready;

  const wsHost = connectSyncSocket(host, roomId);
  await wsHost.ready;

  // Measure discardPair HTTP (returns delta immediately!), Broadcast E2E, and WAL E2E
  let currentRound = bundle1.data.publicRound;
  let hostHand = bundle1.data.ownHand;
  let guestHand = bundle2.data.ownHand;

  const hostPair = findFirstPair(hostHand);
  assert.ok(hostPair, 'Host initial hand should have at least one pair');
  const dupActionId = `bench_dup_${randomUUID()}`;
  const tStart = performance.now();
  const discardRes = await game(host, 'discardPair', {
    roomId,
    cardIds: hostPair,
    expectedVersion: currentRound.version,
    actionId: dupActionId,
  });
  report.after.discardPair_http_ms = discardRes.ms;
  assert.ok(discardRes.data.publicRound, 'discardPair must return publicRound directly');
  assert.ok(Array.isArray(discardRes.data.ownHand), 'discardPair must return ownHand directly');

  const expectedVer = discardRes.data.publicRound.version;
  const bcastHit = await waitFor(
    () => wsGuest.broadcastEvents.find((e) => e.payload?.publicRound?.version === expectedVer),
    5000,
  );
  const walHit = await waitFor(
    () => wsGuest.walEvents.find((e) => e.record?.version === expectedVer),
    8000,
  );
  report.after.discardPair_broadcast_e2e_ms = bcastHit ? Math.round(bcastHit.at - tStart) : null;
  report.after.discardPair_wal_e2e_ms = walHit ? Math.round(walHit.at - tStart) : null;

  // Idempotency duplicate-action check
  const dupRes = await game(host, 'discardPair', {
    roomId,
    cardIds: hostPair,
    expectedVersion: currentRound.version,
    actionId: dupActionId,
  });
  assert.equal(dupRes.data.applied, false);
  assert.equal(dupRes.data.alreadyApplied, true);
  report.functionalChecks.idempotentDuplicateAction = true;

  // Simulate disconnect on Host socket, finish remaining initial pairs & one draw via Guest, then reconnect Host
  wsHost.socket.close();
  currentRound = discardRes.data.publicRound;
  hostHand = discardRes.data.ownHand;

  while (true) {
    const p = findFirstPair(hostHand);
    if (!p) break;
    const r = await game(host, 'discardPair', {
      roomId,
      cardIds: p,
      expectedVersion: currentRound.version,
      actionId: `bench_${randomUUID()}`,
    });
    currentRound = r.data.publicRound;
    hostHand = r.data.ownHand;
  }
  while (true) {
    const p = findFirstPair(guestHand);
    if (!p) break;
    const r = await game(guest, 'discardPair', {
      roomId,
      cardIds: p,
      expectedVersion: currentRound.version,
      actionId: `bench_${randomUUID()}`,
    });
    currentRound = r.data.publicRound;
    guestHand = r.data.ownHand;
  }

  if (currentRound.phase === 'RESOLVING_INITIAL_PAIRS') {
    if (!currentRound.initialPairsDone.includes(host.uid)) {
      const r = await game(host, 'confirmInitialPairs', {
        roomId,
        expectedVersion: currentRound.version,
        actionId: `bench_${randomUUID()}`,
      });
      currentRound = r.data.publicRound;
    }
    if (
      currentRound.phase === 'RESOLVING_INITIAL_PAIRS' &&
      !currentRound.initialPairsDone.includes(guest.uid)
    ) {
      const r = await game(guest, 'confirmInitialPairs', {
        roomId,
        expectedVersion: currentRound.version,
        actionId: `bench_${randomUUID()}`,
      });
      currentRound = r.data.publicRound;
    }
  }

  // Host reconnects cleanly and fetches authoritative state bundle
  const wsHostReconnected = connectSyncSocket(host, roomId);
  await wsHostReconnected.ready;
  const recovered = await req('/rest/v1/rpc/rpc_get_room_bundle', {
    session: host,
    body: { p_room: roomId },
  });
  report.after.reconnect_bundle_ms = recovered.ms;
  assert.equal(recovered.data.publicRound.version, currentRound.version);
  assert.equal(
    recovered.data.ownHand.length,
    recovered.data.publicRound.handCounts[host.uid],
  );
  report.functionalChecks.reconnectAndStateRecovery = true;

  wsGuest.socket.close();
  wsHostReconnected.socket.close();
} finally {
  if (roomId) {
    try {
      await game(host, 'leaveRoom', { roomId });
    } catch (_) {}
  }
}

// Verify all configured Egyptian radio stations from lib/core/music/radio_station.dart
const radioDart = await readFile(new URL('../lib/core/music/radio_station.dart', import.meta.url), 'utf8');
const urlMatches = [...radioDart.matchAll(/streamUrl:\s*'([^']+)'/g)].map((m) => m[1]);
assert.ok(urlMatches.length >= 7, 'Expected at least 7 Egyptian radio stations');

for (const streamUrl of urlMatches) {
  assert.equal(streamUrl.startsWith('https://'), true);
  assert.equal(streamUrl.includes('supabase.co'), false, 'Radio audio must never proxy through Supabase');
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 8000);
  const t0 = performance.now();
  try {
    const res = await fetch(streamUrl, {
      method: 'GET',
      signal: controller.signal,
      headers: { 'user-agent': 'WaraqetElShayeb/1.5' },
    });
    const reader = res.body?.getReader();
    const firstChunk = reader ? await reader.read() : { value: new Uint8Array(0) };
    controller.abort();
    const bytes = firstChunk.value?.byteLength ?? 0;
    const connectMs = Math.round(performance.now() - t0);
    assert.equal(res.status, 200, `${streamUrl} returned HTTP ${res.status}`);
    assert.ok(bytes > 0, `${streamUrl} yielded 0 audio bytes`);
    report.radioStreams.push({
      url: streamUrl,
      status: res.status,
      contentType: res.headers.get('content-type'),
      firstChunkBytes: bytes,
      connectMs,
    });
  } finally {
    clearTimeout(timeout);
  }
}

// Confirm zero local audio files or music storage buckets exist in Supabase code paths
const musicControllerSrc = await readFile(
  new URL('../lib/core/music/qada_music_controller.dart', import.meta.url),
  'utf8',
);
const musicEngineSrc = await readFile(
  new URL('../lib/core/music/qada_music_engine.dart', import.meta.url),
  'utf8',
);
assert.equal(/supabase|MediaStorageService|functions\.invoke|storage\.from/i.test(musicControllerSrc), false);
assert.equal(/supabase|MediaStorageService|functions\.invoke|storage\.from/i.test(musicEngineSrc), false);
report.functionalChecks.zeroMusicUploadsToBackend = true;

console.log(JSON.stringify(report, null, 2));
