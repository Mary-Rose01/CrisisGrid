-- =============================================================================
-- CrisisGrid — Combined One-Shot Supabase Setup Script
-- =============================================================================
-- Assembled in chronological order from supabase/migrations/ (001 through 010).
-- Prerequisites: Enable the `postgis` extension in Supabase Dashboard -> Extensions.
-- For incremental/CLI workflows, use the individual files in supabase/migrations/.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- SOURCE: supabase/migrations/001_base.sql
-- -----------------------------------------------------------------------------
create extension if not exists postgis;

create type user_role as enum ('admin','dispatcher','responder','facility','citizen');
create type incident_type as enum ('typhoon','flood','earthquake','fire','landslide','medical','other');
create type incident_status as enum ('reported','verified','assigned','en_route','on_scene','resolved','rejected');
create type unit_status as enum ('available','dispatched','offline');
create type dispatch_status as enum ('suggested','confirmed','en_route','on_scene','completed','cancelled');

create table agencies (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  kind text not null check (kind in ('government','hospital','fire','police','relief','lgu')),
  created_at timestamptz default now()
);

create table profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  role user_role not null default 'citizen',
  agency_id uuid references agencies(id),
  created_at timestamptz default now()
);

create table incidents (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid references profiles(id),
  type incident_type not null,
  title text not null,
  description text,
  severity int not null check (severity between 1 and 5),
  affected_count int not null default 0,
  has_vulnerable boolean not null default false,
  lat double precision not null,
  lng double precision not null,
  geom geography(point,4326) generated always as (st_setsrid(st_makepoint(lng,lat),4326)::geography) stored,
  barangay text,
  status incident_status not null default 'reported',
  priority_score int not null default 0,
  priority_label text not null default 'low',
  verification_score int not null default 0,
  is_simulated boolean not null default false,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);
create index on incidents using gist(geom);
create index on incidents(status, priority_score desc);

create table incident_events (
  id uuid primary key default gen_random_uuid(),
  incident_id uuid not null references incidents(id) on delete cascade,
  actor_id uuid,
  event text not null,
  note text,
  created_at timestamptz default now()
);

create table units (
  id uuid primary key default gen_random_uuid(),
  agency_id uuid not null references agencies(id),
  responder_id uuid references profiles(id),
  name text not null,
  capability incident_type[] not null default '{}',
  status unit_status not null default 'available',
  lat double precision not null,
  lng double precision not null,
  geom geography(point,4326) generated always as (st_setsrid(st_makepoint(lng,lat),4326)::geography) stored,
  updated_at timestamptz default now()
);

create table dispatches (
  id uuid primary key default gen_random_uuid(),
  incident_id uuid not null references incidents(id) on delete cascade,
  unit_id uuid not null references units(id),
  status dispatch_status not null default 'suggested',
  dispatched_by uuid references profiles(id),
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table evac_centers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  barangay text,
  lat double precision not null,
  lng double precision not null,
  capacity int not null,
  occupancy int not null default 0,
  status text not null default 'open' check (status in ('open','full','closed')),
  has_medical boolean not null default false,
  needs text,
  updated_at timestamptz default now()
);

create table inventory_items (
  id uuid primary key default gen_random_uuid(),
  agency_id uuid not null references agencies(id),
  name text not null,
  category text not null,
  quantity int not null default 0,
  unit_label text not null default 'pcs',
  low_threshold int not null default 10,
  updated_at timestamptz default now()
);

create table inventory_requests (
  id uuid primary key default gen_random_uuid(),
  item_name text not null,
  qty int not null,
  from_agency_id uuid not null references agencies(id),
  to_agency_id uuid not null references agencies(id),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  requested_by uuid references profiles(id),
  created_at timestamptz default now()
);

create table messages (
  id uuid primary key default gen_random_uuid(),
  incident_id uuid references incidents(id) on delete cascade,
  sender_id uuid not null references profiles(id),
  body text not null,
  is_announcement boolean not null default false,
  created_at timestamptz default now()
);

-- helpers
create or replace function auth_role() returns user_role language sql stable security definer set search_path=public as $$
  select role from profiles where id = auth.uid() $$;
