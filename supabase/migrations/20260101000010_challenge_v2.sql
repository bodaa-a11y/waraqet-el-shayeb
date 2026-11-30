-- Challenge V2 is opt-in per room. Existing rooms and legacy assignments keep their behavior.
alter table public.rooms
  add column challenge_v2_level text check (challenge_v2_level in ('fun','awkward','bold')),
  add column challenge_v2_schedule text check (challenge_v2_schedule in ('every_round','end_of_match'));

create table private.challenge_v2_catalog (
  id text primary key,
  level text not null check (level in ('fun','awkward','bold')),
  category text not null check (category in ('voice','acting','movement','imitation','comedy')),
  seconds integer not null check (seconds between 0 and 90),
  title text not null,
  description text not null
);
create index challenge_v2_catalog_level on private.challenge_v2_catalog(level);

create table private.challenge_v2_custom (
  id text primary key default ('custom_' || gen_random_uuid()::text),
  room_id uuid not null references public.rooms(id) on delete cascade,
  title text not null,
  description text not null,
  seconds integer not null check (seconds between 0 and 90),
  unique(room_id, description)
);
create table private.challenge_v2_used (
  room_id uuid not null references public.rooms(id) on delete cascade,
  match_number integer not null,
  challenge_id text not null,
  primary key(room_id, match_number, challenge_id)
);
create table private.challenge_v2_offers (
  id uuid primary key default gen_random_uuid(),
  revision uuid not null default gen_random_uuid(),
  room_id uuid not null references public.rooms(id) on delete cascade,
  match_number integer not null,
  round_number smallint not null,
  loser_id uuid not null references auth.users(id) on delete cascade,
  slots text[] not null check (cardinality(slots) = 3),
  redraw_count integer not null default 0 check (redraw_count between 0 and 2),
  picked_slot integer check (picked_slot between 0 and 2),
  status text not null default 'offered'
    check (status in ('offered','revealed','voting','completed','skipped')),
  ends_at timestamptz,
  unique(room_id, match_number, round_number)
);
create table private.challenge_v2_votes (
  offer_id uuid not null references private.challenge_v2_offers(id) on delete cascade,
  voter_id uuid not null references auth.users(id) on delete cascade,
  approved boolean not null,
  primary key(offer_id, voter_id)
);

create or replace function public.rpc_create_room_v2(p jsonb)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare
  result jsonb;
  room uuid;
  lv text := p->>'challengeLevel';
  mode text := coalesce(p->>'challengeMode','every_round');
  items jsonb := coalesce(p->'customChallenges','[]'::jsonb);
  item jsonb;
  headline text;
  body text;
  timer integer;
begin
  perform private.caller(p);
  if lv is null or mode = 'disabled' then return public.rpc_create_room(p); end if;
  if lv not in ('fun','awkward','bold') or mode not in ('every_round','end_of_match')
     or jsonb_typeof(items) <> 'array' then
    perform private.fail('invalid','مستوى الأحكام أو القائمة غير صالح');
  end if;

  if jsonb_array_length(items)>12 then
    perform private.fail('invalid','القعدة تقبل ١٢ حكم مخصص');
  end if;

  result := public.rpc_create_room(p || '{"challengeMode":"disabled"}'::jsonb);
  room := (result->>'roomId')::uuid;
  update public.rooms
    set challenge_v2_level=lv, challenge_v2_schedule=mode
    where id=room;

  for item in select value from jsonb_array_elements(items) loop
    headline := btrim(regexp_replace(coalesce(item->>'title',''),'[<>]','','g'));
    body := btrim(regexp_replace(coalesce(item->>'description',''),'[<>]','','g'));
    timer := coalesce((item->>'seconds')::integer,0);
    if char_length(headline) not between 2 and 60 or char_length(body) not between 5 and 240
       or timer not between 0 and 90 then
      perform private.fail('invalid','عنوان الحكم أو تفاصيله أو وقته مش صالح');
    end if;
    insert into private.challenge_v2_custom(room_id,title,description,seconds)
      values(room,headline,body,timer) on conflict(room_id,description) do nothing;
  end loop;
  return result;
end $$;

create or replace function private.next_challenge_v2_slots(
  room uuid, match integer, difficulty text
) returns text[] language plpgsql set search_path=public,pg_temp as $$
declare
  picked text[];
begin
  select array_agg(x.id order by x.draw_order) into picked
  from (
    select candidate.id, random() as draw_order
    from (
      select c.id from private.challenge_v2_catalog c where c.level=difficulty
      union all
      select c.id from private.challenge_v2_custom c where c.room_id=room
    ) candidate
    where not exists (
      select 1 from private.challenge_v2_used u
      where u.room_id=room and u.match_number=match and u.challenge_id=candidate.id
    )
    order by draw_order limit 3
  ) x;
  if coalesce(cardinality(picked),0) < 3 then return null; end if;
  insert into private.challenge_v2_used(room_id,match_number,challenge_id)
  select room,match,x from unnest(picked) x;
  return picked;
end $$;

create or replace function public.rpc_challenge_v2(p jsonb)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare
  who uuid := private.caller(p);
  requested_room uuid := (p->>'roomId')::uuid;
  op text := coalesce(p->>'op','read');
  r public.rooms;
  a private.challenge_v2_offers;
  picked text[];
  revealed jsonb;
  pos integer;
  timer integer;
  votes_for integer;
  votes_against integer;
  voters integer;
  mine boolean;
