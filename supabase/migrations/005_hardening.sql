-- 005_hardening.sql: spatial/query indexes, integrity CHECK constraints,
-- tighter RLS scoping (facility & responder), guarded suggest_units,
-- and configurable priority scoring weights.
-- Run after 004b_security_hardening.sql. Safe to re-run (idempotent).

-- 1. Spatial & operational indexes
create index if not exists idx_units_geom on units using gist(geom);
create index if not exists idx_units_status on units(status);
create index if not exists idx_dispatches_incident_status on dispatches(incident_id, status);
create index if not exists idx_dispatches_unit_status on dispatches(unit_id, status);

alter table evac_centers
  add column if not exists geom geography(point,4326)
  generated always as (st_setsrid(st_makepoint(lng,lat),4326)::geography) stored;
create index if not exists idx_evac_centers_geom on evac_centers using gist(geom);

-- 2. Data integrity CHECK constraints
do $$
begin
  alter table incidents add constraint incidents_affected_nonneg check (affected_count >= 0);
exception when duplicate_object then null;
end $$;

do $$
begin
  alter table incidents add constraint incidents_lat_range check (lat between -90 and 90);
exception when duplicate_object then null;
end $$;

do $$
begin
  alter table incidents add constraint incidents_lng_range check (lng between -180 and 180);
exception when duplicate_object then null;
end $$;

do $$
begin
  alter table units add constraint units_lat_range check (lat between -90 and 90);
exception when duplicate_object then null;
end $$;

do $$
begin
  alter table units add constraint units_lng_range check (lng between -180 and 180);
exception when duplicate_object then null;
end $$;

do $$
begin
  alter table evac_centers add constraint evac_capacity_pos check (capacity > 0);
exception when duplicate_object then null;
end $$;

do $$
begin
  alter table evac_centers add constraint evac_occupancy_bounds check (occupancy >= 0 and occupancy <= capacity);
exception when duplicate_object then null;
end $$;

-- 3. Scope facility staff to their own evacuation center
alter table evac_centers add column if not exists manager_id uuid references profiles(id);

update evac_centers
set manager_id = (select id from auth.users where email = 'facility@demo.ph')
where name = 'Cebu City Sports Center'
  and exists (select 1 from profiles where id = (select id from auth.users where email = 'facility@demo.ph'));

drop policy if exists evac_write on evac_centers;
drop policy if exists evac_ops on evac_centers;
drop policy if exists evac_facility_update on evac_centers;

create policy evac_ops on evac_centers for all to authenticated
  using (is_ops()) with check (is_ops());

create policy evac_facility_update on evac_centers for update to authenticated
  using (auth_role() = 'facility' and manager_id = auth.uid())
  with check (auth_role() = 'facility' and manager_id = auth.uid());

-- 4. Scope responder dispatch visibility to their own unit
drop policy if exists dispatch_read on dispatches;
create policy dispatch_read on dispatches for select to authenticated
  using (
    is_ops()
    or exists (
      select 1 from units u
      where u.id = unit_id and u.responder_id = auth.uid()
    )
  );

-- 5. Guard suggest_units so only ops (admin/dispatcher) can invoke it
create or replace function suggest_units(p_incident uuid, p_limit int default 5)
returns table(unit_id uuid, unit_name text, agency_name text, distance_km numeric, capability_match boolean)
language plpgsql stable set search_path=public as $$
begin
  if not is_ops() then raise exception 'not allowed'; end if;
  return query
    select u.id, u.name, a.name,
           round((st_distance(u.geom, i.geom)/1000)::numeric, 2),
           (i.type = any(u.capability))
    from incidents i
    join units u on u.status = 'available'
    join agencies a on a.id = u.agency_id
    where i.id = p_incident
    order by (i.type = any(u.capability)) desc, st_distance(u.geom, i.geom) asc
    limit p_limit;
end $$;

