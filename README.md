# CrisisGrid

**Disaster Response Command Center** — a role-based emergency incident reporting, prioritization, live GIS mapping, geospatial resource dispatch, and evacuation center management platform built with **Blazor WebAssembly (.NET 10)** and **Supabase (PostgreSQL + PostGIS + Realtime)**.

---

## Overview

CrisisGrid provides a single operational picture for multi-agency disaster response (modeled on Philippine LGU/DRRMO operations). Business logic (configurable incident priority scoring, geospatial unit ranking, atomic dispatch state transitions, and evacuation capacity management) and access control (Row-Level Security) are enforced directly in PostgreSQL rather than in client code.

### Implemented Features

- **Authentication & Role-Based Access Control (RBAC)** — Email/password authentication with `localStorage` session persistence, role-based post-login routing, route guards, and an admin user/role management console (`/admin/users`).
- **Incident Reporting & Configurable Prioritization** — Mobile-friendly geo-tagged incident reporting via an interactive map picker or browser GPS (`/report`). A PostgreSQL trigger (`compute_priority`) calculates priority scores and labels (`critical`, `high`, `medium`, `low`) from a tunable `scoring_weights` table, with `explain_priority` driving UI factor chips.
- **Prioritized Incident Queue & Audit Timeline** — Filterable staff queue sorted by priority (`/incidents`), detailed incident view with priority breakdown, verify/reject/resolve actions, and an immutable event timeline (`/incidents/{id}`), plus an operations KPI dashboard (`/dashboard`).
- **Live GIS Map & Public Advisory Feed** — Full-screen Leaflet + OpenStreetMap view (`/map`) with `leaflet.markercluster` for 500+ markers, WebSocket live updates via Supabase Realtime (with 30s fallback heartbeat), layer toggles, type/status/priority filters, and critical-incident toast/pulse alerts. Includes an unauthenticated public advisory map (`/public-map`) reading from the sanitized `public_incidents` view (zero reporter PII).
- **Geospatial Resource Dispatch** — PostGIS-powered `suggest_units` RPC (GiST-indexed) ranking available units by capability match first and geodesic distance second, human-in-the-loop confirmation (`confirm_dispatch` with `FOR UPDATE` row locking against double-dispatch races), unit CRUD (`/units`), and a responder workflow (`/my-assignments`) with strict `En route → On scene → Completed` transitions and GPS location updates.
- **Evacuation Center Management** — Facility capacity tracking (`/evac`) with atomic check-in/out (`evac_checkin_out`), automatic `full` status transition, ownership-scoped facility RLS, and a PostGIS `nearest_open_evac_centers` finder.
- **Multi-Agency Supply Inventory & Transfers (`/inventory`)** — Agency-scoped stock management, low-stock alerts, and inter-agency transfer request/approval workflows.
- **Real-Time Communication Hub (`/comms`)** — Live Supabase Realtime channels for verified public advisories, staff coordination, and per-incident threads.
- **Operations Intelligence & Simulation (`/analytics`)** — Stale-incident auto-escalation (`F8`), barangay hazard hotspot analytics (`F10`), and isolated disaster surge simulation mode (`F11`, excluded from `/public-map`).
- **Offline-First Citizen PWA (`citizen-pwa/`)** — Dedicated React + Vite PWA with bilingual (`EN / FIL`) public advisory map, nearest evacuation center finder, and offline-queued incident reporting.
- **Automated Testing & CI** — xUnit unit tests (`tests/CommandCenter.Tests`), a 5-role live API/RLS/scoring/dispatch-race integration test suite (`tests/api-integration`), and GitHub Actions CI (`.github/workflows/ci.yml`).

### Current Limitations

- Priority scoring is rule-based (tunable via `scoring_weights`, not ML); distance uses PostGIS geodesic distance (`ST_Distance`), not road-network routing; seeded data is simulated for Cebu City.

---

## Architecture & Tech Stack

