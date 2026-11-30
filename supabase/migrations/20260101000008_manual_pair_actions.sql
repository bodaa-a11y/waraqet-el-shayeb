-- =============================================================================
-- El Shayeb Online (ورقة الشايب) — Migration 8: Manual Pair Selection Actions
-- Adds `discard_pair` and `confirm_initial_pairs` action types cleanly to
-- `public.game_actions` and `public.rpc_commit_round` while preserving locking,
-- version optimality checks, and idempotency guarantees.
-- =============================================================================

alter table public.game_actions
  drop constraint if exists game_actions_action_type_check;

alter table public.game_actions
  add constraint game_actions_action_type_check
  check (action_type in (
    'start_game',
    'draw_card',
    'discard_pair',
    'confirm_initial_pairs',
    'claim_timeout',
    'next_round'
  ));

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
  v_comp jsonb;
  v_result jsonb;
  d jsonb;
  m jsonb;
  h record;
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
  values (v_room, rd->>'roundId', v_round_number, (rd->>'version')::int, rd->>'status', rd->'publicState')
  on conflict (room_id) do update
    set round_id = excluded.round_id, round_number = excluded.round_number, version = excluded.version,
        status = excluded.status, public_state = excluded.public_state, updated_at = now();

  insert into public.game_secrets (room_id, round_id, version, secret_state)
  values (v_room, rd->>'roundId', (rd->>'version')::int, rd->'secretState')
  on conflict (room_id) do update
    set round_id = excluded.round_id, version = excluded.version,
        secret_state = excluded.secret_state, updated_at = now();

  for h in select key as uid, value as cards from jsonb_each(rd->'hands') loop
    insert into public.player_hands (room_id, user_id, round_id, version, cards)
    values (v_room, h.uid::uuid, rd->>'roundId', (rd->>'version')::int, h.cards)
    on conflict (room_id, user_id) do update
      set round_id = excluded.round_id, version = excluded.version, cards = excluded.cards, updated_at = now();
  end loop;

  for d in select * from jsonb_array_elements(coalesce(p->'newDiscards', '[]'::jsonb)) loop
    insert into public.discarded_pairs (room_id, round_id, turn_number, user_id, cards)
    values (v_room, rd->>'roundId', coalesce((d->>'turnNumber')::int, 0), nullif(d->>'userId', '')::uuid, d->'cards');
  end loop;

  if v_type in ('start_game', 'next_round') then
    insert into public.game_rounds (room_id, match_number, round_number, round_id, player_order)
    values (v_room, r.match_number, v_round_number, rd->>'roundId', v_order);
    update public.rooms set status = 'playing', round_number = v_round_number where id = v_room;
    perform private.sys_msg(v_room,
      case when v_type = 'start_game'
        then 'اللعبة بدأت! ٤٩ ورقة اتوزعوا — كل لاعب يصفّي أجوازه بإيده الأول 🃏✨'
        else 'الجولة رقم ' || v_round_number || ' بدأت! نزّل أجوازك بإيدك الأول 🃏' end,
      case when v_type = 'start_game' then 'match_started' else 'round_started' end);
  end if;

  for m in select * from jsonb_array_elements(coalesce(p->'messages', '[]'::jsonb)) loop
    perform private.sys_msg(v_room, left(m->>'text', 600), coalesce(m->>'eventType', 'info'));
  end loop;

  v_comp := p->'completion';
  v_result := coalesce(p->'result', '{}'::jsonb);
  if v_comp is not null and jsonb_typeof(v_comp) = 'object' then
    v_result := v_result || private.apply_round_completion(v_room, rd->>'roundId', v_comp);
  end if;

  insert into public.game_actions (room_id, action_id, user_id, action_type, round_id, round_version, result)
  values (v_room, v_action_id, v_uid, v_type, rd->>'roundId', (rd->>'version')::int, v_result);

  return v_result || jsonb_build_object('applied', true, 'alreadyApplied', false);
end;
$$;

revoke all on function public.rpc_commit_round(jsonb) from public, anon, authenticated;
grant execute on function public.rpc_commit_round(jsonb) to service_role;