create or replace function auth_agency() returns uuid language sql stable security definer set search_path=public as $$
  select agency_id from profiles where id = auth.uid() $$;
create or replace function is_staff() returns boolean language sql stable security definer set search_path=public as $$
  select coalesce(auth_role() in ('admin','dispatcher','responder','facility'), false) $$;
create or replace function is_ops() returns boolean language sql stable security definer set search_path=public as $$
  select coalesce(auth_role() in ('admin','dispatcher'), false) $$;

-- new auth user -> profile (role defaults to citizen)
create or replace function handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$
begin
  insert into profiles(id, full_name) values (new.id, coalesce(new.raw_user_meta_data->>'full_name',''));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function handle_new_user();

-- priority scoring (the "classification engine")
create or replace function compute_priority() returns trigger language plpgsql as $$
declare s int;
begin
  s := new.severity*12
     + least(new.affected_count/5, 25)
     + case when new.has_vulnerable then 10 else 0 end
     + case new.type when 'earthquake' then 8 when 'fire' then 8 when 'landslide' then 6
                     when 'flood' then 5 when 'typhoon' then 5 when 'medical' then 4 else 0 end
     + least(new.verification_score*2, 10);
  new.priority_score := s;
  new.priority_label := case when s>=80 then 'critical' when s>=60 then 'high' when s>=40 then 'medium' else 'low' end;
  new.updated_at := now();
  return new;
end $$;
create trigger trg_priority before insert or update of severity, affected_count, has_vulnerable, type, verification_score
  on incidents for each row execute function compute_priority();

-- RLS
alter table agencies enable row level security;
alter table profiles enable row level security;
alter table incidents enable row level security;
alter table incident_events enable row level security;
alter table units enable row level security;
alter table dispatches enable row level security;
alter table evac_centers enable row level security;
alter table inventory_items enable row level security;
alter table inventory_requests enable row level security;
alter table messages enable row level security;

create policy agencies_read on agencies for select to authenticated using (true);
create policy agencies_admin on agencies for all to authenticated using (auth_role()='admin') with check (auth_role()='admin');

create policy profiles_read on profiles for select to authenticated using (id = auth.uid() or is_staff());
create policy profiles_admin_update on profiles for update to authenticated using (auth_role()='admin');

create policy incidents_read on incidents for select to authenticated using (is_staff() or reporter_id = auth.uid());
create policy incidents_insert on incidents for insert to authenticated with check (reporter_id = auth.uid() and status = 'reported');
create policy incidents_update on incidents for update to authenticated using (is_ops());

create policy events_read on incident_events for select to authenticated using (is_staff());
create policy events_insert on incident_events for insert to authenticated with check (is_staff());

create policy units_read on units for select to authenticated using (is_staff());
create policy units_ops on units for all to authenticated using (is_ops()) with check (is_ops());
create policy units_self on units for update to authenticated using (responder_id = auth.uid());

create policy dispatch_read on dispatches for select to authenticated using (is_staff());
create policy dispatch_ops on dispatches for all to authenticated using (is_ops()) with check (is_ops());

create policy evac_read on evac_centers for select to anon, authenticated using (true);
create policy evac_write on evac_centers for all to authenticated
  using (auth_role() in ('admin','dispatcher','facility')) with check (auth_role() in ('admin','dispatcher','facility'));

create policy inv_read on inventory_items for select to authenticated using (is_staff());
create policy inv_write on inventory_items for all to authenticated
  using (auth_role()='admin' or agency_id = auth_agency()) with check (auth_role()='admin' or agency_id = auth_agency());

create policy invreq_read on inventory_requests for select to authenticated using (is_staff());
create policy invreq_insert on inventory_requests for insert to authenticated with check (is_staff());
create policy invreq_update on inventory_requests for update to authenticated using (is_ops());

create policy msg_read on messages for select to authenticated using (is_staff() or is_announcement);
create policy msg_insert on messages for insert to authenticated with check (is_staff() and sender_id = auth.uid());

