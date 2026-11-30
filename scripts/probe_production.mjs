import { readFile } from 'node:fs/promises';

const config = await readFile(new URL('../lib/config/supabase_config.dart', import.meta.url), 'utf8');
const defaultValues = [...config.matchAll(/defaultValue:\s*'([^']+)'/g)].map((match) => match[1]);
const base = process.env.SUPABASE_URL ?? defaultValues[0];
const key = process.env.SUPABASE_ANON_KEY ?? defaultValues[1];

if (!base || !key || !/^https:\/\//i.test(base)) {
  throw new Error('An HTTPS Supabase URL and public project key are required.');
}

async function probe(label, path, options = {}) {
  try {
    const response = await fetch(new URL(path, base), {
      ...options,
      headers: { apikey: key, 'content-type': 'application/json' },
      signal: AbortSignal.timeout(12000),
    });
    const body = await response.json().catch(() => null);
    const code = response.headers.get('sb-error-code') ?? body?.error_code ?? body?.code;
    const summary = { endpoint: label, status: response.status, code };
    if (label === 'Auth settings') {
      summary.anonymousSignIn = body?.external?.anonymous_users;
    }
    console.log(JSON.stringify(summary));
    return summary;
  } catch (error) {
    console.log(JSON.stringify({ endpoint: label, error: error.cause?.code ?? error.name }));
    return {};
  }
}

const [health, settings, rooms, game, media] = await Promise.all([
  probe('Auth health', '/auth/v1/health'),
  probe('Auth settings', '/auth/v1/settings'),
  probe('Rooms schema cache', '/rest/v1/rooms?select=id&limit=0'),
  probe('Game Edge Function', '/functions/v1/game', { method: 'POST', body: '{}' }),
  probe('Media Edge Function', '/functions/v1/media', { method: 'POST', body: '{}' }),
]);

// Optional, because a successful signup creates a guest user on the target project.
const guest = process.argv.includes('--guest')
  ? await probe('Anonymous sign-in', '/auth/v1/signup', { method: 'POST', body: '{}' })
  : null;

const roomExists = [200, 401, 403].includes(rooms.status) && rooms.code !== 'PGRST205';
const authRejected = (endpoint) => [401, 403].includes(endpoint.status);
const healthy = health.status === 200 && settings.anonymousSignIn === true &&
  roomExists && authRejected(game) && authRejected(media) &&
  (guest === null || guest.status === 200);
console.log(healthy ? 'Production prerequisites responded as expected.' :
  'Production prerequisites failed. See endpoint results above.');
if (!healthy) process.exitCode = 1;
