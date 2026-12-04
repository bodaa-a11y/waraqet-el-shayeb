-- =============================================================================
-- El Shayeb Online — Migration 14: Real-time voice chat (Agora) control plane
--   * Voice audio NEVER touches Supabase. Only metadata lives here:
--     room-level on/off switch, per-user blocks, abuse reports, usage counters.
--   * All tables are RLS-locked; the `voice` Edge Function uses the service role
--     after verifying room membership.
-- =============================================================================

alter table public.rooms
  add column if not exists voice_enabled boolean not null default true;

create table if not exists public.voice_blocks (
  user_id uuid not null,
  blocked_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (user_id, blocked_id),
  check (user_id <> blocked_id)
);

create table if not exists public.voice_reports (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null,
  reporter_id uuid not null,
  reported_id uuid not null,
  reason text not null default '' check (char_length(reason) <= 300),
  created_at timestamptz not null default now()
);

create index if not exists voice_reports_room_idx
  on public.voice_reports (room_id, created_at desc);

create table if not exists public.voice_usage_daily (
  day date primary key,
  tokens_issued integer not null default 0,
  minutes_reported numeric not null default 0
);

alter table public.voice_blocks enable row level security;
alter table public.voice_reports enable row level security;
alter table public.voice_usage_daily enable row level security;

revoke all on public.voice_blocks from anon, authenticated;
revoke all on public.voice_reports from anon, authenticated;
revoke all on public.voice_usage_daily from anon, authenticated;

-- Atomic usage counter used by the Edge Function for free-tier protection.
create or replace function public.rpc_voice_usage_add(p_tokens integer, p_minutes numeric)
returns void
language sql
security definer
set search_path = public, pg_temp
as $$
  insert into public.voice_usage_daily (day, tokens_issued, minutes_reported)
  values (current_date, greatest(p_tokens, 0), greatest(p_minutes, 0))
  on conflict (day) do update
    set tokens_issued = public.voice_usage_daily.tokens_issued + greatest(p_tokens, 0),
        minutes_reported = public.voice_usage_daily.minutes_reported + greatest(p_minutes, 0);
$$;

revoke all on function public.rpc_voice_usage_add(integer, numeric) from public, anon, authenticated;
grant execute on function public.rpc_voice_usage_add(integer, numeric) to service_role;

create or replace function public.rpc_voice_usage_month()
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select jsonb_build_object(
    'tokens', coalesce(sum(tokens_issued), 0),
    'minutes', coalesce(sum(minutes_reported), 0)
  )
  from public.voice_usage_daily
  where day >= date_trunc('month', current_date)::date;
$$;

revoke all on function public.rpc_voice_usage_month() from public, anon, authenticated;
grant execute on function public.rpc_voice_usage_month() to service_role;