-- public read-only feed for the no-login map (limited columns only)
create view public_incidents as
  select id, type, title, severity, lat, lng, status, priority_label, created_at
  from incidents
  where status in ('verified','assigned','en_route','on_scene') and is_simulated = false;
grant select on public_incidents to anon, authenticated;
grant select on evac_centers to anon;

-- realtime
alter publication supabase_realtime add table incidents, units, dispatches, messages, evac_centers;

-- -----------------------------------------------------------------------------
-- SOURCE: supabase/migrations/001b_grants.sql
-- -----------------------------------------------------------------------------
-- 001b_grants.sql: newer Supabase projects do not auto-grant table privileges to API roles.
-- RLS policies still decide which rows are visible; these grants only let the roles reach the tables.
grant usage on schema public to anon, authenticated;

grant select, insert, update, delete on all tables in schema public to authenticated;
grant select on evac_centers to anon;
grant select on public_incidents to anon, authenticated;
grant execute on all functions in schema public to authenticated;
grant execute on function auth_role(), auth_agency(), is_staff(), is_ops() to anon;

-- also apply to future objects created by later migrations
alter default privileges in schema public grant select, insert, update, delete on tables to authenticated;
alter default privileges in schema public grant execute on functions to authenticated;

-- -----------------------------------------------------------------------------
-- SOURCE: supabase/migrations/002_seed.sql
-- -----------------------------------------------------------------------------
-- 002_seed.sql: demo data. Run after 001_base.sql. Priority columns are computed by the trigger.

insert into agencies(name, kind) values
  ('NDRRMC','government'),
  ('Cebu City DRRMO','lgu'),
  ('Cebu City Fire Station','fire'),
  ('Vicente Sotto Memorial Medical Center','hospital'),
  ('Philippine Red Cross Cebu','relief')
on conflict (name) do nothing;

-- 12 units
insert into units(agency_id, name, capability, status, lat, lng)
select a.id, v.name, v.cap::incident_type[], 'available', v.lat, v.lng
from (values
  ('Cebu City Fire Station','Fire Truck 1','{fire}',10.3157,123.8854),
  ('Cebu City Fire Station','Fire Truck 2','{fire}',10.3236,123.9223),
  ('Cebu City Fire Station','Fire Truck 3','{fire}',10.2447,123.8494),
  ('Vicente Sotto Memorial Medical Center','Ambulance 1','{medical}',10.3000,123.8900),
  ('Vicente Sotto Memorial Medical Center','Ambulance 2','{medical}',10.3103,123.9494),
  ('Philippine Red Cross Cebu','Ambulance 3','{medical}',10.3300,123.9100),
  ('Cebu City DRRMO','Rescue Boat 1','{flood,typhoon}',10.3103,123.9494),
  ('Cebu City DRRMO','Rescue Boat 2','{flood,typhoon}',10.2500,123.8600),
  ('Philippine Red Cross Cebu','Rescue Boat 3','{flood,typhoon}',10.3236,123.9223),
  ('NDRRMC','Rescue Team Alpha','{earthquake,landslide}',10.3157,123.8854),
  ('NDRRMC','Rescue Team Bravo','{earthquake,landslide}',10.3236,123.9223),
  ('Cebu City DRRMO','Rescue Team Charlie','{earthquake,landslide,other}',10.2447,123.8494)
) as v(agency, name, cap, lat, lng)
join agencies a on a.name = v.agency;

-- 5 evacuation centers
insert into evac_centers(name, barangay, lat, lng, capacity, occupancy, status, has_medical, needs) values
  ('Cebu City Sports Center','Labangon',10.3010,123.8760,800,120,'open',true,'Blankets, water'),
  ('Mandaue City Gym','Centro',10.3236,123.9300,500,60,'open',false,'Rice packs'),
  ('Lapu-Lapu Elementary School','Pajo',10.3150,123.9500,250,40,'open',true,'Medkits'),
  ('Talisay National High School','Bulacao',10.2450,123.8500,300,10,'open',false,null),
  ('Barangay Guadalupe Covered Court','Guadalupe',10.3300,123.8890,150,20,'open',false,'Generators');

