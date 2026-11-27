# Disaster Response Platform: Build Plan

Capstone build plan · Blazor WebAssembly + Supabase · solo · \~10 hours total · ordered from most needed to nice-to-have

## 0. How to use this document

1. **One feature = one IDE session.** Open the feature section, paste its **Agent Prompt** into your IDE agent, run it, tick the **Done checklist**, commit, move on.
2. **Never start feature N+1 until N's checklist passes.** One finished feature beats two half-finished ones.
3. **Features are ordered by priority.** If you run out of time or tokens after F4, you still have a defensible demo.
4. **Each feature owns its SQL file** (`supabase/migrations/00X_*.sql`). Run it in the Supabase SQL editor, then commit it.
5. File legend used in prompts: **(NEW)** create the file, **(REPLACE)** overwrite the whole file, **(EDIT)** small targeted change.
6. Paste this "Rules" block at the start of every agent session:

```
RULES: Blazor WebAssembly (.NET 8) + supabase-csharp + Tailwind v4. Never use the service_role key in client code. No business logic in components: logic lives in Postgres functions/triggers, security lives in RLS. Keep files small. Return code only, no long explanations. List every file you create or replace.
```

## 1. Scope and priorities

Your real budget is \~10 hours. Must-haves take \~7h; Should-haves fill the rest. Nice-to-haves only if you are ahead.

| # | Feature | Tier | Budget | Depends on |
| --- | --- | --- | --- | --- |
| F0 | Foundation: Supabase project, schema, seed, Blazor shell | Must | 1.5h | none |
| F1 | Auth and role-based access control | Must | 1h | F0 |
| F2 | Incident reporting, classification and prioritization | Must | 1.5h | F1 |
| F3 | Live GIS map (real-time) | Must | 1.5h | F2 |
| F4 | Emergency resource dispatch (suggest, then confirm) | Must | 1.5h | F3 |
| F5 | Evacuation center and population management | Should | 1h | F1 |
| F6 | Multi-agency inventory | Should | 0.75h | F1 |
| F7 | Real-time communication hub | Should | 0.75h | F2 |
| F8 | Workflow automation (lite): timeline and auto-notifications | Nice | 0.5h | F4 |
| F9 | Report verification and fraud detection (lite) | Nice | 0.5h | F2 |
| F10 | Analytics and decision support (lite) | Nice | 0.75h | F2 |
| F11 | Disaster simulation mode (lite) | Nice | 0.5h | F2 |
| F12 | React citizen PWA and offline sync | Stretch | outside budget | F2 |

**Mapping to your original 12 features:**

| Original feature | Where it lives |
| --- | --- |
| Real-Time Monitoring and GIS Map | F3 |
| Incident Classification and Prioritization | F2 |
| Intelligent Resource Dispatch | F4 |
| Distributed DB and Offline Sync | Supabase (F0) plus F12 stretch. Defense wording: "cloud Postgres with realtime sync and an offline-first client in phase 2" |
| Multi-Agency Inventory | F6 |
| Evacuation Center Management | F5 |
| Auth and RBAC | F1 |
| Communication Hub | F7 |
| Predictive Analytics | F10 (rule-based, no ML) |
| Workflow Automation | F4 transitions plus F8 |
| Fraud Detection and Verification | F9 (heuristics) |
| Simulation and Stress Testing | F11 |

## 2. Architecture rules

**Repo layout**

```
disaster-platform/
├── supabase/
│   └── migrations/            <- one SQL file per feature
└── command-center/            <- Blazor WASM app
    ├── Models/                <- C# classes matching tables
    ├── Services/              <- SupabaseService, AuthStateProvider, one service per feature
    ├── Pages/                 <- routable pages
    ├── Shared/                <- MainLayout, NavMenu, RoleGuard
    └── wwwroot/
        ├── appsettings.json   <- Supabase URL + anon key (anon key is public by design)
        ├── css/app.css        <- Tailwind v4 output
        └── js/map.js          <- Leaflet interop
```

**Non-negotiable rules**

- **Schema is in SQL files**, not clicked together in the dashboard.
- **Logic in the database:** priority score (trigger), dispatch ranking and status changes (functions). Blazor only calls them.
- **Security in RLS:** hiding a button is cosmetic; the policy is the real lock.
- **Geo simplification:** tables store `lat` and `lng` as plain doubles plus a generated PostGIS `geom` column. C# never touches geometry types.
- **Map:** Leaflet (CDN) + OpenStreetMap tiles through JS interop. No API key.
- **Realtime:** supabase-csharp realtime subscriptions on `incidents`, `units`, `dispatches`, `messages`. Their `.On(...)` API differs between package versions, so tell the agent to follow the installed version's docs. **Fallback if realtime misbehaves:** poll every 5 seconds with a timer. The demo looks identical.
- **Session persistence in WASM:** implement `ISupabaseSessionHandler` backed by browser localStorage (via JS interop) and pass it in `SupabaseOptions` with `AutoRefreshToken = true`.

## 3. Setup checklist (do this yourself, \~30 min)

- [ ] Create a free Supabase project. Save the **Project URL** and **anon key**.
- [ ] Dashboard, Database, Extensions: enable **postgis**.
- [ ] Authentication, Providers: email enabled. For the demo turn **"Confirm email" OFF**.
- [ ] `dotnet new blazorwasm -n command-center` inside the repo, then `dotnet add package Supabase`.
- [ ] Add Tailwind v4 the same way you did in your previous Blazor projects (standalone CLI, output to `wwwroot/css/app.css`).
- [ ] Add Leaflet CSS and JS (CDN) to `wwwroot/index.html`.
- [ ] `git init`, first commit.

## 4. Base schema: `supabase/migrations/001_base.sql`

Run the whole file once in the Supabase SQL editor.

```sql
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
```

## 5. Role and access matrix

