-- 004b_security_hardening.sql: tighten RLS policies and harden dispatch RPCs.
-- Run this in the Supabase SQL Editor after 001b_grants.sql and 004_dispatch.sql.

-- 1. Restrict responders to updating ONLY their own unit's lat/lng via RPC (instead of full-row UPDATE)
drop policy if exists units_self on units;

create or replace function update_my_unit_location(p_lat double precision, p_lng double precision)
returns void language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  if p_lat not between -90 and 90 or p_lng not between -180 and 180 then
    raise exception 'invalid coordinates';
  end if;
  update units
    set lat = p_lat, lng = p_lng, updated_at = now()
    where responder_id = auth.uid();
  if not found then raise exception 'no unit linked to your account'; end if;
end $$;
grant execute on function update_my_unit_location(double precision, double precision) to authenticated;

-- 2. Restrict inventory writes to admin, or dispatcher/facility of the same agency (exclude responders)
drop policy if exists inv_write on inventory_items;
create policy inv_write on inventory_items for all to authenticated
  using (auth_role() = 'admin' or (auth_role() in ('dispatcher','facility') and agency_id = auth_agency()))
  with check (auth_role() = 'admin' or (auth_role() in ('dispatcher','facility') and agency_id = auth_agency()));

-- 3. Restrict announcements to ops (admin/dispatcher)
drop policy if exists msg_insert on messages;
create policy msg_insert on messages for insert to authenticated with check (
  sender_id = auth.uid()
  and ((is_announcement and is_ops()) or (not is_announcement and is_staff()))
);

-- 4. Harden confirm_dispatch: lock unit row (prevents double-dispatch race) and validate incident status
create or replace function confirm_dispatch(p_incident uuid, p_unit uuid)
returns uuid language plpgsql security definer set search_path=public as $$
declare d uuid; inc_status incident_status;
begin
  if not is_ops() then raise exception 'not allowed'; end if;

  select status into inc_status from incidents where id = p_incident;
  if not found then raise exception 'incident not found'; end if;
  if inc_status in ('resolved','rejected') then
    raise exception 'cannot dispatch to a closed incident';
  end if;

  perform 1 from units where id = p_unit and status = 'available' for update;
  if not found then raise exception 'unit not available'; end if;

  insert into dispatches(incident_id, unit_id, status, dispatched_by)
    values (p_incident, p_unit, 'confirmed', auth.uid()) returning id into d;
  update units set status = 'dispatched', updated_at = now() where id = p_unit;
  update incidents set status = 'assigned' where id = p_incident and status in ('reported','verified','assigned');
  insert into incident_events(incident_id, actor_id, event, note) values (p_incident, auth.uid(), 'dispatched', 'Unit assigned');
  return d;
end $$;

-- 5. Harden advance_dispatch: null checks and strict state-transition validation
create or replace function advance_dispatch(p_dispatch uuid, p_status dispatch_status)
returns void language plpgsql security definer set search_path=public as $$
declare d dispatches; u units;
begin
  select * into d from dispatches where id = p_dispatch for update;
  if not found then raise exception 'dispatch not found'; end if;

  select * into u from units where id = d.unit_id;
  if not found then raise exception 'unit not found'; end if;

  if not (is_ops() or u.responder_id = auth.uid()) then raise exception 'not allowed'; end if;

  if not (
    (d.status = 'confirmed' and p_status in ('en_route','cancelled')) or
    (d.status = 'en_route'  and p_status in ('on_scene','cancelled')) or
    (d.status = 'on_scene'  and p_status in ('completed','cancelled'))
  ) then
    raise exception 'invalid dispatch status transition from % to %', d.status, p_status;
  end if;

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