-- 15 inventory items (a few below threshold)
insert into inventory_items(agency_id, name, category, quantity, unit_label, low_threshold)
select a.id, v.name, v.cat, v.qty, v.unit, v.low
from (values
  ('Cebu City DRRMO','Bottled Water','Water',500,'bottles',100),
  ('Cebu City DRRMO','Rice Pack','Food',60,'packs',80),
  ('Cebu City DRRMO','Blanket','Shelter',200,'pcs',50),
  ('Cebu City DRRMO','Medkit','Medical',40,'kits',20),
  ('Cebu City DRRMO','Generator','Equipment',3,'units',5),
  ('Philippine Red Cross Cebu','Bottled Water','Water',1200,'bottles',200),
  ('Philippine Red Cross Cebu','Rice Pack','Food',900,'packs',150),
  ('Philippine Red Cross Cebu','Blanket','Shelter',15,'pcs',50),
  ('Philippine Red Cross Cebu','Medkit','Medical',150,'kits',30),
  ('Philippine Red Cross Cebu','Generator','Equipment',8,'units',3),
  ('NDRRMC','Bottled Water','Water',3000,'bottles',500),
  ('NDRRMC','Rice Pack','Food',2500,'packs',400),
  ('NDRRMC','Blanket','Shelter',1000,'pcs',200),
  ('NDRRMC','Medkit','Medical',8,'kits',50),
  ('NDRRMC','Generator','Equipment',25,'units',5)
) as v(agency, name, cat, qty, unit, low)
join agencies a on a.name = v.agency;

-- 20 incidents (reporter_id null)
insert into incidents(type, title, description, severity, affected_count, has_vulnerable, lat, lng, barangay, status) values
  ('flood','Flooding along Mabolo River','Water level rising fast',4,120,true,10.3190,123.9120,'Mabolo','verified'),
  ('flood','Street flooding near Colon','Knee-deep water',2,30,false,10.2950,123.9020,'Colon','reported'),
  ('fire','House fire in Guadalupe','Fire spreading to neighbours',5,40,true,10.3300,123.8890,'Guadalupe','verified'),
  ('fire','Warehouse fire in Mandaue','Large warehouse fully involved',4,15,false,10.3280,123.9350,'Centro','assigned'),
  ('earthquake','Building collapse in Labangon','Partial collapse, people trapped',5,200,true,10.3010,123.8760,'Labangon','verified'),
  ('earthquake','Cracked bridge in Talisay','Bridge unsafe',3,60,false,10.2480,123.8520,'Bulacao','reported'),
  ('landslide','Landslide at Busay','Road blocked, houses buried',5,80,true,10.3680,123.8870,'Busay','verified'),
  ('landslide','Minor slide in Talamban','Small slide near road',2,10,false,10.3500,123.9100,'Talamban','reported'),
  ('typhoon','Roof damage in Lapu-Lapu','Strong winds tore off roofs',3,90,false,10.3103,123.9494,'Pajo','verified'),
  ('typhoon','Fallen trees in Mandaue','Trees blocking main road',2,20,false,10.3236,123.9223,'Subangdaku','reported'),
  ('medical','Heat stroke at evac site','Several elderly affected',3,12,true,10.3150,123.9500,'Pajo','verified'),
  ('medical','Injured motorist','Accident on highway',3,2,false,10.3000,123.8900,'Capitol Site','assigned'),
  ('medical','Pregnant woman needs transport','Labor started, roads flooded',4,1,true,10.2900,123.8800,'Pasil','reported'),
  ('flood','Flash flood in Talisay','Several homes submerged',4,150,true,10.2440,123.8490,'Bulacao','verified'),
  ('fire','Electrical fire in Lahug','Contained but smoldering',2,5,false,10.3330,123.9000,'Lahug','resolved'),
  ('other','Power outage in district','No electricity for 6 hours',1,300,false,10.3100,123.9000,'Banilad','reported'),
  ('flood','Creek overflow in Mandaue','Residents asking for boats',5,250,true,10.3400,123.9400,'Tabok','verified'),
  ('landslide','Rockfall near quarry','Debris on road',3,25,false,10.3600,123.8700,'Busay','reported'),
  ('earthquake','Aftershock damage in Cebu','Walls cracked in school',2,45,false,10.3200,123.8800,'Sambag','rejected'),
  ('medical','Dengue outbreak report','Cluster of cases',3,35,true,10.2700,123.8600,'Inayawan','verified');