| Capability | Citizen | Responder | Facility | Dispatcher | Admin |
| --- | --- | --- | --- | --- | --- |
| Public map (no login) | yes | yes | yes | yes | yes |
| Report an incident | yes | yes | yes | yes | yes |
| See own reports | yes | yes | yes | yes | yes |
| See all incidents | no | yes | yes | yes | yes |
| Verify / reject / edit incidents | no | no | no | yes | yes |
| Confirm dispatch | no | no | no | yes | yes |
| Update own dispatch status and unit location | no | yes | no | yes | yes |
| Manage evacuation centers | no | no | yes | yes | yes |
| Inventory: edit own agency | no | no | yes | yes | all agencies |
| Read announcements | yes | yes | yes | yes | yes |
| Post messages / announcements | no | yes (messages) | yes (messages) | yes | yes |
| Manage users and roles | no | no | no | no | yes |

**Demo accounts** (create in Dashboard, Authentication, Users; then promote via SQL): `admin@demo.ph`, `dispatch@demo.ph`, `responder@demo.ph`, `facility@demo.ph`, `citizen@demo.ph`.

## F0. Foundation (Must, 1.5h)

**Goal:** a running Blazor shell that talks to Supabase, with demo data loaded.

**Backend**

- `001_base.sql` is already run (section 4).
- `002_seed.sql` (NEW): agencies, units, evac centers, inventory, sample incidents.
- Demo users: create the 5 accounts in the dashboard, then promote them:

```sql
update profiles set role='admin' where id=(select id from auth.users where email='admin@demo.ph');
update profiles set role='dispatcher', agency_id=(select id from agencies where name='Cebu City DRRMO') where id=(select id from auth.users where email='dispatch@demo.ph');
update profiles set role='responder', agency_id=(select id from agencies where name='Cebu City Fire Station') where id=(select id from auth.users where email='responder@demo.ph');
update profiles set role='facility', agency_id=(select id from agencies where name='Cebu City DRRMO') where id=(select id from auth.users where email='facility@demo.ph');
```

**Seed spec (tell the agent):**

- Agencies: NDRRMC (government), Cebu City DRRMO (lgu), Cebu City Fire Station (fire), Vicente Sotto Memorial Medical Center (hospital), Philippine Red Cross Cebu (relief).
- 12 units spread over Cebu City (10.3157, 123.8854), Mandaue (10.3236, 123.9223), Lapu-Lapu (10.3103, 123.9494), Talisay (10.2447, 123.8494). Mix capabilities (fire trucks: fire; ambulances: medical; rescue boats: flood, typhoon; rescue teams: earthquake, landslide). Link `responder@demo.ph` to one fire unit via `responder_id`.
- 5 evacuation centers (schools and gyms), capacities 150 to 800.
- 15 inventory items across 3 agencies (water, rice packs, blankets, medkits, generators), a few below threshold.
- 20 incidents (reporter\_id null) around the same coordinates, mixed types, severities and statuses. Do not set priority columns; the trigger computes them.

**Pages:** `/` (redirect), `/dev/health` (temporary page that lists agencies to prove the connection).

**Agent prompt**

```
Create the Blazor WASM foundation in command-center/.
1. (NEW) wwwroot/appsettings.json with SupabaseUrl and SupabaseAnonKey placeholders.
2. (NEW) Services/SupabaseService.cs: singleton wrapping Supabase.Client, initialized once with AutoRefreshToken=true. Register in Program.cs (EDIT).
3. (NEW) Models/ one class per table in 001_base.sql using [Table], [PrimaryKey], [Column] attributes: Agency, Profile, Incident, IncidentEvent, Unit, Dispatch, EvacCenter, InventoryItem, InventoryRequest, Message. Enums as C# enums with string conversion. Do not map the generated geom column.
4. (REPLACE) Shared/MainLayout.razor: dark sidebar + top bar, Tailwind v4 classes, placeholder nav (Dashboard, Map, Incidents, Dispatch, Evacuation, Inventory, Comms, Admin).
5. (NEW) Pages/DevHealth.razor at /dev/health listing agencies.
6. (NEW) wwwroot/js/map.js empty module with exported initMap(elementId, lat, lng, zoom).
Code only, list files created/replaced.
```

**Done checklist**

- [ ] `dotnet run` opens the shell with sidebar.
- [ ] Supabase client initializes (agencies are readable only by logged-in users, so the `/dev/health` list fully works after F1; until then verify the seed in the Table Editor).
- [ ] Seed rows visible in the Supabase Table Editor, and `priority_label` is filled on incidents.
- [ ] Commit: `feat: foundation`.

## F1. Authentication and RBAC (Must, 1h)

**Goal:** people log in, land on the right place for their role, and the app and database both enforce access.

**Pages**

| Route | What it shows | Access |
| --- | --- | --- |
| `/login` | Email and password, error message, link to register | public |
| `/register` | Full name, email, password. Creates a citizen account | public |
| `/unauthorized` | "You don't have access" with a back button | any |
| `/admin/users` | Table of profiles: name, role dropdown, agency dropdown, save button | admin only |

**Post-login redirect by role:** citizen to `/report`, responder to `/my-assignments`, facility to `/evac`, dispatcher and admin to `/dashboard`. (Routes that do not exist yet can point to `/dashboard` until their feature is built.)

**Backend notes**

- Supabase email/password auth. The `handle_new_user` trigger already creates the profile.
- After sign-in, load the profile row and keep role and agency in an `AuthenticationStateProvider`.
- `<RoleGuard Roles="admin,dispatcher">` wraps pages and menu items. It is UX only; RLS is the actual lock.
- Role changes only happen on `/admin/users` (the `profiles_admin_update` policy blocks everyone else, so a user cannot promote themselves).
- Never ship the service\_role key.

**Agent prompt**