| Layer | Technology |
| --- | --- |
| **Frontend** | Blazor WebAssembly (`.NET 10`), Tailwind CSS v4 (responsive mobile drawer + desktop sidebar) |
| **Mapping** | Leaflet `1.9.4` + `leaflet.markercluster` `1.5.3` (ES module JS interop) + OpenStreetMap tiles |
| **Backend / Database** | Supabase (PostgreSQL + PostGIS + GoTrue Auth + PostgREST) |
| **Security** | PostgreSQL Row-Level Security (RLS) on all tables, `SECURITY DEFINER` RPCs with `search_path = public` and `FOR UPDATE` locks |
| **Live Updates** | Supabase Realtime WebSockets (`wwwroot/js/realtime.js` via `@supabase/supabase-js`) with 30s `LiveTicker` fallback |

### Architecture & Data Flow

```mermaid
flowchart LR
    subgraph Client["Blazor WebAssembly (.NET 10)"]
        UI["Pages & RoleGuard"]
        Svc["Services (Auth, Incident, Dispatch, Evac, Map)"]
        JS["JS Interop (map.js + realtime.js)"]
        UI --> Svc
        UI --> JS
    end

    subgraph Supabase["Supabase Platform"]
        Auth["GoTrue Auth (JWT)"]
        REST["PostgREST API"]
        RT["Realtime WebSockets"]
        subgraph PG["PostgreSQL + PostGIS"]
            RLS["RLS Policies (11 tables)"]
            RPC["SECURITY DEFINER RPCs & Triggers"]
            Views["Sanitized Views (public_incidents, incident_stats)"]
            Spatial["GiST Indexes (incidents, units, evac_centers)"]
        end
    end

    Svc -- "HTTPS + Publishable Key + JWT" --> Auth
    Svc -- "HTTPS + JWT" --> REST
    JS -- "WSS + JWT" --> RT
    REST --> RLS
    REST --> RPC
    REST --> Views
    RT --> PG
    RPC --> Spatial
```

### Entity-Relationship Diagram (Core Tables)

```mermaid
erDiagram
    agencies ||--o{ profiles : employs
    agencies ||--o{ units : owns
    agencies ||--o{ inventory_items : stocks
    profiles ||--o{ incidents : reports
    profiles ||--o| units : operates
    profiles ||--o{ evac_centers : manages
    incidents ||--o{ incident_events : logs
    incidents ||--o{ dispatches : assigned_to
    units ||--o{ dispatches : fulfills
    incidents ||--o{ messages : discusses
    scoring_weights {
        int id PK
        int severity_weight
        jsonb type_weights
        int critical_threshold
    }
```

---

## Roles & Permissions

| Capability | Citizen | Responder | Facility | Dispatcher | Admin |
| --- | :---: | :---: | :---: | :---: | :---: |
| Public advisory map (`/public-map`) | Yes | Yes | Yes | Yes | Yes |
| Submit incident reports & view own reports | Yes | Yes | Yes | Yes | Yes |
| View all incidents, live map & timelines | — | Yes | Yes | Yes | Yes |
| Verify / reject / resolve incidents | — | — | — | Yes | Yes |
| Suggest & confirm resource dispatch, manage units | — | — | — | Yes | Yes |
| View & advance own unit's dispatch + GPS update | — | Yes | — | Yes | Yes |
| Manage assigned evacuation center capacity & needs | — | — | Yes (own) | Yes (all) | Yes (all) |
| Manage users, roles, agencies & scoring weights | — | — | — | — | Yes |

---

## Database RPC & View Reference