-- Demo user promotion. Create the 5 users in Authentication > Users first, then run again (safe to repeat).
update profiles set role='admin' where id=(select id from auth.users where email='admin@demo.ph');
update profiles set role='dispatcher', agency_id=(select id from agencies where name='Cebu City DRRMO') where id=(select id from auth.users where email='dispatch@demo.ph');
update profiles set role='responder', agency_id=(select id from agencies where name='Cebu City Fire Station') where id=(select id from auth.users where email='responder@demo.ph');
update profiles set role='facility', agency_id=(select id from agencies where name='Cebu City DRRMO') where id=(select id from auth.users where email='facility@demo.ph');
update units set responder_id=(select id from auth.users where email='responder@demo.ph') where name='Fire Truck 1' and exists (select 1 from profiles where id=(select id from auth.users where email='responder@demo.ph'));

-- -----------------------------------------------------------------------------
-- SOURCE: supabase/migrations/003_incidents.sql
-- -----------------------------------------------------------------------------
-- 003_incidents.sql (F2)
create or replace function set_incident_status(p_incident uuid, p_status incident_status, p_note text default null)
returns void language plpgsql security definer set search_path=public as $$
begin
  if not is_ops() then raise exception 'not allowed'; end if;
  update incidents set status = p_status where id = p_incident;
  insert into incident_events(incident_id, actor_id, event, note)
  values (p_incident, auth.uid(), 'status_'||p_status::text, p_note);
end $$;

create or replace function log_incident_created() returns trigger language plpgsql security definer set search_path=public as $$
begin
  insert into incident_events(incident_id, actor_id, event, note) values (new.id, new.reporter_id, 'reported', new.title);
  return new;
end $$;
create trigger trg_incident_created after insert on incidents for each row execute function log_incident_created();

create view incident_stats with (security_invoker = true) as
  select priority_label, status, count(*)::int as total
  from incidents where status not in ('resolved','rejected') group by 1,2;
grant select on incident_stats to authenticated;

-- -----------------------------------------------------------------------------
-- SOURCE: supabase/migrations/004_dispatch.sql
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- SOURCE: supabase/migrations/004b_security_hardening.sql
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- SOURCE: supabase/migrations/005_hardening.sql
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- SOURCE: supabase/migrations/006_evac_centers.sql
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- SOURCE: supabase/migrations/007_inventory_comms.sql
-- -----------------------------------------------------------------------------
-- 007_inventory_comms.sql (F6 & F7): atomic stock adjustments, inter-agency transfer
-- approval RPC with FOR UPDATE locks, integrity constraints, and messaging indexes.
-- Run after 006_evac_centers.sql. Safe to re-run.

do $$
begin
  alter table inventory_items add constraint inv_qty_nonneg check (quantity >= 0);
exception when duplicate_object then null;
end $$;

do $$
begin
  alter table inventory_requests add constraint invreq_qty_pos check (qty > 0);
exception when duplicate_object then null;
end $$;

create index if not exists idx_messages_incident_created on messages(incident_id, created_at);
create index if not exists idx_messages_announcement_created on messages(is_announcement, created_at desc);
create index if not exists idx_inv_items_agency on inventory_items(agency_id);

create or replace function adjust_inventory(p_item uuid, p_delta int)
returns inventory_items
language plpgsql security definer set search_path=public as $$
declare
  it inventory_items%rowtype;
  new_qty int;
begin
  select * into it from inventory_items where id = p_item for update;
  if not found then raise exception 'inventory item not found'; end if;

  if not (auth_role() = 'admin' or (auth_role() in ('dispatcher','facility') and it.agency_id = auth_agency())) then
    raise exception 'not allowed';
  end if;

  new_qty := it.quantity + p_delta;
  if new_qty < 0 then
    raise exception 'insufficient stock (available: %)', it.quantity;
  end if;

  update inventory_items
  set quantity = new_qty, updated_at = now()
  where id = p_item
  returning * into it;

  return it;