```
Implement auth and RBAC in command-center/.
1. (NEW) Services/LocalStorageSessionHandler.cs implementing ISupabaseSessionHandler using IJSRuntime localStorage.
2. (EDIT) Services/SupabaseService.cs: pass the session handler in SupabaseOptions.
3. (NEW) Services/AuthService.cs: SignIn, SignUp(fullName), SignOut, CurrentProfile (loads profiles row), event OnAuthChanged.
4. (NEW) Services/SupabaseAuthStateProvider.cs : AuthenticationStateProvider exposing claims role and agency_id. Register with AddAuthorizationCore + CascadingAuthenticationState.
5. (NEW) Shared/RoleGuard.razor (parameter Roles, comma separated; ChildContent; NotAuthorized redirects to /unauthorized).
6. (NEW) Pages/Login.razor, Register.razor, Unauthorized.razor, Admin/Users.razor (role + agency dropdowns, Save updates the profiles row).
7. (REPLACE) the nav inside Shared/MainLayout.razor: show items only for allowed roles; add Logout.
8. (EDIT) App.razor: unauthenticated users on protected routes go to /login.
Redirect after login by role: citizen -> /report, responder -> /my-assignments, facility -> /evac, dispatcher/admin -> /dashboard.
Code only, list files.
```

**Done checklist**

- [ ] All 5 demo accounts can log in and land on the expected route.
- [ ] Refresh keeps the session.
- [ ] `citizen@demo.ph` typing `/admin/users` is sent to `/unauthorized`.
- [ ] Admin changes a user's role and the change persists.
- [ ] A citizen querying incidents only gets their own rows (RLS check).
- [ ] Commit: `feat: auth and rbac`.

## F2. Incident reporting, classification and prioritization (Must, 1.5h)

**Goal:** anyone signed in can report; staff see a prioritized queue and can verify or reject.

**Backend: `supabase/migrations/002_incidents.sql`**

```sql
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
```

The priority score is already computed by the `compute_priority` trigger (severity, affected people, vulnerable groups, hazard type, verification score). Labels: critical (80+), high (60+), medium (40+), low.

**Pages**

| Route | What it shows | Access |
| --- | --- | --- |
| `/report` | Form: type, title, description, severity slider 1 to 5 with labels, people affected, "vulnerable people present" checkbox, barangay, location picker (click a small Leaflet map or "Use my location"). After submit: shows the computed priority label and a success message | any signed-in user |
| `/my-reports` | The user's own reports with status badges, newest first | any signed-in user |
| `/incidents` | Queue table sorted by priority score desc. Columns: priority badge, type, title, barangay, affected, status, age. Filters: type, status, priority. Realtime refresh. Row click opens detail | staff |
| `/incidents/{id}` | Full details, priority score with factor chips (severity, affected, vulnerable, type), status timeline from `incident_events`, buttons Verify / Reject / Mark resolved (ops only), reserved panel "Dispatch" (filled in F4) | staff |
| `/dashboard` | KPI cards: critical, high, medium, low counts, open incidents, plus Top 5 critical list. Counts come from `incident_stats` | dispatcher, admin |

**Access rules:** insert allowed only with `reporter_id = auth.uid()` and status `reported` (RLS). Citizens cannot change status. Status changes go only through `set_incident_status`.

**Agent prompt**

```
Implement F2 in command-center/. I have already run supabase/migrations/002_incidents.sql.
1. (NEW) Services/IncidentService.cs: CreateAsync, GetMineAsync, GetQueueAsync(filters), GetByIdAsync, GetEventsAsync, SetStatusAsync (rpc set_incident_status), GetStatsAsync (reads view incident_stats). Subscribe to realtime on incidents (or poll every 5s if realtime fails) and raise OnChanged.
2. (NEW) Models/IncidentStat.cs for the view.
3. (NEW) Pages/Report.razor with a LocationPicker component (Shared/LocationPicker.razor + extend wwwroot/js/map.js with initPicker(elementId, dotNetRef) returning lat/lng on click, plus a Use my location button via navigator.geolocation).
4. (NEW) Pages/MyReports.razor, Pages/Incidents.razor, Pages/IncidentDetail.razor, Pages/Dashboard.razor.
5. (NEW) Shared/PriorityBadge.razor (critical red, high orange, medium yellow, low blue) and Shared/StatusBadge.razor.
6. Protect with RoleGuard per the access table. /report must work for any signed-in user.
Code only, list files created/replaced.
```

**Done checklist**

- [ ] Citizen submits a report and sees its priority label.
- [ ] A severity 5, 200 affected, vulnerable earthquake report scores `critical`; a severity 1 report scores `low`.
- [ ] `/incidents` is sorted by priority and filters work.
- [ ] Dispatcher verifies a report and the timeline shows the event.
- [ ] Citizen cannot open `/incidents`.
- [ ] Commit: `feat: incidents and prioritization`.

## F3. Live GIS map (Must, 1.5h)

**Goal:** one screen that shows the whole situation, updating live.

**Backend:** no new SQL. Reads `incidents`, `units`, `evac_centers` (staff map) and `public_incidents` plus `evac_centers` (public map). Realtime is already enabled for these tables.

**Pages**

| Route | What it shows | Access |
| --- | --- | --- |
| `/map` | Full-screen Leaflet map centered on Cebu. Layer toggles: Incidents, Units, Evac centers. Incident markers colored by priority and sized by severity; unit markers by status; evac centers green with occupancy in the popup. Filter chips by type and status. Legend. Right panel: live list of the top 10 open incidents by priority, click to fly to the marker. Popup: title, type, priority, status, link "Open details". A new critical incident triggers a toast and marker pulse | staff |
| `/public-map` | Same map, only `public_incidents` (verified and active, no reporter data) and evac centers. No login. Banner: "Public advisory view" | public |

**Agent prompt**

