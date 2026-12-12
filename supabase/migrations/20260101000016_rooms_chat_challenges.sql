-- Room discovery exposes public metadata only. Game and member tables retain their RLS.
create table public.open_game_rooms (
  id uuid primary key,
  game_type text not null check (game_type in ('shayeb', 'basra')),
  title text not null,
  host_nickname text not null,
  player_count integer not null,
  max_players integer not null,
  expires_at timestamptz not null,
  listed boolean not null
);
create index open_game_rooms_lookup on public.open_game_rooms(game_type,expires_at desc) where listed;
alter table public.open_game_rooms enable row level security;
revoke all on public.open_game_rooms from public, anon, authenticated;
grant select on public.open_game_rooms to authenticated;
create policy open_game_rooms_read on public.open_game_rooms for select to authenticated using (not listed or expires_at > now());

-- Keep an unlisted, redacted tombstone so clients reliably see removals even when
-- Realtime cannot filter DELETE events or authorize the prior room row.
create function private.sync_open_game_room() returns trigger
language plpgsql security definer set search_path = pg_catalog as $$
declare
  rid uuid := coalesce(new.id, old.id);
  g text := case when tg_table_name='rooms' then 'shayeb' else 'basra' end;
  entry public.open_game_rooms;
begin
  if tg_op='DELETE' then
    delete from public.open_game_rooms where id=rid;
    return null;
  end if;
  if g='shayeb' then
    select r.id, g, r.title, coalesce(h.nickname,'معلم'), count(p.user_id)::int,
      r.max_players, r.expires_at, true into entry
    from public.rooms r
    left join public.room_players p on p.room_id=r.id
    left join public.room_players h on h.room_id=r.id and h.user_id=r.host_id
    where r.id=rid and r.visibility='public' and r.status='waiting' and r.expires_at>now()
    group by r.id,h.nickname having count(p.user_id) between 1 and r.max_players-1;
  else
    select r.id, g, r.title, s.members->0->>'name', jsonb_array_length(s.members),
      s.seats, r.expires_at, true into entry
    from public.basra_rooms r join private.basra_state s on s.room_id=r.id
    where r.id=rid and r.visibility='public' and not r.closed and r.expires_at>now()
      and s.table_state is null and jsonb_array_length(s.members)<s.seats;
  end if;
  if entry.id is null then
    update public.open_game_rooms set listed=false,title='',host_nickname='',player_count=0,max_players=0
    where id=rid and listed;
  else
    insert into public.open_game_rooms select (entry).*
    on conflict(id) do update set title=excluded.title,host_nickname=excluded.host_nickname,
      player_count=excluded.player_count,max_players=excluded.max_players,expires_at=excluded.expires_at,listed=true
    where (open_game_rooms.title,open_game_rooms.host_nickname,open_game_rooms.player_count,
           open_game_rooms.max_players,open_game_rooms.expires_at,open_game_rooms.listed)
      is distinct from (excluded.title,excluded.host_nickname,excluded.player_count,
                       excluded.max_players,excluded.expires_at,true);
  end if;
  return null;
end $$;
revoke all on function private.sync_open_game_room() from public, anon, authenticated;

alter table public.basra_rooms
  add column title text not null default 'قعدة الباصرة',
  add column visibility text not null default 'private' check (visibility in ('private','public')),
  add column expires_at timestamptz not null default (now()+interval '24 hours'),
  add column closed boolean not null default false,
  add column voice_enabled boolean not null default true;
alter table private.basra_state
  add column challenge_mode text not null default 'disabled' check (challenge_mode in ('every_round','friends','disabled'));

create trigger shayeb_directory_sync after insert or update of visibility,status,host_id,title,max_players,expires_at,updated_at or delete
  on public.rooms for each row execute function private.sync_open_game_room();
create trigger basra_directory_sync after insert or update of version,closed,visibility,title,expires_at or delete
  on public.basra_rooms for each row execute function private.sync_open_game_room();

