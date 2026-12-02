-- 006_evac_centers.sql (F5): atomic check-in/out with auto-'full' status
-- and PostGIS nearest-open evacuation center lookup.
-- Run after 005_hardening.sql. Safe to re-run.

create or replace function evac_checkin_out(p_center uuid, p_delta int)
returns evac_centers
language plpgsql security definer set search_path=public as $$
declare
  c evac_centers%rowtype;
  new_occ int;
  new_status text;
begin
  select * into c from evac_centers where id = p_center for update;
  if not found then raise exception 'evacuation center not found'; end if;

  if not (is_ops() or (auth_role() = 'facility' and c.manager_id = auth.uid())) then
    raise exception 'not allowed';
  end if;

  if c.status = 'closed' and p_delta > 0 then
    raise exception 'cannot check in to a closed center';
  end if;

  new_occ := c.occupancy + p_delta;
  if new_occ < 0 then
    raise exception 'occupancy cannot be negative';
  end if;
  if new_occ > c.capacity then
    raise exception 'exceeds center capacity (%)', c.capacity;
  end if;

  new_status := case
    when c.status = 'closed' then 'closed'
    when new_occ >= c.capacity then 'full'
    else 'open'
  end;

  update evac_centers
  set occupancy = new_occ, status = new_status, updated_at = now()
  where id = p_center
  returning * into c;

  return c;
end $$;
grant execute on function evac_checkin_out(uuid, int) to authenticated;

create or replace function nearest_open_evac_centers(p_lat double precision, p_lng double precision, p_limit int default 5)
returns table(
  center_id uuid,
  name text,
  barangay text,
  remaining int,
  capacity int,
  has_medical boolean,
  distance_km numeric
)
language sql stable set search_path=public as $$
  select
    e.id,
    e.name,
    e.barangay,
    greatest(e.capacity - e.occupancy, 0),
    e.capacity,
    e.has_medical,
    round((st_distance(e.geom, st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography) / 1000)::numeric, 2)
  from evac_centers e
  where e.status = 'open' and e.occupancy < e.capacity
  order by st_distance(e.geom, st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography) asc
  limit p_limit;
$$;
grant execute on function nearest_open_evac_centers(double precision, double precision, int) to anon, authenticated;
