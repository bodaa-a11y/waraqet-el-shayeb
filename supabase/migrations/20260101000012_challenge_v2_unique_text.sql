-- Dedupe normalized wording across the room's catalog and custom challenges.
create or replace function private.next_challenge_v2_slots(
  room uuid, match integer, difficulty text
) returns text[] language plpgsql set search_path=public,pg_temp as $$
declare
  picked text[];
begin
  with all_options as (
    select c.id, 0 as priority,
      lower(btrim(regexp_replace(c.description,'[[:space:]]+',' ','g'))) as prompt_key
    from private.challenge_v2_catalog c where c.level=difficulty
    union all
    select c.id, 1 as priority,
      lower(btrim(regexp_replace(c.description,'[[:space:]]+',' ','g')))
    from private.challenge_v2_custom c where c.room_id=room
  ), already_offered as (
    select o.prompt_key
    from private.challenge_v2_used u join all_options o on o.id=u.challenge_id
    where u.room_id=room and u.match_number=match
  ), distinct_options as (
    select distinct on (o.prompt_key) o.id
    from all_options o
    where not exists (select 1 from already_offered a where a.prompt_key=o.prompt_key)
    order by o.prompt_key,o.priority,o.id
  )
  select array_agg(x.id order by x.draw_order) into picked
  from (select id,random() as draw_order from distinct_options order by draw_order limit 3) x;

  if coalesce(cardinality(picked),0) < 3 then return null; end if;
  insert into private.challenge_v2_used(room_id,match_number,challenge_id)
  select room,match,x from unnest(picked) x;
  return picked;
end $$;