insert into public.open_game_rooms
select r.id,'shayeb',r.title,coalesce(h.nickname,'معلم'),count(p.user_id)::int,r.max_players,r.expires_at,true
from public.rooms r left join public.room_players p on p.room_id=r.id
left join public.room_players h on h.room_id=r.id and h.user_id=r.host_id
where r.visibility='public' and r.status='waiting' and r.expires_at>now()
group by r.id,h.nickname having count(p.user_id) between 1 and r.max_players-1;

create table public.basra_chat (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.basra_rooms(id) on delete cascade,
  sender_id uuid not null,
  sender_name text not null,
  body text not null check (char_length(body) between 1 and 400),
  created_at timestamptz not null default now()
);
create index basra_chat_room_time on public.basra_chat(room_id,created_at);
alter table public.basra_chat enable row level security;
revoke all on public.basra_chat from public, anon, authenticated;
grant select on public.basra_chat to authenticated;
create policy basra_chat_members on public.basra_chat for select to authenticated
  using (private.basra_is_member(room_id));

do $$ begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') then
    alter publication supabase_realtime add table public.open_game_rooms,public.basra_chat;
  end if;
end $$;

-- Keep older clients and RPCs compatible while dropping all automatic chat writes.
create or replace function private.sys_msg(p_room uuid,p_text text,p_event text default 'info')
returns void language plpgsql as $$ begin return; end $$;
alter policy chat_select_member on public.chat_messages to authenticated
  using (type <> 'system' and sender_id is not null and private.is_room_member(room_id));

alter table public.rooms drop constraint rooms_challenge_mode_check;
alter table public.rooms add constraint rooms_challenge_mode_check
  check (challenge_mode in ('every_round','end_of_match','friends','disabled'));
insert into public.challenges(id,title,description,category,proof_type,estimated_duration_seconds,enabled)
values ('ch_999','حكم من الصحاب','اتفقوا على الحكم مع بعض','voice','none',5,false);
alter policy challenges_select_enabled on public.challenges to authenticated using (enabled or id='ch_999');

create or replace function private.validate_settings(p jsonb, p_host_nick text)
returns jsonb
language plpgsql
as $$
declare
  v_max     int  := coalesce((p->>'maxPlayers')::int, 4);
  v_rounds  int  := coalesce((p->>'totalRounds')::int, 5);
  v_dir     text := coalesce(p->>'direction', 'clockwise');
  v_vis     text := coalesce(p->>'visibility', 'private');
  v_mode    text := coalesce(p->>'challengeMode', 'every_round');
  v_timer   int  := coalesce((p->>'turnTimerSeconds')::int, 45);
  v_title   text := btrim(regexp_replace(coalesce(p->>'title', ''), '[<>]', '', 'g'));
begin
  if v_max < 2 or v_max > 6 then
    perform private.fail('invalid', 'عدد اللعيبة لازم يكون بين ٢ و ٦');
  end if;
  if v_rounds not in (1, 3, 5) then
    perform private.fail('invalid', 'عدد الجولات لازم يكون ١ أو ٣ أو ٥');
  end if;
  if v_dir not in ('clockwise', 'counterclockwise') then
    perform private.fail('invalid', 'اتجاه السحب غير صالح');
  end if;
  if v_vis not in ('private', 'public') then
    perform private.fail('invalid', 'نوع القعدة غير صالح');
  end if;
  if v_mode not in ('every_round', 'end_of_match', 'friends', 'disabled') then
    perform private.fail('invalid', 'نظام الأحكام غير صالح');
  end if;
  if v_timer <> 0 and (v_timer < 15 or v_timer > 120) then
    perform private.fail('invalid', 'وقت الدور لازم يكون بين ١٥ و ١٢٠ ثانية أو مقفول');
  end if;
  if char_length(v_title) < 2 or char_length(v_title) > 36 then
    v_title := 'قعدة ' || p_host_nick;
    if char_length(v_title) > 36 then v_title := left(v_title, 36); end if;
  end if;
  return jsonb_build_object(
    'title', v_title, 'maxPlayers', v_max, 'totalRounds', v_rounds, 'direction', v_dir,
    'visibility', v_vis, 'challengeMode', v_mode, 'turnTimerSeconds', v_timer);