-- 6. Configurable scoring weights table (replaces hardcoded numbers in compute_priority)
create table if not exists scoring_weights (
  id int primary key default 1 check (id = 1),
  severity_weight int not null default 12 check (severity_weight > 0),
  affected_divisor int not null default 5 check (affected_divisor > 0),
  affected_cap int not null default 25 check (affected_cap >= 0),
  vulnerable_bonus int not null default 10 check (vulnerable_bonus >= 0),
  verification_weight int not null default 2 check (verification_weight >= 0),
  verification_cap int not null default 10 check (verification_cap >= 0),
  type_weights jsonb not null default '{"earthquake":8,"fire":8,"landslide":6,"flood":5,"typhoon":5,"medical":4,"other":0}'::jsonb,
  critical_threshold int not null default 80,
  high_threshold int not null default 60,
  medium_threshold int not null default 40,
  updated_at timestamptz not null default now()
);

insert into scoring_weights (id) values (1) on conflict (id) do nothing;

alter table scoring_weights enable row level security;
drop policy if exists scoring_weights_read on scoring_weights;
drop policy if exists scoring_weights_admin on scoring_weights;
create policy scoring_weights_read on scoring_weights for select to authenticated using (true);
create policy scoring_weights_admin on scoring_weights for all to authenticated
  using (auth_role() = 'admin') with check (auth_role() = 'admin');

grant select on scoring_weights to authenticated;

create or replace function compute_priority()
returns trigger language plpgsql set search_path=public as $$
declare
  w scoring_weights%rowtype;
  sev_pts int;
  aff_pts int;
  vuln_pts int;
  type_pts int;
  ver_pts int;
  s int;
begin
  select * into w from scoring_weights where id = 1;

  sev_pts  := coalesce(new.severity, 1) * coalesce(w.severity_weight, 12);
  aff_pts  := least(greatest(coalesce(new.affected_count, 0), 0) / greatest(coalesce(w.affected_divisor, 5), 1), coalesce(w.affected_cap, 25));
  vuln_pts := case when coalesce(new.has_vulnerable, false) then coalesce(w.vulnerable_bonus, 10) else 0 end;
  type_pts := coalesce((w.type_weights ->> new.type::text)::int, 0);
  ver_pts  := least(greatest(coalesce(new.verification_score, 0), 0) * coalesce(w.verification_weight, 2), coalesce(w.verification_cap, 10));

  s := sev_pts + aff_pts + vuln_pts + type_pts + ver_pts;
  new.priority_score := s;
  new.priority_label := case
    when s >= coalesce(w.critical_threshold, 80) then 'critical'
    when s >= coalesce(w.high_threshold, 60)     then 'high'
    when s >= coalesce(w.medium_threshold, 40)   then 'medium'
    else 'low'
  end;
  new.updated_at := now();
  return new;
end $$;

-- Read-only explanation RPC so UI chips never drift from database weights
create or replace function explain_priority(p_incident uuid)
returns table(label text, points int)
language plpgsql stable set search_path=public as $$
declare
  i incidents%rowtype;
  w scoring_weights%rowtype;
begin
  select * into i from incidents where id = p_incident;
  if not found then return; end if;
  select * into w from scoring_weights where id = 1;

  label := 'Severity';
  points := coalesce(i.severity, 1) * coalesce(w.severity_weight, 12);
  return next;

  label := 'Affected';
  points := least(greatest(coalesce(i.affected_count, 0), 0) / greatest(coalesce(w.affected_divisor, 5), 1), coalesce(w.affected_cap, 25));
  return next;

  if coalesce(i.has_vulnerable, false) then
    label := 'Vulnerable';
    points := coalesce(w.vulnerable_bonus, 10);
    return next;
  end if;

  label := 'Type: ' || i.type::text;
  points := coalesce((w.type_weights ->> i.type::text)::int, 0);
  return next;

  label := 'Verification';
  points := least(greatest(coalesce(i.verification_score, 0), 0) * coalesce(w.verification_weight, 2), coalesce(w.verification_cap, 10));
  return next;
end $$;
grant execute on function explain_priority(uuid) to authenticated;