end $$;
grant execute on function adjust_inventory(uuid, int) to authenticated;

create or replace function resolve_inventory_request(p_request uuid, p_decision text)
returns inventory_requests
language plpgsql security definer set search_path=public as $$
declare
  req inventory_requests%rowtype;
  src inventory_items%rowtype;
  dst inventory_items%rowtype;
begin
  if not is_ops() then raise exception 'not allowed'; end if;
  if p_decision not in ('approved','rejected') then
    raise exception 'invalid decision: %', p_decision;
  end if;

  select * into req from inventory_requests where id = p_request for update;
  if not found then raise exception 'request not found'; end if;
  if req.status <> 'pending' then
    raise exception 'request already %', req.status;
  end if;

  if p_decision = 'approved' then
    select * into src from inventory_items
      where agency_id = req.from_agency_id and lower(name) = lower(req.item_name)
      for update;
    if not found then raise exception 'source agency does not stock %', req.item_name; end if;
    if src.quantity < req.qty then
      raise exception 'insufficient stock at source (available: %)', src.quantity;
    end if;

    update inventory_items set quantity = quantity - req.qty, updated_at = now() where id = src.id;

    select * into dst from inventory_items
      where agency_id = req.to_agency_id and lower(name) = lower(req.item_name)
      for update;
    if found then
      update inventory_items set quantity = quantity + req.qty, updated_at = now() where id = dst.id;
    else
      insert into inventory_items(agency_id, name, category, quantity, unit_label, low_threshold)
      values (req.to_agency_id, src.name, src.category, req.qty, src.unit_label, src.low_threshold);
    end if;
  end if;

  update inventory_requests set status = p_decision where id = p_request returning * into req;
  return req;
end $$;
grant execute on function resolve_inventory_request(uuid, text) to authenticated;

-- -----------------------------------------------------------------------------
-- SOURCE: supabase/migrations/008_intelligence_sim.sql
-- -----------------------------------------------------------------------------
-- 008_intelligence_sim.sql (F8–F11):
--   F8: Auto-escalation for untouched critical/high incidents
--   F9: PostGIS corroboration heuristic (auto-bumps verification_score on nearby reports)
--   F10: Barangay & hazard hotspot analytics RPC
--   F11: Disaster simulation mode (spawn/clear up to 500 is_simulated=true incidents)
-- Run after 007_inventory_comms.sql. Safe to re-run.

-- F8: Auto-escalate stale critical/high incidents untouched for > p_minutes
create or replace function escalate_stale_critical(p_minutes int default 15)
returns int
language plpgsql security definer set search_path=public as $$
declare
  rec record;
  escalated_count int := 0;
begin
  if not is_ops() then raise exception 'not allowed'; end if;
  if p_minutes < 0 then raise exception 'p_minutes must be non-negative'; end if;

  for rec in
    select i.id
    from incidents i
    where i.status in ('reported','verified')
      and i.priority_label in ('critical','high')
      and i.created_at <= now() - make_interval(mins => p_minutes)
      and not exists (
        select 1 from incident_events e
        where e.incident_id = i.id and e.event = 'auto_escalated'
      )
    for update skip locked
  loop
    update incidents
    set priority_score = least(priority_score + 10, 120),
        priority_label = 'critical',
        updated_at = now()
    where id = rec.id;

    insert into incident_events(incident_id, actor_id, event, note)
    values (rec.id, auth.uid(), 'auto_escalated', format('Untouched for >%s min; priority boosted +10', p_minutes));

    escalated_count := escalated_count + 1;
  end loop;

  return escalated_count;
end $$;
grant execute on function escalate_stale_critical(int) to authenticated;

-- F9: Corroboration / trust heuristic via PostGIS ST_DWithin (500m, 60 min, same type, different reporter)
create or replace function corroborate_nearby_reports()
returns trigger
language plpgsql security definer set search_path=public as $$
declare
  nearby_count int;
