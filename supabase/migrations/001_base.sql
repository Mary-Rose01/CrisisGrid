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