// Agora AccessToken2 ("007") builder for RTC, implemented with Web Crypto only.
// Runs exclusively inside Supabase Edge Functions. The App Certificate comes from
// Edge Function secrets and is never sent to clients.

const textEncoder = new TextEncoder();
type OwnedBytes = ReturnType<typeof textEncoder.encode>;

function packUint16(value: number): OwnedBytes {
  const buf = new Uint8Array(2);
  new DataView(buf.buffer).setUint16(0, value, true);
  return buf;
}

function packUint32(value: number): OwnedBytes {
  const buf = new Uint8Array(4);
  new DataView(buf.buffer).setUint32(0, value >>> 0, true);
  return buf;
}

function concat(...parts: Uint8Array[]): OwnedBytes {
  const total = parts.reduce((sum, p) => sum + p.length, 0);
  const out = new Uint8Array(total);
  let offset = 0;
  for (const p of parts) {
    out.set(p, offset);
    offset += p.length;
  }
  return out;
}

function packString(value: string | Uint8Array): OwnedBytes {
  const bytes = typeof value === "string" ? textEncoder.encode(value) : value;
  return concat(packUint16(bytes.length), bytes);
}

async function hmacSha256(key: OwnedBytes, message: OwnedBytes): Promise<OwnedBytes> {
  const cryptoKey = await crypto.subtle.importKey(
    "raw",
    key,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  return new Uint8Array(await crypto.subtle.sign("HMAC", cryptoKey, message));
}

async function zlibDeflate(data: OwnedBytes): Promise<OwnedBytes> {
  const stream = new Blob([data]).stream().pipeThrough(new CompressionStream("deflate"));
  return new Uint8Array(await new Response(stream).arrayBuffer());
}

function toBase64(bytes: Uint8Array): string {
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary);
}

export const kJoinChannel = 1;
export const kPublishAudioStream = 2;

export interface RtcTokenOptions {
  appId: string;
  appCertificate: string;
  channelName: string;
  uid: number;
  /** Token lifetime in seconds, from now. */
  expireSeconds: number;
  canPublishAudio: boolean;
  issueTs?: number;
  salt?: number;
}

export async function buildRtcToken(opts: RtcTokenOptions): Promise<string> {
  const issueTs = opts.issueTs ?? Math.floor(Date.now() / 1000);
  const salt = opts.salt ?? (crypto.getRandomValues(new Uint32Array(1))[0] % 99999999) + 1;
  const uidText = opts.uid === 0 ? "" : String(opts.uid);

  const privileges: Array<[number, number]> = [[kJoinChannel, opts.expireSeconds]];
  if (opts.canPublishAudio) privileges.push([kPublishAudioStream, opts.expireSeconds]);
  privileges.sort((a, b) => a[0] - b[0]);

  const privilegeBytes = concat(
    packUint16(privileges.length),
    ...privileges.map(([k, v]) => concat(packUint16(k), packUint32(v))),
  );
  const serviceBytes = concat(
    packUint16(1), // service type: RTC
    privilegeBytes,
    packString(opts.channelName),
    packString(uidText),
  );

  const signingInfo = concat(
    packString(opts.appId),
    packUint32(issueTs),
    packUint32(opts.expireSeconds),
    packUint32(salt),
    packUint16(1),
    serviceBytes,
  );

  const certBytes = textEncoder.encode(opts.appCertificate);
  const step1 = await hmacSha256(packUint32(issueTs), certBytes);
  const signingKey = await hmacSha256(packUint32(salt), step1);
  const signature = await hmacSha256(signingKey, signingInfo);

  const content = concat(packString(signature), signingInfo);
  return "007" + toBase64(await zlibDeflate(content));
}

/** Deterministic non-zero 31-bit Agora uid. Must match `voiceUidFor` in Dart. */
export function voiceUidFor(userId: string): number {
  let hash = 0x811c9dc5;
  for (let i = 0; i < userId.length; i++) {
    hash ^= userId.charCodeAt(i);
    hash = Math.imul(hash, 0x01000193) >>> 0;
  }
  const uid = hash & 0x7fffffff;
  return uid === 0 ? 1 : uid;
}