| Object | Type | Access | Purpose |
| --- | --- | --- | --- |
| `compute_priority()` | Trigger | Internal | Computes `priority_score` and `priority_label` from `scoring_weights` |
| `explain_priority(p_incident)` | RPC | `authenticated` | Returns per-factor priority point breakdown matching DB weights |
| `set_incident_status(p_incident, p_status, p_note)` | RPC (`DEFINER`) | `is_ops()` | Updates incident status and appends immutable `incident_events` audit entry |
| `suggest_units(p_incident, p_limit)` | RPC | `is_ops()` | PostGIS GiST query ranking available units by capability match, then `ST_Distance` |
| `confirm_dispatch(p_incident, p_unit)` | RPC (`DEFINER`) | `is_ops()` | Locks unit row (`FOR UPDATE`), creates dispatch, marks unit `dispatched` |
| `advance_dispatch(p_dispatch, p_status)` | RPC (`DEFINER`) | `is_ops()` or unit responder | Validates strict transitions, updates incident/unit, auto-resolves on last completion |
| `update_my_unit_location(p_lat, p_lng)` | RPC (`DEFINER`) | Unit responder | Updates only the caller's linked unit coordinates with range validation |
| `evac_checkin_out(p_center, p_delta)` | RPC (`DEFINER`) | `is_ops()` or center manager | Atomic occupancy change (`FOR UPDATE`), bounds check, auto-`full` status |
| `nearest_open_evac_centers(p_lat, p_lng, p_limit)` | RPC | `anon`, `authenticated` | Returns nearest open centers with remaining capacity via PostGIS |
| `public_incidents` | View | `anon`, `authenticated` | Sanitized active/verified non-simulated incidents (no PII/reporter ID) |
| `incident_stats` | View (`security_invoker`) | `authenticated` | Open incident counts grouped by priority and status |

---

## Getting Started (Under 15 Minutes)

### Prerequisites