```
Implement F3 in command-center/.
1. (REPLACE) wwwroot/js/map.js as an ES module exposing: initMap(elementId, lat, lng, zoom, dotNetRef), setIncidents(json), setUnits(json), setEvacCenters(json), setLayerVisible(layerName, bool), flyTo(lat, lng), pulseMarker(id). Use L.layerGroup per layer, L.circleMarker for incidents (color by priority_label, radius by severity), divIcon for units and evac. Marker click calls dotNetRef.invokeMethodAsync('OnMarkerClicked', kind, id). Keep initPicker from F2.
2. (NEW) Services/MapService.cs: loads incidents, units, evac centers, pushes JSON to JS, subscribes to realtime (or 5s polling fallback) on incidents/units/evac_centers and refreshes only the changed layer.
3. (NEW) Pages/Map.razor (staff) and Pages/PublicMap.razor (@attribute [AllowAnonymous], reads view public_incidents and evac_centers).
4. (NEW) Shared/MapLegend.razor and Shared/IncidentSidePanel.razor.
Realtime toast when a new incident with priority_label = 'critical' arrives.
Code only, list files.
```

**Done checklist**

- [ ] Map loads with seeded incidents colored by priority.
- [ ] With the map open in one window, submit a report in another; the marker appears within \~5 seconds without refresh.
- [ ] Layer toggles and type filters work.
- [ ] `/public-map` works logged out and shows no unverified incidents.
- [ ] Commit: `feat: live map`.

## F4. Emergency resource dispatch (Must, 1.5h)

**Goal:** the dispatcher gets ranked unit suggestions, confirms one, and the responder moves it through the workflow to resolution.

**Backend: `supabase/migrations/003_dispatch.sql`**

```sql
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
```

**Ranking logic (explain this in your defense):** capability match first, then nearest by true geographic distance (PostGIS). A human confirms; nothing auto-dispatches.

**Pages**

| Route | What it shows | Access |
| --- | --- | --- |
| `/incidents/{id}` (Dispatch panel) | "Suggest units" button, then a ranked table: unit, agency, distance (km), capability match badge, Assign button. Below: active dispatches with status chips | dispatcher, admin |
| `/units` | Unit list with agency, status, capability tags. Add or edit unit (name, agency, capabilities, lat/lng, linked responder). Filter by status | dispatcher, admin |
| `/my-assignments` | The responder's unit and current dispatch: incident summary, mini map, big buttons En route, On scene, Completed. "Update my location" uses browser geolocation to update the unit row | responder |
| `/map` (extend F3) | Dashed line between each dispatched unit and its incident | staff |

**Agent prompt**

```
Implement F4 in command-center/. I have already run supabase/migrations/003_dispatch.sql.
1. (NEW) Models/UnitSuggestion.cs (unit_id, unit_name, agency_name, distance_km, capability_match).
2. (NEW) Services/DispatchService.cs: SuggestAsync(incidentId) via rpc suggest_units, ConfirmAsync via rpc confirm_dispatch, AdvanceAsync via rpc advance_dispatch, GetForIncidentAsync, GetMyDispatchAsync (through units.responder_id = current user), UpdateMyLocationAsync. Realtime on dispatches and units.
3. (NEW) Shared/DispatchPanel.razor and (EDIT) Pages/IncidentDetail.razor to host it (ops roles only).
4. (NEW) Pages/Units.razor (CRUD, ops only) and Pages/MyAssignments.razor (responder).
5. (EDIT) wwwroot/js/map.js and Services/MapService.cs: add setDispatchLines(json) drawing dashed polylines from unit to incident.
Code only, list files.
```

**Done checklist (this is your main demo path)**

- [ ] Citizen reports; dispatcher verifies; Suggest units returns ranked rows with capability match on top.
- [ ] Assign marks the unit `dispatched` and the incident `assigned`.
- [ ] Responder (linked unit) sees the assignment and presses En route, On scene, Completed.
- [ ] Incident becomes `resolved` and the unit returns to `available`.
- [ ] A second dispatcher tab updates live; the map shows the line, then removes it.
- [ ] Responder cannot call `confirm_dispatch` (error); citizen sees nothing.
- [ ] Commit: `feat: dispatch`.

**Checkpoint:** if you stop here, you have F0 to F4 and a complete, defensible demo (report, prioritize, map, dispatch, resolve).

## F5. Evacuation centers and population management (Should, 1h)

**Goal:** track capacity, register evacuees, and point incidents to the nearest open center.

**Backend: `supabase/migrations/004_evac.sql`**

```sql
create table evacuees (
  id uuid primary key default gen_random_uuid(),
  center_id uuid not null references evac_centers(id) on delete cascade,
  full_name text not null,
  age int,
  is_vulnerable boolean not null default false,
  needs text,
  checked_in_at timestamptz default now(),
  checked_out_at timestamptz
);
alter table evacuees enable row level security;
create policy evacuees_all on evacuees for all to authenticated
  using (auth_role() in ('admin','dispatcher','facility'))
  with check (auth_role() in ('admin','dispatcher','facility'));

create or replace function sync_evac_occupancy() returns trigger language plpgsql security definer set search_path=public as $$
declare cid uuid; cnt int; cap int;
begin
  cid := coalesce(new.center_id, old.center_id);
  select count(*) into cnt from evacuees where center_id = cid and checked_out_at is null;
  select capacity into cap from evac_centers where id = cid;
  update evac_centers set occupancy = cnt,
    status = case when status = 'closed' then 'closed' when cnt >= cap then 'full' else 'open' end,
    updated_at = now() where id = cid;
  return null;
end $$;
create trigger trg_evac_occupancy after insert or update or delete on evacuees
  for each row execute function sync_evac_occupancy();

create or replace function nearest_evac(p_lat double precision, p_lng double precision, p_limit int default 3)
returns table(id uuid, name text, distance_km numeric, remaining int, has_medical boolean)
language sql stable as $$
  select c.id, c.name,
    round((st_distance(st_setsrid(st_makepoint(c.lng,c.lat),4326)::geography,
                       st_setsrid(st_makepoint(p_lng,p_lat),4326)::geography)/1000)::numeric, 2),
    c.capacity - c.occupancy, c.has_medical
  from evac_centers c where c.status = 'open' and c.occupancy < c.capacity
  order by 3 asc limit p_limit $$;
```

