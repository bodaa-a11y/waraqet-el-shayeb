import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2";

let cachedClient: SupabaseClient | null = null;
let cachedKey = "";

const jwkKeyCache = new Map<string, CryptoKey>();
let jwksFetchedAt = 0;

function decodeBase64UrlBytes(input: string): Uint8Array {
  const padded = input.replace(/-/g, "+").replace(/_/g, "/") +
    "=".repeat((4 - (input.length % 4)) % 4);
  const bin = atob(padded);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function decodeBase64UrlJson(input: string): Record<string, unknown> | null {
  try {
    const bytes = decodeBase64UrlBytes(input);
    return JSON.parse(new TextDecoder().decode(bytes)) as Record<string, unknown>;
  } catch {
    return null;
  }
}

async function loadJwksKeys(supabaseUrl: string, force = false): Promise<void> {
  const now = Date.now();
  if (!force && jwkKeyCache.size > 0 && now - jwksFetchedAt < 300_000) return;
  const resp = await fetch(`${supabaseUrl}/auth/v1/.well-known/jwks.json`, {
    signal: AbortSignal.timeout(4000),
  });
  if (!resp.ok) return;
  const data = await resp.json() as { keys?: Array<JsonWebKey & { kid?: string; alg?: string }> };
  if (!Array.isArray(data.keys)) return;
  for (const jwk of data.keys) {
    if (jwk.kty === "EC" && jwk.crv === "P-256" && typeof jwk.kid === "string") {
      try {
        const key = await crypto.subtle.importKey(
          "jwk",
          jwk,
          { name: "ECDSA", namedCurve: "P-256" },
          false,
          ["verify"],
        );
        jwkKeyCache.set(jwk.kid, key);
      } catch {
        // Ignore non-ECDSA entries cleanly
      }
    }
  }
  jwksFetchedAt = now;
}

async function tryVerifyJwtLocally(token: string, supabaseUrl: string): Promise<string | null> {
  const parts = token.split(".");
  if (parts.length !== 3) return null;
  const header = decodeBase64UrlJson(parts[0]!);
  const payload = decodeBase64UrlJson(parts[1]!);
  if (!header || !payload || header.alg !== "ES256" || typeof header.kid !== "string") {
    return null;
  }

  const sub = typeof payload.sub === "string" ? payload.sub : "";
  const exp = typeof payload.exp === "number" ? payload.exp : 0;
  const iss = typeof payload.iss === "string" ? payload.iss : "";
  const nowSec = Math.floor(Date.now() / 1000);
  if (!sub || exp <= nowSec || !iss.startsWith(supabaseUrl)) {
    return null;
  }

  await loadJwksKeys(supabaseUrl);
  let verifyKey = jwkKeyCache.get(header.kid);
  if (!verifyKey) {
    await loadJwksKeys(supabaseUrl, true);
    verifyKey = jwkKeyCache.get(header.kid);
  }
  if (!verifyKey) return null;

  const signingInput = new TextEncoder().encode(`${parts[0]}.${parts[1]}`);
  const signature = decodeBase64UrlBytes(parts[2]!);
  const valid = await crypto.subtle.verify(
    { name: "ECDSA", hash: "SHA-256" },
    verifyKey,
    signature,
    signingInput,
  );
  return valid ? sub : null;
}

export function getAdminClient(): SupabaseClient {
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) {
    throw new Error("SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY environment variables are required");
  }
  const cacheTag = `${url}|${serviceKey}`;
  if (cachedClient && cachedKey === cacheTag) return cachedClient;
  cachedKey = cacheTag;
  cachedClient = createClient(url, serviceKey, {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
    },
  });
  return cachedClient;
}

export async function getCallerUid(
  req: Request,
  adminClient: SupabaseClient,
): Promise<string> {
  const authHeader = req.headers.get("Authorization");
  if (!authHeader) {
    throw new Error("unauthenticated: لازم تسجل دخول الأول عشان تلعب");
  }
  const token = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (!token) {
    throw new Error("unauthenticated: رمز الدخول غير صالح");
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  if (supabaseUrl) {
    try {
      const localUid = await tryVerifyJwtLocally(token, supabaseUrl);
      if (localUid) return localUid;
    } catch {
      // Fall back safely to GoTrue getUser validation
    }
  }

  const { data: { user }, error } = await adminClient.auth.getUser(token);
  if (error || !user) {
    throw new Error("unauthenticated: جلسة تسجيل الدخول انتهت، سجّل تاني يا معلم");
  }
  return user.id;
}