- [.NET 10 SDK](https://dotnet.microsoft.com/download)
- A [Supabase](https://supabase.com/) project (free tier is sufficient)
- *(Optional)* Python 3.10+ for running live 5-role API/RLS integration tests

### 1. Clone & Set Up Supabase

```bash
git clone <your-repo-url>
cd CrisisGrid
```

1. Create a Supabase project and copy your **Project URL** and **Publishable (`anon`) key** from **Project Settings → API**.
2. In **Database → Extensions**, enable **`postgis`**.
3. In **Authentication → Providers → Email**, enable Email auth (turn **Confirm email** off for local demos).
4. In the **SQL Editor**, initialize the database using **either**:
   - **One-shot setup (fastest for a fresh DB):** Paste and run [`supabase/setup_all.sql`](supabase/setup_all.sql) once, **or**
   - **Chronological migrations (incremental / Supabase CLI):** Run `supabase/migrations/` in exact order (`001_base.sql` → `001b_grants.sql` → `002_seed.sql` → `003_incidents.sql` → `004_dispatch.sql` → `004b_security_hardening.sql` → `005_hardening.sql` → `006_evac_centers.sql` → `007_inventory_comms.sql` → `008_intelligence_sim.sql`). See [`supabase/README.md`](supabase/README.md) for details.

### 2. Create Demo Accounts

In **Authentication → Users → Add user** (with **Auto Confirm User** checked), create:
- `admin@demo.ph`
- `dispatch@demo.ph`
- `responder@demo.ph`
- `facility@demo.ph`
- `citizen@demo.ph`

Then re-run the promotion block at the bottom of `002_seed.sql` and `005_hardening.sql` so roles, agencies, `Fire Truck 1` (`responder@demo.ph`), and `Cebu City Sports Center` (`facility@demo.ph`) are linked.

### 3. Configure & Run Locally

```bash
cp command-center/wwwroot/appsettings.example.json command-center/wwwroot/appsettings.json
# Fill in SupabaseUrl and SupabaseAnonKey in command-center/wwwroot/appsettings.json

cd command-center
dotnet run
```

Open `http://localhost:5224` (`/public-map` for unauthenticated view, `/login` to sign in).

---

## Testing & Verification

### Unit Tests (.NET / xUnit)

```bash
dotnet test tests/CommandCenter.Tests/CommandCenter.Tests.csproj
```

### Live 5-Role RLS, Scoring & Dispatch Concurrency Tests (Python / pytest)

```bash
pip install -r tests/api-integration/requirements.txt
export SUPABASE_URL="https://YOUR_PROJECT_REF.supabase.co"
export SUPABASE_ANON_KEY="YOUR_PUBLISHABLE_OR_ANON_KEY"
export DEMO_PASSWORD="YOUR_DEMO_ACCOUNTS_PASSWORD"
pytest -v tests/api-integration/test_crisisgrid_api.py
```

### Query Plan Verification (PostGIS GiST Index)

Run in Supabase SQL Editor to verify sub-500ms nearest-unit lookup:

```sql
EXPLAIN ANALYZE
SELECT * FROM suggest_units((SELECT id FROM incidents LIMIT 1), 5);
```

---

## 5-Minute End-to-End Demo Script (All 5 Roles)

1. **Public Advisory (`0:00–0:30`):** Open `/public-map` unauthenticated. Show verified incidents and evacuation centers; point out zero reporter PII in popups.
2. **Citizen (`0:30–1:30`):** Log in as `citizen@demo.ph` (or on mobile viewport). Submit a severe flood in Mabolo with 120 affected + vulnerable people via `/report` using the map picker. Show instant computed `critical` score and `/my-reports`.
3. **Dispatcher (`1:30–3:00`):** Log in as `dispatch@demo.ph` in a second window. Observe the new incident appear live on `/map` with toast/pulse alert. Open the incident detail, inspect Postgres priority chips, click **Verify**, click **Suggest units** (capable Rescue Boat ranks above closer incapable units), and click **Assign**.
4. **Responder (`3:00–4:00`):** Log in as `responder@demo.ph` on `/my-assignments`. Advance `En route` → `On scene` → `Completed`; show unit returning to `available` and incident auto-resolving in the timeline.
5. **Facility & Admin (`4:00–5:00`):** Log in as `facility@demo.ph` on `/evac`. Check in evacuees to `Cebu City Sports Center` (assigned center), note read-only lock on other centers, and run **Find nearest open**. Switch to `admin@demo.ph` to show `/admin/users` role management.

---

## Security Notes

- **Never use the Supabase `service_role` key in client code.** Only the publishable (`anon`) key is used in Blazor WebAssembly, and `appsettings.json` is gitignored.
- **Row-Level Security (RLS)** is enabled on all 11 tables. Sensitive state transitions, GPS updates, and occupancy changes execute inside `SECURITY DEFINER` RPCs with role/ownership checks, `FOR UPDATE` locks, and transition validation.
- External CDN assets use `crossorigin="anonymous"` (with SRI hashes on Leaflet), and all map popups HTML-escape user-supplied text.

---

## Deploying to Vercel

Deploy `command-center` (Blazor WASM) and `citizen-pwa` (React + Vite) as two Vercel projects from the same GitHub repository:

### 1. Command Center (`command-center/`)
1. Import the repo in Vercel with **Root Directory** set to `.` (repo root).
2. Vercel automatically picks up `vercel.json` and runs `vercel-build.sh` (which installs `.NET 10`, generates `appsettings.json`, and publishes `release/wwwroot`).
3. Set these **Environment Variables** in Vercel:
   - `SUPABASE_URL` — your Supabase project URL
   - `SUPABASE_ANON_KEY` — your Supabase publishable (`anon`) key

### 2. Citizen PWA (`citizen-pwa/`)
1. Import the same repo in Vercel with **Root Directory** set to `citizen-pwa`.
2. Vercel automatically detects Vite via `citizen-pwa/vercel.json` (`npm run build` → `dist`).
3. Set these **Environment Variables** in Vercel:
   - `VITE_SUPABASE_URL` — your Supabase project URL
   - `VITE_SUPABASE_ANON_KEY` — your Supabase publishable (`anon`) key

### 3. Supabase Auth URLs
After both apps deploy, add both `https://<your-app>.vercel.app` URLs to **Supabase Dashboard → Authentication → URL Configuration** (`Site URL` and `Redirect URLs`).