**Pages**

| Route | What it shows | Access |
| --- | --- | --- |
| `/evac` | Cards per center: name, barangay, capacity bar (occupancy / capacity, red above 90%), status badge, medical badge, needs. Sort by remaining capacity. Add or edit center | facility, dispatcher, admin |
| `/evac/{id}` | Center details and evacuee table (name, age, vulnerable, needs, check-in time). Buttons: Check in evacuee (form), Check out. Totals: vulnerable count, remaining beds | facility, dispatcher, admin |
| `/incidents/{id}` (extend) | "Nearest open evacuation centers" card using `nearest_evac` | staff |
| `/public-map` (extend) | Evac centers with status and remaining capacity (no evacuee data) | public |

**Agent prompt**

```
Implement F5 in command-center/. I have already run supabase/migrations/004_evac.sql.
1. (NEW) Models/Evacuee.cs, Models/NearestEvac.cs.
2. (NEW) Services/EvacService.cs: list centers, CRUD center, list evacuees, CheckIn (insert), CheckOut (set checked_out_at), NearestAsync via rpc nearest_evac. Realtime on evac_centers.
3. (NEW) Pages/Evac.razor, Pages/EvacDetail.razor, Shared/CapacityBar.razor.
4. (EDIT) Pages/IncidentDetail.razor: add the Nearest evac card.
5. Guard with RoleGuard facility,dispatcher,admin.
Code only, list files.
```

**Done checklist**

- [ ] Checking in evacuees increases occupancy automatically; checking out decreases it.
- [ ] The center flips to `full` at capacity and drops out of nearest suggestions.
- [ ] Incident detail shows the 3 nearest open centers.
- [ ] A citizen cannot read evacuees (RLS).
- [ ] Commit: `feat: evacuation centers`.

## F6. Multi-agency inventory (Should, 0.75h)

**Goal:** each agency manages its own stock, everyone on staff can see all stock, and agencies can request supplies from each other.

**Backend: `supabase/migrations/005_inventory.sql`**

```sql
create view low_stock with (security_invoker = true) as
  select * from inventory_items where quantity <= low_threshold;
grant select on low_stock to authenticated;

-- from_agency_id = requester, to_agency_id = supplier
create or replace function approve_inventory_request(p_request uuid) returns void
language plpgsql security definer set search_path=public as $$
declare r inventory_requests;
begin
  select * into r from inventory_requests where id = p_request;
  if not (is_ops() or auth_agency() = r.to_agency_id) then raise exception 'not allowed'; end if;
  if r.status <> 'pending' then raise exception 'already handled'; end if;
  update inventory_items set quantity = quantity - r.qty, updated_at = now()
    where agency_id = r.to_agency_id and name = r.item_name and quantity >= r.qty;
  if not found then raise exception 'insufficient stock'; end if;
  update inventory_items set quantity = quantity + r.qty, updated_at = now()
    where agency_id = r.from_agency_id and name = r.item_name;
  if not found then
    insert into inventory_items(agency_id, name, category, quantity, unit_label)
    select r.from_agency_id, r.item_name, category, r.qty, unit_label
    from inventory_items where agency_id = r.to_agency_id and name = r.item_name limit 1;
  end if;
  update inventory_requests set status = 'approved' where id = p_request;
end $$;

create or replace function reject_inventory_request(p_request uuid) returns void
language plpgsql security definer set search_path=public as $$
declare r inventory_requests;
begin
  select * into r from inventory_requests where id = p_request;
  if not (is_ops() or auth_agency() = r.to_agency_id) then raise exception 'not allowed'; end if;
  update inventory_requests set status = 'rejected' where id = p_request and status = 'pending';
end $$;
```

**Pages**

| Route | What it shows | Access |
| --- | --- | --- |
| `/inventory` | Tabs per agency. Table: item, category, quantity, unit, threshold, low-stock badge. Your own agency tab is editable (add, edit quantity); other tabs are read-only with a "Request" button. Top banner: count of low-stock items from `low_stock` | staff (edit own agency; admin edits all) |
| `/inventory/requests` | Two lists: Incoming (approve / reject buttons) and Outgoing (status). New request form: item name, quantity, supplier agency | staff |

**Agent prompt**

```
Implement F6 in command-center/. I have already run supabase/migrations/005_inventory.sql.
1. (NEW) Services/InventoryService.cs: list items by agency, upsert own item, list low_stock, create request, list incoming/outgoing, ApproveAsync/RejectAsync via rpc.
2. (NEW) Pages/Inventory.razor (agency tabs, low stock banner) and Pages/InventoryRequests.razor.
3. (EDIT) nav: add Inventory for staff roles.
Code only, list files.
```

**Done checklist**

- [ ] A user edits only their own agency's stock; other agencies are read-only (RLS blocks the write).
- [ ] Approving a request moves stock from supplier to requester; insufficient stock shows an error.
- [ ] Low-stock banner count matches the data.
- [ ] Commit: `feat: inventory`.

## F7. Real-time communication hub (Should, 0.75h)

**Goal:** staff coordinate in per-incident threads and a global channel; dispatchers push announcements that the public can read.

**Backend: `supabase/migrations/006_comms.sql`** (tightens who can post announcements and exposes them to the public)