begin
  if new.is_simulated then return new; end if;

  select count(*) into nearby_count
  from incidents i
  where i.id <> new.id
    and i.is_simulated = false
    and i.type = new.type
    and i.status not in ('resolved','rejected')
    and i.created_at >= now() - interval '60 minutes'
    and (i.reporter_id is distinct from new.reporter_id)
    and st_dwithin(i.geom, new.geom, 500);

  if nearby_count > 0 then
    update incidents
    set verification_score = least(verification_score + 1, 5)
    where id = new.id
       or (id <> new.id
           and is_simulated = false
           and type = new.type
           and status not in ('resolved','rejected')
           and created_at >= now() - interval '60 minutes'
           and (reporter_id is distinct from new.reporter_id)
           and st_dwithin(geom, new.geom, 500));
  end if;

  return new;
end $$;

drop trigger if exists trg_corroborate_nearby on incidents;
create trigger trg_corroborate_nearby
  after insert on incidents
  for each row execute function corroborate_nearby_reports();

-- F10: Hotspot analytics by barangay + hazard type
create or replace function get_hotspots(p_limit int default 15)
returns table(
  barangay text,
  hazard_type incident_type,
  incident_count int,
  critical_count int,
  avg_severity numeric,
  total_affected bigint,
  center_lat double precision,
  center_lng double precision
)
language plpgsql stable set search_path=public as $$
begin
  if not is_staff() then raise exception 'not allowed'; end if;
  return query
    select
      coalesce(nullif(trim(i.barangay), ''), 'Unspecified') as barangay,
      i.type as hazard_type,
      count(*)::int as incident_count,
      count(*) filter (where i.priority_label = 'critical')::int as critical_count,
      round(avg(i.severity)::numeric, 1) as avg_severity,
      coalesce(sum(i.affected_count), 0)::bigint as total_affected,
      avg(i.lat) as center_lat,
      avg(i.lng) as center_lng
    from incidents i
    where i.status not in ('resolved','rejected')
    group by 1, 2
    order by critical_count desc, incident_count desc, avg_severity desc
    limit p_limit;
end $$;
grant execute on function get_hotspots(int) to authenticated;

-- F11: Disaster simulation mode (is_simulated=true so public_incidents stays clean)
create or replace function run_simulation(p_count int default 200)
returns int
language plpgsql security definer set search_path=public as $$
declare
  types incident_type[] := array['flood','typhoon','fire','landslide','earthquake','medical'];
  barangays text[] := array['Mabolo','Labangon','Guadalupe','Busay','Colon','Centro','Pajo','Bulacao','Lahug','Talamban','Banilad','Inayawan'];
  i int;
  t incident_type;
  b text;
  sev int;
  aff int;
  vuln boolean;
  lat_val double precision;
  lng_val double precision;
begin
  if not is_ops() then raise exception 'not allowed'; end if;
  if p_count < 1 or p_count > 500 then
    raise exception 'simulation count must be between 1 and 500';
  end if;

  for i in 1..p_count loop
    t := types[1 + floor(random() * array_length(types, 1))::int];
    b := barangays[1 + floor(random() * array_length(barangays, 1))::int];
    sev := 1 + floor(random() * 5)::int;
    aff := floor(random() * 200)::int;
    vuln := random() < 0.35;
    lat_val := 10.24 + random() * 0.14;
    lng_val := 123.84 + random() * 0.12;

    insert into incidents(reporter_id, type, title, description, severity, affected_count, has_vulnerable, lat, lng, barangay, status, is_simulated)
    values (
      auth.uid(),
      t,
      format('[SIM] %s in %s #%s', initcap(t::text), b, i),
      'Simulated stress-test incident (hidden from public advisory feed).',
      sev, aff, vuln, lat_val, lng_val, b,
      case when random() < 0.6 then 'verified'::incident_status else 'reported'::incident_status end,
      true
    );
  end loop;

  return p_count;
end $$;
grant execute on function run_simulation(int) to authenticated;

create or replace function clear_simulation()
returns int
language plpgsql security definer set search_path=public as $$
declare
  deleted_count int;
