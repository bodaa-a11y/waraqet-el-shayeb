-- Basra has a separate authority so legacy Shayeb RPCs cannot act on its rooms.
create table public.basra_rooms (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[A-Z2-9]{8}$'),
  game_type text generated always as ('basra'::text) stored,
  version integer not null default 0,
  created_at timestamptz not null default now()
);
create table private.basra_state (
  room_id uuid primary key references public.basra_rooms(id) on delete cascade,
  seats integer not null check (seats in (2, 4)),
  scoring text not null check (scoring in ('traditional', 'count')),
  target integer not null check (target between 25 and 500),
  members jsonb not null,
  table_state jsonb,
  last_action uuid,
  last_actor uuid
);
create index basra_memberships on private.basra_state using gin (members jsonb_path_ops);

alter table public.basra_rooms enable row level security;
revoke all on public.basra_rooms from public, anon, authenticated;
revoke all on private.basra_state from public, anon, authenticated;
grant select on public.basra_rooms to authenticated;

create or replace function private.basra_is_member(rid uuid)
returns boolean language sql stable security definer set search_path = pg_catalog
as $$
  select exists (
    select 1 from private.basra_state s where s.room_id=rid
      and s.members @> jsonb_build_array(jsonb_build_object('uid', auth.uid()))
  )
$$;
revoke all on function private.basra_is_member(uuid) from public, anon;
grant execute on function private.basra_is_member(uuid) to authenticated;
create policy basra_members_read on public.basra_rooms for select to authenticated
  using (private.basra_is_member(id));

do $$
begin
  if exists (select 1 from pg_publication where pubname='supabase_realtime') then
    alter publication supabase_realtime add table public.basra_rooms;
  end if;
end $$;

create or replace function public.rpc_basra_room(p jsonb)
returns jsonb language plpgsql security definer set search_path = pg_catalog
as $$
declare
  actor uuid := (p->>'actor')::uuid;
  op text := p->>'op';
  r public.basra_rooms;
  s private.basra_state;
  person jsonb;
  action_id uuid;
  requested integer;
begin
  if actor is null then raise exception 'basra_forbidden'; end if;
  if op in ('create', 'join') then
    person := jsonb_build_object('uid', actor, 'name',
      left(regexp_replace(coalesce(nullif(btrim(p->>'name'), ''), 'لاعب'), '[[:cntrl:]<>]', '', 'g'), 24));
  end if;
  if op = 'create' then
    perform pg_advisory_xact_lock(hashtext(actor::text)::bigint);
    if (select count(*) from private.basra_state b join public.basra_rooms a on a.id=b.room_id
        where b.members->0->>'uid'=actor::text and a.created_at > now()-interval '1 hour') >= 10 then
      raise exception 'basra_rate_limited';
    end if;
    insert into public.basra_rooms(code) values (p->>'code') returning * into r;
    insert into private.basra_state(room_id, seats, scoring, target, members)
      values (r.id, (p->>'seats')::integer, p->>'scoring', (p->>'target')::integer, jsonb_build_array(person))
      returning * into s;
  else
    if op = 'join' then
      select * into r from public.basra_rooms where code=p->>'code' for update;
    else
      select * into r from public.basra_rooms where id=(p->>'roomId')::uuid for update;
    end if;
    if not found then raise exception 'basra_missing'; end if;
    select * into s from private.basra_state where room_id=r.id;
    if not s.members @> jsonb_build_array(jsonb_build_object('uid', actor)) then
      if op <> 'join' then raise exception 'basra_forbidden'; end if;
      if s.table_state is not null or jsonb_array_length(s.members) >= s.seats then
        raise exception 'basra_full';
      end if;
      update private.basra_state set members=members || jsonb_build_array(person)
        where room_id=r.id returning * into s;
      update public.basra_rooms set version=version+1 where id=r.id returning * into r;
    elsif op = 'save' then
      action_id := (p->>'actionId')::uuid;
      requested := (p->>'version')::integer;
      if action_id is null or requested is null then raise exception 'basra_invalid'; end if;
      if not (s.last_action is not distinct from action_id and s.last_actor is not distinct from actor) then
        if r.version <> requested then raise exception 'basra_stale'; end if;
        update private.basra_state set table_state=p->'table', last_action=action_id, last_actor=actor
          where room_id=r.id returning * into s;
        update public.basra_rooms set version=version+1 where id=r.id returning * into r;
      end if;
    elsif op not in ('join', 'read') then
      raise exception 'basra_invalid';
    end if;
  end if;
  return jsonb_build_object('id', r.id, 'code', r.code, 'version', r.version,
    'seats', s.seats, 'scoring', s.scoring, 'target', s.target,
    'members', s.members, 'table', s.table_state,
    'lastAction', s.last_action, 'lastActor', s.last_actor);
end $$;
revoke all on function public.rpc_basra_room(jsonb) from public, anon, authenticated;
grant execute on function public.rpc_basra_room(jsonb) to service_role;
