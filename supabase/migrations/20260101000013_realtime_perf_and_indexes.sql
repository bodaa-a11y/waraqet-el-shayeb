-- =============================================================================
-- El Shayeb Online — Migration 13: Realtime, SQL Performance & Fast Room Bundle
--   1. Covers hot query paths with targeted indexes
--   2. Combines action context + idempotency check into 1 RPC (`rpc_get_game_action_context`)
--   3. Optimizes `rpc_commit_round` with set-based hand/discard writes (no PL/pgSQL loops)
--   4. Exposes `rpc_get_room_bundle(uuid)` with SECURITY INVOKER so RLS-authorized
--      clients read room + public round + own private hand + chat in 1 RTT
-- =============================================================================

create index if not exists challenge_assignments_room_match_idx
  on public.challenge_assignments (room_id, match_number, assigned_at desc);

create index if not exists player_hands_room_user_ver_idx
  on public.player_hands (room_id, user_id, version);

create index if not exists game_actions_room_action_idx
  on public.game_actions (room_id, action_id, user_id);

create index if not exists rooms_public_status_updated_idx
  on public.rooms (status, updated_at desc)
  where visibility = 'public';

-- ---------------------------------------------------------------------------
-- Single-round-trip context & idempotency check for Edge gameplay actions
-- ---------------------------------------------------------------------------
create or replace function public.rpc_get_game_action_context(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := private.caller(p);
  v_room uuid := (p->>'roomId')::uuid;
  v_action_id text := nullif(btrim(coalesce(p->>'actionId', '')), '');
  v_prior_uid uuid;
  v_prior_res jsonb;
  v_secret jsonb;
  v_ver int;
begin
  if not exists (select 1 from public.rooms where id = v_room) then
    perform private.fail('not_found', 'القعدة دي مش موجودة أو قفلت');
  end if;
  if not exists (select 1 from public.room_players where room_id = v_room and user_id = v_uid) then
    perform private.fail('forbidden', 'إنت مش عضو في القعدة دي');
  end if;

  if v_action_id is not null then
    select user_id, result
      into v_prior_uid, v_prior_res
      from public.game_actions
     where room_id = v_room and action_id = v_action_id;
    if found then
      if v_prior_uid <> v_uid then
        perform private.fail('forbidden', 'الحركة دي تخص لاعب تاني');
      end if;
      return jsonb_build_object(
        'alreadyApplied', true,
        'priorResult', coalesce(v_prior_res, '{}'::jsonb)
      );
    end if;
  end if;

  select secret_state, version
    into v_secret, v_ver
    from public.game_secrets
   where room_id = v_room;

  return jsonb_build_object(
    'alreadyApplied', false,
    'room', private.room_json(v_room),
    'secret', v_secret,
    'roundVersion', v_ver
  );
end;
$$;

revoke all on function public.rpc_get_game_action_context(jsonb) from public, anon, authenticated;
grant execute on function public.rpc_get_game_action_context(jsonb) to service_role;

-- ---------------------------------------------------------------------------
-- Optimized set-based atomic round commit (keeps exact Migration 8 contract)
-- ---------------------------------------------------------------------------
create or replace function public.rpc_commit_round(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := private.caller(p);
  v_room uuid := (p->>'roomId')::uuid;
  v_type text := p->>'actionType';
  v_action_id text := p->>'actionId';
  v_expected int := nullif(p->>'expectedRoundVersion', '')::int;
  rd jsonb := p->'round';
  r public.rooms;
  gs public.game_states;
  v_prev jsonb;
  v_order uuid[];
  v_db_order uuid[];
  v_count int;
  v_ready_ok boolean;
  v_round_number int;
  v_round_id text := rd->>'roundId';
  v_next_version int := (rd->>'version')::int;
  v_comp jsonb;
  v_result jsonb;
  m jsonb;
begin
  if v_type not in (
    'start_game',
    'draw_card',
    'discard_pair',
    'confirm_initial_pairs',
    'claim_timeout',
    'next_round'
  ) then
    perform private.fail('invalid', 'نوع الحركة غير صالح');
  end if;

  select * into r from public.rooms where id = v_room for update;
  if not found then perform private.fail('not_found', 'القعدة دي مش موجودة أو قفلت'); end if;
  if not exists (select 1 from public.room_players where room_id = v_room and user_id = v_uid) then
    perform private.fail('forbidden', 'إنت مش عضو في القعدة دي');
  end if;

  select result into v_prev from public.game_actions where room_id = v_room and action_id = v_action_id;
  if found then
    if (select user_id from public.game_actions where room_id = v_room and action_id = v_action_id) <> v_uid then
      perform private.fail('forbidden', 'الحركة دي تخص لاعب تاني');
    end if;
    return v_prev || jsonb_build_object('applied', false, 'alreadyApplied', true);
  end if;

  v_round_number := (rd->>'roundNumber')::int;

  if v_type in ('start_game', 'next_round') then
    select array_agg(x::uuid order by ord) into v_order
      from jsonb_array_elements_text(p->'playerOrder') with ordinality t(x, ord);
    select array_agg(user_id order by seat) into v_db_order from public.room_players where room_id = v_room;
    if v_order is distinct from v_db_order then
      perform private.fail('conflict', 'اللاعيبة اتغيروا، جرّب تاني');
    end if;
    if r.host_id <> v_uid then
      perform private.fail('forbidden', case when v_type = 'start_game'
        then 'صاحب القعدة بس هو اللي يقدر يبدأ اللعب' else 'صاحب القعدة بس هو اللي يبدأ الجولة الجديدة' end);
    end if;
    if v_type = 'start_game' then
      if r.status <> 'waiting' then perform private.fail('conflict', 'اللعبة شغالة بالفعل'); end if;
      select count(*), bool_and(ready or user_id = r.host_id) into v_count, v_ready_ok
        from public.room_players where room_id = v_room;
      if v_count < 2 or not v_ready_ok then
        perform private.fail('conflict', 'لازم على الأقل ٢ لعيبة وكلهم يكونوا جاهزين');
      end if;
      if v_round_number <> 1 then perform private.fail('invalid', 'رقم الجولة غير صحيح'); end if;
    else
      if r.status <> 'round_results' or r.round_number >= r.total_rounds or v_round_number <> r.round_number + 1 then
        perform private.fail('conflict', 'مفيش جولة تانية متاحة');
      end if;
    end if;
  else
    select * into gs from public.game_states where room_id = v_room;
    if r.status <> 'playing' or not found then
      perform private.fail('conflict', 'الجولة مش شغالة دلوقتي');
    end if;
    if gs.version is distinct from v_expected then
      perform private.fail('stale_version', 'الدور اتغير، حدّث وجرّب تاني');
    end if;
    v_round_number := gs.round_number;
  end if;

  insert into public.game_states (room_id, round_id, round_number, version, status, public_state)
  values (v_room, v_round_id, v_round_number, v_next_version, rd->>'status', rd->'publicState')
  on conflict (room_id) do update
    set round_id = excluded.round_id,
        round_number = excluded.round_number,
        version = excluded.version,
        status = excluded.status,
        public_state = excluded.public_state,
        updated_at = now();

  insert into public.game_secrets (room_id, round_id, version, secret_state)
  values (v_room, v_round_id, v_next_version, rd->'secretState')
  on conflict (room_id) do update
    set round_id = excluded.round_id,
        version = excluded.version,
        secret_state = excluded.secret_state,
        updated_at = now();

  -- Set-based bulk upsert replaces 2-6 individual PL/pgSQL statements per turn
  insert into public.player_hands (room_id, user_id, round_id, version, cards)
  select v_room, j.key::uuid, v_round_id, v_next_version, j.value
    from jsonb_each(coalesce(rd->'hands', '{}'::jsonb)) j
  on conflict (room_id, user_id) do update
    set round_id = excluded.round_id,
        version = excluded.version,
        cards = excluded.cards,
        updated_at = now();

  if coalesce(jsonb_array_length(p->'newDiscards'), 0) > 0 then
    insert into public.discarded_pairs (room_id, round_id, turn_number, user_id, cards)
    select
      v_room,
      v_round_id,
      coalesce((d->>'turnNumber')::int, 0),
      nullif(d->>'userId', '')::uuid,
      d->'cards'
    from jsonb_array_elements(p->'newDiscards') d;
  end if;

  if v_type in ('start_game', 'next_round') then
    insert into public.game_rounds (room_id, match_number, round_number, round_id, player_order)
    values (v_room, r.match_number, v_round_number, v_round_id, v_order);
    update public.rooms set status = 'playing', round_number = v_round_number where id = v_room;
    perform private.sys_msg(v_room,
      case when v_type = 'start_game'
        then 'اللعبة بدأت! ٤٩ ورقة اتوزعوا — كل لاعب يصفّي أجوازه بإيده الأول'
        else 'الجولة رقم ' || v_round_number || ' بدأت! نزّل أجوازك بإيدك الأول' end,
      case when v_type = 'start_game' then 'match_started' else 'round_started' end);
  end if;

  for m in select * from jsonb_array_elements(coalesce(p->'messages', '[]'::jsonb)) loop
    perform private.sys_msg(v_room, left(m->>'text', 600), coalesce(m->>'eventType', 'info'));
  end loop;

  v_comp := p->'completion';
  v_result := coalesce(p->'result', '{}'::jsonb);
  if v_comp is not null and jsonb_typeof(v_comp) = 'object' then
    v_result := v_result || private.apply_round_completion(v_room, v_round_id, v_comp);
  end if;

  insert into public.game_actions (room_id, action_id, user_id, action_type, round_id, round_version, result)
  values (v_room, v_action_id, v_uid, v_type, v_round_id, v_next_version, v_result);

  return v_result || jsonb_build_object('applied', true, 'alreadyApplied', false);
end;
$$;

revoke all on function public.rpc_commit_round(jsonb) from public, anon, authenticated;
grant execute on function public.rpc_commit_round(jsonb) to service_role;

-- ---------------------------------------------------------------------------
-- Single-trip RLS-enforced client snapshot (SECURITY INVOKER — honors all RLS)
-- Eliminates Edge Function hop (~2.2s) for read/sync refreshes on slow connections.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_get_room_bundle(p_room uuid)
returns jsonb
language sql
stable
security invoker
set search_path = public, pg_temp
as $$
  with r as (
    select *
    from public.rooms
    where id = p_room
    limit 1
  ),
  members as (
    select
      rp.user_id,
      rp.nickname,
      rp.avatar_id,
      rp.seat,
      rp.ready,
      rp.is_connected,
      rp.temporary_title,
      rp.score,
      rp.losses,
      rp.first_finishes
    from public.room_players rp
    join r on r.id = rp.room_id
    order by rp.seat asc
  ),
  gs as (
    select gs.public_state, gs.round_id, gs.version
    from public.game_states gs
    join r on r.id = gs.room_id
    limit 1
  ),
  hand as (
    select ph.cards, ph.round_id, ph.version
    from public.player_hands ph
    join r on r.id = ph.room_id
    limit 1
  ),
  ca as (
    select
      ca.instance_id,
      ca.round_number,
      ca.loser_id,
      ca.loser_nickname,
      ca.status,
      ca.redraw_count,
      ca.proof_text,
      ca.media_id,
      ch.id as ch_id,
      ch.title as ch_title,
      ch.description as ch_description,
      ch.category as ch_category,
      ch.proof_type as ch_proof_type,
      ch.estimated_duration_seconds as ch_duration
    from public.challenge_assignments ca
    join r on r.id = ca.room_id and ca.match_number = r.match_number
    join public.challenges ch on ch.id = ca.challenge_id
    order by ca.assigned_at desc
    limit 1
  ),
  msgs as (
    select
      cm.id,
      cm.sender_id,
      cm.sender_nickname,
      cm.sender_avatar,
      cm.type,
      cm.text,
      cm.created_at,
      cm.media_id,
      cm.challenge_instance_id
    from public.chat_messages cm
    join r on r.id = cm.room_id
    order by cm.created_at asc
    limit 120
  )
  select
    case
      when not exists (select 1 from r) then null
      else jsonb_build_object(
        'roomId', r.id,
        'id', r.id,
        'code', r.code,
        'title', r.title,
        'hostId', r.host_id,
        'visibility', r.visibility,
        'maxPlayers', r.max_players,
        'totalRounds', r.total_rounds,
        'direction', r.direction,
        'challengeMode', r.challenge_mode,
        'challengeV2Level', r.challenge_v2_level,
        'challengeV2Schedule', r.challenge_v2_schedule,
        'turnTimerSeconds', r.turn_timer_seconds,
        'status', r.status,
        'roundNumber', r.round_number,
        'matchNumber', r.match_number,
        'players', coalesce((
          select jsonb_agg(jsonb_build_object(
            'uid', m.user_id,
            'nickname', m.nickname,
            'avatarId', m.avatar_id,
            'seat', m.seat,
            'ready', m.ready,
            'isConnected', m.is_connected,
            'temporaryTitle', m.temporary_title
          ) order by m.seat) from members m
        ), '[]'::jsonb),
        'scores', coalesce((select jsonb_object_agg(m.user_id::text, m.score) from members m), '{}'::jsonb),
        'losses', coalesce((select jsonb_object_agg(m.user_id::text, m.losses) from members m), '{}'::jsonb),
        'firstFinishes', coalesce((select jsonb_object_agg(m.user_id::text, m.first_finishes) from members m), '{}'::jsonb),
        'activeChallenge', (
          select jsonb_build_object(
            'instanceId', c.instance_id,
            'roundNumber', c.round_number,
            'loserUid', c.loser_id,
            'loserNickname', c.loser_nickname,
            'status', c.status,
            'redrawCount', c.redraw_count,
            'proofText', c.proof_text,
            'proofMediaId', c.media_id,
            'challenge', jsonb_build_object(
              'id', c.ch_id,
              'title', c.ch_title,
              'description', c.ch_description,
              'category', c.ch_category,
              'proofType', c.ch_proof_type,
              'estimatedDurationSeconds', c.ch_duration
            )
          ) from ca c
        ),
        'publicRound', (select g.public_state from gs g),
        'ownHand', coalesce((select h.cards from hand h), '[]'::jsonb),
        'handRoundId', (select h.round_id from hand h),
        'handVersion', (select h.version from hand h),
        'messages', coalesce((
          select jsonb_agg(jsonb_build_object(
            'id', msg.id,
            'senderUid', coalesce(msg.sender_id::text, 'system'),
            'senderNickname', msg.sender_nickname,
            'senderAvatar', msg.sender_avatar,
            'type', msg.type,
            'text', msg.text,
            'createdAt', msg.created_at,
            'mediaId', msg.media_id,
            'challengeInstanceId', msg.challenge_instance_id
          ) order by msg.created_at asc) from msgs msg
        ), '[]'::jsonb)
      )
    end
  from r;
$$;

revoke all on function public.rpc_get_room_bundle(uuid) from public, anon, service_role;
grant execute on function public.rpc_get_room_bundle(uuid) to authenticated;