end;
$$;
create or replace function private.assign_challenge(p_room uuid, p_loser uuid, p_loser_nick text)
returns text
language plpgsql
as $$
declare
  r public.rooms;
  v_ch text;
  v_inst text;
begin
  select * into r from public.rooms where id = p_room;
  v_ch := case when r.challenge_mode='friends' then 'ch_999' else private.pick_challenge(r.used_challenge_ids) end;
  v_inst := 'ch_round_' || r.round_number || '_' || substr(md5(random()::text || clock_timestamp()::text), 1, 8);
  insert into public.challenge_assignments
    (instance_id, room_id, match_number, round_number, loser_id, loser_nickname, challenge_id)
  values (v_inst, p_room, r.match_number, r.round_number, p_loser, p_loser_nick, v_ch);
  if r.challenge_mode <> 'friends' then
    update public.rooms set used_challenge_ids = array_append(used_challenge_ids, v_ch) where id = p_room;
  end if;
  return v_inst;
end;
$$;
create or replace function private.apply_round_completion(p_room uuid, p_round_id text, c jsonb)
returns jsonb
language plpgsql
as $$
declare
  r public.rooms;
  v_loser uuid := (c->>'loserId')::uuid;
  v_winner uuid := nullif(c->>'winnerId', '')::uuid;
  v_loser_nick text;
  v_over boolean;
  v_inst text;
  v_assign boolean;
begin
  select * into r from public.rooms where id = p_room;
  v_over := r.round_number >= r.total_rounds;

  update public.room_players rp
     set score = rp.score + coalesce((c->'points'->>(rp.user_id::text))::int, 0),
         losses = rp.losses + case when rp.user_id = v_loser then 1 else 0 end,
         first_finishes = rp.first_finishes + case when rp.user_id is not distinct from v_winner then 1 else 0 end
   where rp.room_id = p_room;

  update public.game_rounds
     set status = 'finished', finish_order = (select coalesce(array_agg(x::uuid), '{}') from jsonb_array_elements_text(c->'finishOrder') x),
         loser_id = v_loser, points = c->'points', finished_at = now()
   where room_id = p_room and round_id = p_round_id;

  update public.rooms
     set status = case when v_over then 'finished' else 'round_results' end,
         last_loser_id = v_loser
   where id = p_room;

  select nickname into v_loser_nick from public.room_players where room_id = p_room and user_id = v_loser;
  v_assign := r.challenge_mode in ('every_round','friends') or (r.challenge_mode = 'end_of_match' and v_over);
  if v_assign then
    v_inst := private.assign_challenge(p_room, v_loser, coalesce(v_loser_nick, 'اللاعب'));
  end if;

  -- Lifetime statistics (server-side only)
  insert into public.profiles (id, nickname, avatar_id)
  select rp.user_id, rp.nickname, rp.avatar_id from public.room_players rp where rp.room_id = p_room
  on conflict (id) do nothing;
  update public.profiles pr
     set rounds_played = pr.rounds_played + 1,
         rounds_lost = pr.rounds_lost + case when pr.id = v_loser then 1 else 0 end,
         rounds_won = pr.rounds_won + case when pr.id is not distinct from v_winner then 1 else 0 end,
         total_points = pr.total_points + coalesce((c->'points'->>(pr.id::text))::int, 0)
   where pr.id in (select user_id from public.room_players where room_id = p_room);

  if v_over then
    update public.profiles pr set games_played = pr.games_played + 1
     where pr.id in (select user_id from public.room_players where room_id = p_room);
    update public.profiles pr set matches_won = pr.matches_won + 1
     where pr.id in (
       select rp.user_id from public.room_players rp
        where rp.room_id = p_room
          and (rp.score, -rp.losses, rp.first_finishes) = (
            select score, -losses, first_finishes from public.room_players
             where room_id = p_room
             order by score desc, losses asc, first_finishes desc limit 1));
  end if;
  return jsonb_build_object('matchOver', v_over, 'instanceId', v_inst);