```sql
drop policy if exists msg_insert on messages;
create policy msg_insert on messages for insert to authenticated with check (
  sender_id = auth.uid()
  and ((is_announcement and is_ops()) or (not is_announcement and is_staff()))
);
create policy msg_public_announcements on messages for select to anon using (is_announcement);
grant select on messages to anon;
```

`incident_id is null` means the global staff channel.

**Pages**

| Route | What it shows | Access |
| --- | --- | --- |
| `/comms` | Left: Global channel plus incidents that have messages (newest first). Right: message thread with sender name, role badge and time; input box; live updates. Dispatcher and admin get an "Announcement" toggle on the composer | staff |
| `/incidents/{id}` (extend) | Embedded thread for that incident | staff |
| `/public-map`, `/report` (extend) | Banner showing the latest 3 announcements | public, citizens |

**Agent prompt**

```
Implement F7 in command-center/. I have already run supabase/migrations/006_comms.sql.
1. (NEW) Services/CommsService.cs: GetThreadAsync(incidentId?), SendAsync(body, incidentId?, isAnnouncement), GetLatestAnnouncementsAsync(3). Realtime subscription on messages (or 3s polling fallback).
2. (NEW) Shared/MessageThread.razor (reusable), Pages/Comms.razor, Shared/AnnouncementBanner.razor.
3. (EDIT) Pages/IncidentDetail.razor to embed MessageThread; Pages/PublicMap.razor and Pages/Report.razor to show AnnouncementBanner.
Show sender full_name and role (join profiles).
Code only, list files.
```

**Done checklist**

- [ ] Two browsers (dispatcher and responder) chat live in the global channel and in an incident thread.
- [ ] A responder cannot post an announcement (blocked by RLS); a dispatcher can, and it shows on the public map logged out.
- [ ] Commit: `feat: comms hub`.

## F8. Workflow automation, lite (Nice-to-have, 0.5h)

**Goal:** show that the system acts on its own. Status transitions are already automated in F4; this adds auto-escalation of neglected critical incidents.

**Backend: `supabase/migrations/007_automation.sql`**

```sql
alter table incidents add column escalated_at timestamptz;

create or replace function escalate_stale_incidents(p_minutes int default 10) returns int
language plpgsql security definer set search_path=public as $$
declare n int;
begin
  if auth.uid() is not null and not is_ops() then raise exception 'not allowed'; end if;
  with s as (
    update incidents set escalated_at = now()
    where status in ('reported','verified') and priority_label in ('critical','high')
      and escalated_at is null and created_at < now() - make_interval(mins => p_minutes)
    returning id)
  insert into incident_events(incident_id, event, note)
    select id, 'auto_escalated', 'No dispatch within '||p_minutes||' min' from s;
  get diagnostics n = row_count;
  return n;
end $$;

-- optional: enable the pg_cron extension in the dashboard, then:
-- select cron.schedule('escalate-stale', '* * * * *', 'select escalate_stale_incidents(10)');
```

**Pages**

| Route | What it shows | Access |
| --- | --- | --- |
| `/automation` | Table of rules (auto-status transitions on dispatch, auto-escalation after N minutes, low-stock alert) with description and a "Run escalation now" button showing how many incidents were escalated | admin, dispatcher |
| `/incidents` (extend) | ESCALATED badge and the escalated filter | staff |

**Agent prompt**

```
Implement F8 in command-center/. I have already run supabase/migrations/007_automation.sql.
1. (EDIT) Models/Incident.cs: add EscalatedAt.
2. (NEW) Pages/Automation.razor with the rules table and a Run now button calling rpc escalate_stale_incidents.
3. (EDIT) Pages/Incidents.razor: ESCALATED badge when EscalatedAt != null.
Code only, list files.
```

**Done checklist**

- [ ] Set a critical incident's `created_at` to 15 minutes ago in the SQL editor; Run now escalates it and the timeline shows `auto_escalated`.
- [ ] Commit: `feat: automation`.

## F9. Report verification and fraud detection, lite (Nice-to-have, 0.5h)

**Goal:** reports get a trust score from heuristics, and suspicious ones are flagged for the dispatcher.

**Backend: `supabase/migrations/008_verification.sql`**

```sql
alter table incidents add column flags text[] not null default '{}';

create or replace function verify_heuristics() returns trigger language plpgsql security definer set search_path=public as $$
declare score int := 0; f text[] := '{}'; nearby int; recent int; prior int;
begin
  if new.reporter_id is not null then
    select count(*) into prior from incidents
      where reporter_id = new.reporter_id and status in ('verified','assigned','en_route','on_scene','resolved');
    if prior >= 1 then score := score + 2; f := f || 'trusted_reporter'; end if;
    select count(*) into recent from incidents
      where reporter_id = new.reporter_id and created_at > now() - interval '10 minutes';
    if recent >= 5 then score := score - 3; f := f || 'rate_limit_spam'; end if;
  end if;
  select count(*) into nearby from incidents i
    where i.type = new.type and i.created_at > now() - interval '60 minutes'
      and st_dwithin(i.geom, st_setsrid(st_makepoint(new.lng, new.lat), 4326)::geography, 500);
  if nearby >= 1 then score := score + 2; f := f || 'corroborated'; end if;
  if new.lat not between 9.0 and 11.5 or new.lng not between 123.0 and 124.5 then
    score := score - 3; f := f || 'outside_region';
  end if;
  new.verification_score := score;
  new.flags := f;
  return new;
end $$;

-- named so it fires BEFORE trg_priority (triggers run alphabetically)
create trigger trg_a_verify before insert on incidents for each row execute function verify_heuristics();
```

**Pages**

- `/incidents/{id}` (extend): "Verification" card with score and flag chips (trusted reporter, corroborated, rate-limit spam, outside region), plus a "Mark as false report" button that calls `set_incident_status(..., 'rejected')`.
- `/incidents` (extend): "Suspicious" filter (flags contain `rate_limit_spam` or `outside_region`).