begin
  select * into r from public.rooms where id=requested_room for update;
  if not found then perform private.fail('not_found','القعدة مش متاحة'); end if;
  if not exists(select 1 from public.room_players
    where room_id=r.id and user_id=who) then
    perform private.fail('forbidden','إنت مش عضو في القعدة دي');
  end if;
  if r.challenge_v2_level is null or r.last_loser_id is null
     or r.status not in ('round_results','finished')
     or (r.challenge_v2_schedule='end_of_match' and r.status<>'finished') then
    return jsonb_build_object('active',false);
  end if;

  select * into a from private.challenge_v2_offers
    where room_id=r.id and match_number=r.match_number and round_number=r.round_number;
  if not found then
    if op <> 'read' then perform private.fail('conflict','حدّث كروت الحكم وجرّب تاني'); end if;
    picked := private.next_challenge_v2_slots(r.id,r.match_number,r.challenge_v2_level);
    if picked is null then return jsonb_build_object('active',false,'exhausted',true); end if;
    insert into private.challenge_v2_offers(room_id,match_number,round_number,loser_id,slots)
      values(r.id,r.match_number,r.round_number,r.last_loser_id,picked) returning * into a;
  end if;

  mine := a.loser_id=who;
  if op <> 'read' and (p->>'revision') is distinct from a.revision::text then
    perform private.fail('stale_version','الكروت اتغيّرت، حدّث وجرّب تاني');
  end if;
  if op in ('choose','redraw','skip','timer','submit') and not mine then
    perform private.fail('forbidden','اللاعب صاحب الحكم بس اللي يقرر');
  end if;
  if op='choose' and a.status='offered' then
    pos := (p->>'slot')::integer;
    if pos is null or pos not between 0 and 2 then perform private.fail('invalid','اختار كارت من التلاتة'); end if;
    update private.challenge_v2_offers set picked_slot=pos,status='revealed'
      where id=a.id returning * into a;
  elsif op='redraw' and a.status in ('offered','revealed') and a.redraw_count<2 then
    picked := private.next_challenge_v2_slots(r.id,r.match_number,r.challenge_v2_level);
    if picked is null then perform private.fail('conflict','الأحكام المتاحة خلصت، تقدر تتخطّى'); end if;
    update private.challenge_v2_offers set slots=picked,picked_slot=null,status='offered',
      revision=gen_random_uuid(),redraw_count=a.redraw_count+1,ends_at=null where id=a.id returning * into a;
  elsif op='skip' and a.status in ('offered','revealed','voting') then
    update private.challenge_v2_offers set status='skipped' where id=a.id returning * into a;
  elsif op='timer' and a.status='revealed' then
    select e.seconds into timer from (
      select id,seconds from private.challenge_v2_catalog
      union all select id,seconds from private.challenge_v2_custom where room_id=r.id
    ) e where e.id=a.slots[a.picked_slot+1];
    if coalesce(timer,0)>0 and a.ends_at is null then
      update private.challenge_v2_offers set ends_at=clock_timestamp()+make_interval(secs=>timer)
        where id=a.id returning * into a;
    end if;
  elsif op='submit' and a.status='revealed' then
    update private.challenge_v2_offers set status='voting' where id=a.id returning * into a;
  elsif op='vote' and a.status='voting' and not mine then
    if jsonb_typeof(p->'approved') is distinct from 'boolean' then
      perform private.fail('invalid','اختيار التصويت مش صالح');
    end if;
    insert into private.challenge_v2_votes(offer_id,voter_id,approved)
      values(a.id,who,(p->>'approved')::boolean)
      on conflict(offer_id,voter_id) do update set approved=excluded.approved;
  elsif op<>'read' then
    perform private.fail('conflict','الحركة دي مش متاحة في المرحلة الحالية');
  end if;

  select count(*) filter(where v.approved),count(*) filter(where not v.approved)
    into votes_for,votes_against
    from private.challenge_v2_votes v join public.room_players rp
      on rp.room_id=r.id and rp.user_id=v.voter_id where v.offer_id=a.id;
  select count(*) into voters from public.room_players
    where room_id=r.id and user_id<>a.loser_id;
  if a.status='voting' and votes_for+votes_against>=voters then
    update private.challenge_v2_offers set status='completed' where id=a.id returning * into a;
  end if;
  if a.picked_slot is not null then
    select to_jsonb(e) into revealed from (
      select id,category,seconds,title,description from private.challenge_v2_catalog
      union all select id,'comedy',seconds,title,description from private.challenge_v2_custom where room_id=r.id
    ) e where e.id=a.slots[a.picked_slot+1];
  end if;

  if op<>'read' then update public.rooms set updated_at=clock_timestamp() where id=r.id; end if;
  return jsonb_build_object(
    'active',true, 'status',a.status, 'level',r.challenge_v2_level, 'revision',a.revision,
    'round',a.round_number,'mine',mine,'loserId',a.loser_id,
    'pickedSlot',a.picked_slot,'challenge',revealed,'deadline',a.ends_at,
    'votesFor',votes_for,'votesAgainst',votes_against,'eligibleVoters',voters,
    'redrawCount',a.redraw_count,'myVote',(select approved from private.challenge_v2_votes
      where offer_id=a.id and voter_id=who)
  );
end $$;

revoke all on function public.rpc_create_room_v2(jsonb), public.rpc_challenge_v2(jsonb)
  from public,anon,authenticated;
grant execute on function public.rpc_create_room_v2(jsonb), public.rpc_challenge_v2(jsonb)
  to service_role;
revoke all on function private.next_challenge_v2_slots(uuid,integer,text) from public,anon,authenticated;
revoke all on private.challenge_v2_catalog, private.challenge_v2_custom,
  private.challenge_v2_used, private.challenge_v2_offers, private.challenge_v2_votes
  from public,anon,authenticated;