end;
$$;
create or replace function public.rpc_join_room(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := private.caller(p);
  v_nick text := private.clean_nickname(p->>'nickname');
  v_av text := private.clean_avatar(p->>'avatarId');
  v_code text := upper(btrim(coalesce(p->>'code', '')));
  v_by_id uuid;
  r public.rooms;
  v_seat int;
  v_count int;
begin
  if v_code <> '' then
    -- Invite code is verified HERE, on the server, against the database.
    select * into r from public.rooms where code = v_code for update;
  else
    begin
      v_by_id := (p->>'roomId')::uuid;
    exception when others then
      v_by_id := null;
    end;
    if v_by_id is null then
      perform private.fail('invalid', 'لازم تكتب كود القعدة');
    end if;
    select * into r from public.rooms where id = v_by_id for update;
  end if;

  if not found or r.status = 'closed' then
    perform private.fail('not_found', 'كود القعدة ده مش موجود، اتأكد من الكود يا نجم');
  end if;

  -- Reconnect of an existing member
  if exists (select 1 from public.room_players where room_id = r.id and user_id = v_uid) then
    update public.room_players
       set is_connected = true,
           nickname = case when r.status = 'waiting' then v_nick else nickname end,
           avatar_id = case when r.status = 'waiting' then v_av else avatar_id end
     where room_id = r.id and user_id = v_uid;
    return jsonb_build_object('roomId', r.id, 'code', r.code, 'reconnected', true);
  end if;

  -- A private room can only be entered with its code (a bare room id is not enough)
  if v_code = '' and r.visibility = 'private' then
    perform private.fail('forbidden', 'القعدة الخاصة لازم تدخلها بالكود');
  end if;
  if v_uid = any (r.banned_user_ids) then
    perform private.fail('forbidden', 'صاحب القعدة خرجك من القعدة دي');
  end if;
  if r.expires_at <= now() then
    perform private.fail('not_found','ميعاد القعدة انتهى');
  end if;
  if r.status <> 'waiting' then
    perform private.fail('conflict', 'اللعب بدأ خلاص في القعدة دي!');
  end if;
  select count(*) into v_count from public.room_players where room_id = r.id;
  if v_count >= r.max_players then
    perform private.fail('conflict', 'القعدة كومبليت ومفيش كراسي فاضية!');
  end if;

  select s into v_seat from generate_series(0, 5) s
   where not exists (select 1 from public.room_players where room_id = r.id and seat = s)
   order by s limit 1;

  insert into public.profiles (id, nickname, avatar_id)
  values (v_uid, v_nick, v_av)
  on conflict (id) do update set nickname = excluded.nickname, avatar_id = excluded.avatar_id;

  insert into public.room_players (room_id, user_id, nickname, avatar_id, seat, ready, is_connected)
  values (r.id, v_uid, v_nick, v_av, v_seat, false, true);

  return jsonb_build_object('roomId', r.id, 'code', r.code, 'reconnected', false);
end;
$$;
create or replace function public.rpc_challenge_action(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := private.caller(p);
  v_action text := coalesce(p->>'action', 'complete');
  v_proof text := nullif(btrim(left(regexp_replace(coalesce(p->>'proofText', ''), '[<>]', '', 'g'), 300)), '');
  v_media uuid := nullif(p->>'mediaId', '')::uuid;
  r public.rooms;
  a public.challenge_assignments;
  v_new text;
begin
  if v_action not in ('complete', 'skip', 'redraw') then
    perform private.fail('invalid', 'إجراء الحكم غير صالح');
  end if;
  select * into r from public.rooms where id = (p->>'roomId')::uuid for update;
  if not found then perform private.fail('not_found', 'القعدة دي مش موجودة أو قفلت'); end if;
  if not exists (select 1 from public.room_players where room_id = r.id and user_id = v_uid) then
    perform private.fail('forbidden', 'إنت مش عضو في القعدة دي');
  end if;
  select * into a from public.challenge_assignments
   where room_id = r.id and match_number = r.match_number
   order by assigned_at desc limit 1 for update;
  if not found then perform private.fail('conflict', 'مفيش حكم مطلوب دلوقتي'); end if;
  if a.loser_id <> v_uid then
    perform private.fail('forbidden', 'اللاعب اللي لبس الشايب بس هو اللي ينفذ أو يغير الحكم');
  end if;
  if a.status <> 'pending' then
    perform private.fail('conflict', 'الحكم ده اتحسم خلاص');
  end if;

  if a.challenge_id='ch_999' and (v_action='redraw' or v_media is not null or v_proof is not null) then
    perform private.fail('invalid','حكم الصحاب من غير مرفقات');
  end if;

  if v_action = 'redraw' then
    if a.redraw_count >= 2 then
      perform private.fail('conflict', 'استنفذت محاولات تغيير الحكم في الجولة دي!');
    end if;
    v_new := private.pick_challenge(r.used_challenge_ids, a.challenge_id);
    update public.challenge_assignments
       set challenge_id = v_new, redraw_count = redraw_count + 1
     where instance_id = a.instance_id;
    update public.rooms set used_challenge_ids = array_append(used_challenge_ids, v_new) where id = r.id;
    return jsonb_build_object('instanceId', a.instance_id, 'status', 'pending', 'challengeId', v_new);
  end if;

  if v_media is not null and not exists (
       select 1 from public.media_attachments m
        where m.id = v_media and m.room_id = r.id and m.owner_id = a.loser_id and m.deleted_at is null) then
    perform private.fail('invalid', 'الملف المرفق مش تابع للحكم ده');
  end if;

  update public.challenge_assignments
     set status = case when v_action = 'complete' then 'completed' else 'skipped' end,
         proof_text = v_proof,
         media_id = coalesce(v_media, media_id)
   where instance_id = a.instance_id;

  if v_action = 'complete' then
    if a.challenge_id = 'ch_21' then
      update public.room_players set temporary_title = 'شايب المعمورة'
       where room_id = r.id and user_id = a.loser_id;
    end if;
  end if;
  return jsonb_build_object('instanceId', a.instance_id,
                            'status', case when v_action = 'complete' then 'completed' else 'skipped' end);
end;
$$;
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
  message_text text;
  next_table jsonb;
  challenge jsonb;
  loser_side int;
begin
  if actor is null then raise exception 'basra_forbidden'; end if;
  if op in ('create', 'join', 'join_public') then
    person := jsonb_build_object('uid', actor, 'name',
      left(regexp_replace(coalesce(nullif(btrim(p->>'name'), ''), 'لاعب'), '[[:cntrl:]<>]', '', 'g'), 24));
  end if;
  if op = 'create' then
    perform pg_advisory_xact_lock(hashtext(actor::text)::bigint);
    if (select count(*) from private.basra_state b join public.basra_rooms a on a.id=b.room_id
        where b.members->0->>'uid'=actor::text and a.created_at > now()-interval '1 hour') >= 10 then
      raise exception 'basra_rate_limited';
    end if;
    insert into public.basra_rooms(code,title,visibility)
      values (p->>'code',left(coalesce(nullif(btrim(regexp_replace(coalesce(p->>'title',''),'[[:cntrl:]<>]','','g')),''),'قعدة ' || (person->>'name')),36),
        coalesce(p->>'visibility','private')) returning * into r;
    insert into private.basra_state(room_id, seats, scoring, target, members, challenge_mode)
      values (r.id, (p->>'seats')::integer, p->>'scoring', (p->>'target')::integer, jsonb_build_array(person),coalesce(p->>'challengeMode','disabled'))
      returning * into s;
    update public.basra_rooms set version=version where id=r.id;
  else
    if op = 'join' then
      select * into r from public.basra_rooms where code=p->>'code' for update;
    else
      select * into r from public.basra_rooms where id=(p->>'roomId')::uuid for update;
    end if;
    if not found or r.closed then raise exception 'basra_missing'; end if;
    select * into s from private.basra_state where room_id=r.id;
    if not s.members @> jsonb_build_array(jsonb_build_object('uid', actor)) then
      if op not in ('join','join_public') or (op='join_public' and r.visibility <> 'public') then
        raise exception 'basra_forbidden';
      end if;
      if r.expires_at<=now() then raise exception 'basra_missing'; end if;
      if s.table_state is not null or jsonb_array_length(s.members) >= s.seats then
        raise exception 'basra_full';
      end if;
      update private.basra_state set members=members || jsonb_build_array(person)
        where room_id=r.id returning * into s;
      update public.basra_rooms set version=version+1 where id=r.id returning * into r;
    elsif op = 'leave' then
      if s.members->0->>'uid'=actor::text then
        update public.basra_rooms set closed=true,version=version+1 where id=r.id returning * into r;
      elsif s.table_state is null then
        update private.basra_state set members=(
          select jsonb_agg(value order by ord) from jsonb_array_elements(s.members) with ordinality m(value,ord)
          where value->>'uid'<>actor::text
        ) where room_id=r.id returning * into s;
        update public.basra_rooms set version=version+1 where id=r.id returning * into r;
      end if;
      return jsonb_build_object('ok',true);
    elsif op = 'send_chat' then
      message_text := btrim(p->>'text');
      if message_text is null or char_length(message_text) not between 1 and 400 then
        raise exception 'invalid move';
      end if;
      if (select count(*) from public.basra_chat where room_id=r.id and sender_id=actor
          and created_at>now()-interval '10 seconds') >= 6 then raise exception 'basra_rate_limited'; end if;
      insert into public.basra_chat(room_id,sender_id,sender_name,body)
        select r.id,actor,m->>'name',message_text from jsonb_array_elements(s.members) m where m->>'uid'=actor::text;
      return jsonb_build_object('ok',true);
    elsif op = 'save' then
      action_id := (p->>'actionId')::uuid;
      requested := (p->>'version')::integer;
      if action_id is null or requested is null then raise exception 'basra_invalid'; end if;
      if not (s.last_action is not distinct from action_id and s.last_actor is not distinct from actor) then
        if r.version <> requested then raise exception 'basra_stale'; end if;
        next_table := p->'table';
        if s.challenge_mode<>'disabled' and next_table->>'points' is not null
          and s.table_state->>'points' is null then
          if (next_table->'points'->>0)::int <> (next_table->'points'->>1)::int then
            loser_side := case when (next_table->'points'->>0)::int < (next_table->'points'->>1)::int then 0 else 1 end;
            if s.challenge_mode='friends' then
              challenge := jsonb_build_object('title','حكم من الصحاب','description','اتفقوا على الحكم مع بعض');
            else
              select jsonb_build_object('title',title,'description',description)
                into challenge from public.challenges where enabled order by random() limit 1;
            end if;
            if challenge is not null then
              next_table := jsonb_set(next_table,'{challenge}',challenge ||
                jsonb_build_object('side',loser_side,'status','pending'));
            end if;
          end if;
        end if;
        update private.basra_state set table_state=next_table, last_action=action_id, last_actor=actor
          where room_id=r.id returning * into s;
        update public.basra_rooms set version=version+1 where id=r.id returning * into r;
      end if;
    elsif op not in ('join', 'join_public', 'read') then
      raise exception 'basra_invalid';
    end if;
  end if;
  return jsonb_build_object('id', r.id, 'code', r.code, 'version', r.version,
    'title',r.title,'challengeMode',s.challenge_mode,'seats', s.seats, 'scoring', s.scoring, 'target', s.target,
    'members', s.members, 'table', s.table_state,
    'lastAction', s.last_action, 'lastActor', s.last_actor);
end $$;
-- Voice token issuance for Basra reuses the existing grant, limits and Agora SDK.
create function public.rpc_basra_voice(p jsonb) returns boolean
language sql stable security definer set search_path=pg_catalog as $$
  select exists(select 1 from public.basra_rooms r join private.basra_state s on s.room_id=r.id
    where r.id=(p->>'roomId')::uuid and r.voice_enabled and not r.closed
      and s.members @> jsonb_build_array(jsonb_build_object('uid',p->>'actor')))
$$;
revoke all on function public.rpc_basra_voice(jsonb) from public,anon,authenticated;
grant execute on function public.rpc_basra_voice(jsonb) to service_role;