**Agent prompt**

```
Implement F9 in command-center/. I have already run supabase/migrations/008_verification.sql.
1. (EDIT) Models/Incident.cs: add Flags (string[]) and VerificationScore.
2. (NEW) Shared/VerificationCard.razor.
3. (EDIT) Pages/IncidentDetail.razor to include it; (EDIT) Pages/Incidents.razor to add the Suspicious filter.
Code only, list files.
```

**Done checklist**

- [ ] Two same-type reports within 500 m and 60 minutes: the second shows `corroborated`.
- [ ] Six quick reports from one account: later ones show `rate_limit_spam` and rank lower.
- [ ] A report at coordinates outside Cebu shows `outside_region`.
- [ ] Commit: `feat: verification`.

## F10. Analytics and decision support, lite (Nice-to-have, 0.75h)

**Goal:** rule-based hotspot and trend view that helps a commander decide where to focus. Present it as "rule-based decision support, ML-ready".

**Backend: `supabase/migrations/009_analytics.sql`**

```sql
create view hotspots with (security_invoker = true) as
  select coalesce(barangay,'Unknown') as barangay,
         count(*)::int as incidents,
         round(avg(priority_score))::int as avg_priority,
         max(severity) as max_severity,
         case when count(*) >= 5 or avg(priority_score) >= 70 then 'high'
              when count(*) >= 3 then 'medium' else 'low' end as risk_level
  from incidents
  where created_at > now() - interval '24 hours' and status <> 'rejected'
  group by 1;

create view incident_hourly with (security_invoker = true) as
  select date_trunc('hour', created_at) as hour, count(*)::int as total
  from incidents where created_at > now() - interval '24 hours'
  group by 1 order by 1;
grant select on hotspots, incident_hourly to authenticated;

create or replace function projected_incidents() returns numeric language sql stable as $$
  select round(coalesce(avg(total), 0), 1) from (
    select count(*) as total from incidents
    where created_at >= date_trunc('hour', now()) - interval '3 hours'
      and created_at < date_trunc('hour', now())
    group by date_trunc('hour', created_at)) t $$;
```

If your seeded incidents are older than 24 hours, refresh them: `update incidents set created_at = now() - (random() * interval '23 hours');`

**Pages**

| Route | What it shows | Access |
| --- | --- | --- |
| `/analytics` | KPI strip: open incidents, projected incidents per hour (`projected_incidents`). Hotspot table by barangay with risk badges and a "Recommend: pre-position units" note for high risk. 24-hour bar chart from `incident_hourly` (plain CSS bars, no chart library). Low-stock inventory summary | dispatcher, admin |

**Agent prompt**

```
Implement F10 in command-center/. I have already run supabase/migrations/009_analytics.sql.
1. (NEW) Models/Hotspot.cs, Models/HourlyCount.cs.
2. (NEW) Services/AnalyticsService.cs reading views hotspots, incident_hourly, rpc projected_incidents.
3. (NEW) Pages/Analytics.razor with KPI cards, hotspot table, CSS bar chart.
Code only, list files.
```

**Done checklist**

- [ ] Hotspots show sensible risk levels for the seeded data.
- [ ] The bar chart matches the counts in the database.
- [ ] Commit: `feat: analytics`.

## F11. Disaster simulation mode, lite (Nice-to-have, 0.5h)

**Goal:** prove the system handles load: one click generates hundreds of incidents so the queue and map stay usable.

**Backend: `supabase/migrations/010_simulation.sql`**

```sql
create or replace function simulate_disaster(p_count int default 100, p_type incident_type default 'flood')
returns int language plpgsql security definer set search_path=public as $$
begin
  if auth_role() <> 'admin' then raise exception 'admin only'; end if;
  insert into incidents(type, title, severity, affected_count, has_vulnerable, lat, lng, barangay, is_simulated)
  select p_type, 'SIM '||p_type::text||' #'||g, 1 + floor(random()*5)::int, floor(random()*300)::int,
         random() < 0.25, 10.25 + random()*0.12, 123.82 + random()*0.17,
         'Sim Barangay '||(1 + floor(random()*8))::int, true
  from generate_series(1, least(p_count, 500)) g;
  return least(p_count, 500);
end $$;

create or replace function clear_simulation() returns int
language plpgsql security definer set search_path=public as $$
declare n int;
begin
  if auth_role() <> 'admin' then raise exception 'admin only'; end if;
  delete from incidents where is_simulated;
  get diagnostics n = row_count;
  return n;
end $$;
```

Simulated incidents never appear on the public map (`public_incidents` excludes `is_simulated`).

**Pages**

| Route | What it shows | Access |
| --- | --- | --- |
| `/admin/simulation` | Hazard type dropdown, count slider (10 to 500), Run and Clear buttons, result message, live counter of total open incidents | admin |
| `/incidents` and `/map` (extend) | SIM badge on simulated rows. Queue paginates at 50 rows; map uses smaller markers above 200 incidents | staff |

**Agent prompt**

```
Implement F11 in command-center/. I have already run supabase/migrations/010_simulation.sql.
1. (EDIT) Models/Incident.cs: add IsSimulated.
2. (NEW) Pages/Admin/Simulation.razor (rpc simulate_disaster / clear_simulation).
3. (EDIT) Pages/Incidents.razor: page size 50 with Next/Prev, SIM badge. (EDIT) wwwroot/js/map.js: reduce marker radius when more than 200 incidents.
Code only, list files.
```

**Done checklist**

- [ ] Generating 300 incidents keeps the queue sorted and responsive, and the map still renders.
- [ ] Clear removes only simulated rows.
- [ ] Commit: `feat: simulation`.

## F12. React citizen PWA and offline sync (Stretch, outside the 10h)

Only start this if F0 to F7 are finished and tested. It is the one place where React and offline support add real value.

