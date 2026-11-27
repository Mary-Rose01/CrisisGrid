-- 004_dispatch.sql (F4)
create or replace function suggest_units(p_incident uuid, p_limit int default 5)
returns table(unit_id uuid, unit_name text, agency_name text, distance_km numeric, capability_match boolean)
language sql stable as $$
  select u.id, u.name, a.name,
         round((st_distance(u.geom, i.geom)/1000)::numeric, 2),
         (i.type = any(u.capability))
  from incidents i
  join units u on u.status = 'available'
  join agencies a on a.id = u.agency_id
  where i.id = p_incident
  order by (i.type = any(u.capability)) desc, st_distance(u.geom, i.geom) asc
  limit p_limit $$;

create or replace function confirm_dispatch(p_incident uuid, p_unit uuid)
returns uuid language plpgsql security definer set search_path=public as $$
declare d uuid;
begin
  if not is_ops() then raise exception 'not allowed'; end if;
  if not exists (select 1 from units where id = p_unit and status = 'available') then
    raise exception 'unit not available';
  end if;
  insert into dispatches(incident_id, unit_id, status, dispatched_by)
    values (p_incident, p_unit, 'confirmed', auth.uid()) returning id into d;
  update units set status = 'dispatched', updated_at = now() where id = p_unit;
  update incidents set status = 'assigned' where id = p_incident and status in ('reported','verified','assigned');
  insert into incident_events(incident_id, actor_id, event, note) values (p_incident, auth.uid(), 'dispatched', 'Unit assigned');
  return d;
end $$;

create or replace function advance_dispatch(p_dispatch uuid, p_status dispatch_status)
returns void language plpgsql security definer set search_path=public as $$
declare d dispatches; u units;
begin
  select * into d from dispatches where id = p_dispatch;
  select * into u from units where id = d.unit_id;
  if not (is_ops() or u.responder_id = auth.uid()) then raise exception 'not allowed'; end if;
  update dispatches set status = p_status, updated_at = now() where id = p_dispatch;
  if p_status = 'en_route' then
    update incidents set status = 'en_route' where id = d.incident_id;
  elsif p_status = 'on_scene' then
    update incidents set status = 'on_scene' where id = d.incident_id;
  elsif p_status in ('completed','cancelled') then
    update units set status = 'available', updated_at = now() where id = d.unit_id;
    if p_status = 'completed' and not exists (
      select 1 from dispatches where incident_id = d.incident_id and id <> p_dispatch
        and status in ('confirmed','en_route','on_scene')) then
      update incidents set status = 'resolved' where id = d.incident_id;
    end if;
  end if;
  insert into incident_events(incident_id, actor_id, event) values (d.incident_id, auth.uid(), 'dispatch_'||p_status::text);
end $$;