begin
  if not is_ops() then raise exception 'not allowed'; end if;
  delete from incidents where is_simulated = true;
  get diagnostics deleted_count = row_count;
  return deleted_count;
end $$;
grant execute on function clear_simulation() to authenticated;

-- -----------------------------------------------------------------------------
-- SOURCE: supabase/migrations/009_staff_onboarding.sql
-- -----------------------------------------------------------------------------
-- 009_staff_onboarding.sql: Secure worker (Responder/Dispatcher/Facility) signup & Admin approval workflow.
-- Workers request a staff role on /register; PostgreSQL always creates them as 'citizen' with
-- approval_status = 'pending' until an Admin approves or rejects via review_staff_request().

-- 1. Extend profiles with staff onboarding request columns
alter table profiles
  add column if not exists requested_role user_role,
  add column if not exists requested_agency_id uuid references agencies(id),
  add column if not exists request_note text,
  add column if not exists approval_status text not null default 'none'
    check (approval_status in ('none', 'pending', 'approved', 'rejected'));

-- 2. Allow unauthenticated /register page to populate the Agencies dropdown
drop policy if exists agencies_public_read on agencies;
create policy agencies_public_read on agencies for select to anon using (true);
grant select on agencies to anon;

-- 3. Update handle_new_user() trigger: ALWAYS assign role='citizen', record safe staff requests
create or replace function handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  req_role_text text;
  req_role user_role := null;
  req_agency_text text;
  req_agency uuid := null;
  req_note text;
  app_status text := 'none';
begin
  req_role_text := nullif(trim(coalesce(new.raw_user_meta_data->>'requested_role', '')), '');
  -- Only responder, dispatcher, and facility can be self-requested (never admin)
  if req_role_text in ('responder', 'dispatcher', 'facility') then
    req_role := req_role_text::user_role;
    app_status := 'pending';
  end if;

  req_agency_text := nullif(trim(coalesce(new.raw_user_meta_data->>'requested_agency_id', '')), '');
  if req_agency_text is not null and req_agency_text ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    select id into req_agency from agencies where id = req_agency_text::uuid;
  end if;

  req_note := nullif(left(trim(coalesce(new.raw_user_meta_data->>'request_note', '')), 200), '');

  insert into profiles(id, full_name, role, requested_role, requested_agency_id, request_note, approval_status)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name', ''),
    'citizen',
    req_role,
    req_agency,
    req_note,
    app_status
  );
  return new;
end $$;

-- 4. Admin-only RPC to approve or reject pending staff role requests
create or replace function review_staff_request(
  p_user uuid,
  p_decision text,
  p_role user_role default null,
  p_agency uuid default null
) returns void
language plpgsql security definer set search_path = public as $$
declare
  prof profiles;
  target_role user_role;
  target_agency uuid;
begin
  if auth_role() <> 'admin' then
    raise exception 'not allowed';
  end if;

  if p_decision not in ('approved', 'rejected') then
    raise exception 'decision must be approved or rejected';
  end if;

  select * into prof from profiles where id = p_user for update;
  if not found then
    raise exception 'profile not found';
  end if;

  if p_decision = 'approved' then
    target_role := coalesce(p_role, prof.requested_role, prof.role);
    target_agency := coalesce(p_agency, prof.requested_agency_id, prof.agency_id);

    update profiles
    set role = target_role,
        agency_id = target_agency,
        approval_status = 'approved',
        requested_role = null,
        requested_agency_id = null
    where id = p_user;
  else
    update profiles
    set approval_status = 'rejected',
        requested_role = null,
        requested_agency_id = null
    where id = p_user;
  end if;
end $$;

grant execute on function review_staff_request(uuid, text, user_role, uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- SOURCE: supabase/migrations/010_public_feed_cleanup.sql
-- -----------------------------------------------------------------------------
-- Keep test/demo rows off the public map, and keep only genuinely active incidents.
create or replace view public_incidents as
  select id, type, title, severity, lat, lng, status, priority_label, created_at
  from incidents
  where status in ('verified','assigned','en_route','on_scene')
    and is_simulated = false
    and title !~* '^\s*\[test\]';
grant select on public_incidents to anon, authenticated;