**Scope (keep it tiny):** a mobile-first React (Vite) app that reuses the same Supabase project and the same RLS.

| Screen | What it does |
| --- | --- |
| Login / register | Supabase JS auth |
| Report | Same fields as `/report`. If offline, the report is stored in IndexedDB and shows "Pending sync" |
| My reports | Own reports with status |
| Public map | Leaflet map from `public_incidents` |

**Offline design (defense-ready):** a service worker caches the app shell; a queue in IndexedDB holds reports created offline; on the browser `online` event the queue flushes. Each report gets a **client-generated UUID** as its `id`, so a retry never creates a duplicate (use upsert with `ignoreDuplicates`). Conflict policy: last-write-wins by `updated_at` (citizens only create reports, so conflicts are rare).

**Agent prompt**

```
Create citizen-pwa/ with Vite + React + TypeScript + @supabase/supabase-js + idb + vite-plugin-pwa. Screens: Login, Report (queue to IndexedDB when navigator.onLine is false, flush on the online event using upsert with a client-generated uuid id and ignoreDuplicates), MyReports, PublicMap (Leaflet reading public_incidents). Use env vars for the Supabase URL and anon key. Mobile-first Tailwind v4. Code only, list files.
```

**Done checklist**

- [ ] Turn off the network, submit a report, see "Pending sync"; turn it on and the report appears in the Command Center queue exactly once.

## 6. Five-day schedule (about 2 hours per day)

| Day | Plan | End-of-day proof |
| --- | --- | --- |
| 1 | Setup checklist (30 min), run `001_base.sql`, F0 (seed and shell) | Shell runs, seed visible in Supabase |
| 2 | F1 (1h), start F2 (1h): migration, `IncidentService`, `/report` | All 5 roles log in, citizen can submit a report |
| 3 | Finish F2 (30 min): queue, detail, dashboard; then F3 map (1.5h) | Live marker appears when a report is submitted |
| 4 | F4 dispatch (1.5h), 30 min for bug fixing | Full demo path: report, verify, dispatch, resolve |
| 5 | F5 (1h), F7 chat only (30 min), demo prep (30 min) | Rehearsed demo plus a seeded database |

The schedule fills the 10 hours. F6 and the Nice-to-haves only happen if you are ahead; never trade them for polishing F0 to F4.

**Cut order if you fall behind (cut from the bottom up):** F12, F11, F10, F9, F8, F6, F7, F5. **Never cut F0 to F4.**

## 7. Token-saving workflow for the IDE agent

1. **One feature per chat session.** Start fresh, paste the Rules block (section 0) and then the feature's Agent Prompt.
2. Run the feature's SQL yourself in the Supabase SQL editor first, so the agent never has to guess the schema.
3. Ask the agent to run `dotnet build` and fix compiler errors before it finishes. Do not ask it to re-read the whole repo.
4. Give it only the files it needs: the Agent Prompt names them.
5. Commit after every Done checklist passes. If a later feature breaks something, revert to the last good commit.
6. When something fails, paste the exact error and the one file involved, not the whole project.

## 8. Common problems and quick fixes

| Symptom | Likely cause and fix |
| --- | --- |
| Realtime never fires | The table is missing from the `supabase_realtime` publication, or the client is not authenticated yet when subscribing. Subscribe after login, or fall back to 5-second polling |
| "new row violates row-level security policy" on report | `reporter_id` is not the current user id, or `status` is not `reported` |
| Session lost on refresh | The localStorage session handler is missing or not passed into `SupabaseOptions` |
| Empty lists for a role | An RLS policy is missing for that role. Test in the SQL editor with that role before blaming the UI |
| Enum errors when saving | C# enum values do not match the Postgres enum strings. Use string conversion with lowercase and underscores |
| Map is blank | Leaflet CSS missing from `index.html`, or the map container has no height |
| Priority not updating | The trigger fires only on listed columns. Update severity, affected\_count, has\_vulnerable, type or verification\_score |

## 9. Demo script (6 to 7 minutes)

1. **Open `/public-map` logged out.** Citizens see verified incidents, evacuation centers and announcements. No private data.
2. **Register a citizen and submit a critical report** (flooding, 150 affected, vulnerable people present). Show the instant priority label.
3. **Switch to the dispatcher.** The map pulses and the queue shows the new incident at the top. Open the detail: priority breakdown, timeline.
4. **Verify, then Suggest units.** Show ranked units (capability match, then distance) and the nearest open evacuation centers. Assign one.
5. **Switch to the responder.** Press En route, On scene, Completed while the dispatcher's map updates live.
6. **Comms:** post a dispatcher announcement and show it on the public map.
7. **Show analytics and the simulation** (generate 300 incidents) if built. End by showing RLS: log in as a citizen and fail to open `/incidents`.

If F5 to F11 are not built, trim the matching steps. Steps 1 to 5 only need F0 to F4.

## 10. Defense talking points

- **Why Supabase:** Postgres with PostGIS for geospatial ranking, Row Level Security for multi-agency access control, Realtime for live operational pictures, Auth built in.
- **Security model:** access is enforced in the database (RLS and security-definer functions), not only in the UI. The anon key is public by design; the service\_role key is never shipped.
- **Consistency across organizations:** one source of truth, and status changes go through database functions that update incident, unit and dispatch together in one transaction.
- **Unstable connectivity (honest framing):** the web client reconnects automatically and can fall back to polling; the offline-first citizen PWA with a sync queue is the documented phase 2 (F12 if built).
- **Distributed database (honest framing):** the platform runs on managed Postgres with realtime replication to clients. A multi-region deployment is future work.
- **Intelligence:** transparent rule-based prioritization, dispatch ranking, verification heuristics and risk levels, designed so an ML model can replace any rule later.
- **Limitations:** no SMS or push, no real hazard feeds, simulation is synthetic, single-region demo.
