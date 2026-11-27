# CrisisGrid

**Disaster Response Command Center** — a role-based emergency incident reporting, prioritization, live GIS mapping, and geospatial resource dispatch platform built with **Blazor WebAssembly (.NET 10)** and **Supabase (PostgreSQL + PostGIS)**.

---

## Overview

CrisisGrid provides a single operational picture for multi-agency disaster response. Business logic (incident priority scoring, geospatial unit ranking, and atomic dispatch state transitions) and access control (Row-Level Security) are enforced directly in PostgreSQL rather than in client code.

### Implemented Features

- **Authentication & Role-Based Access Control (RBAC)** — Email/password authentication with `localStorage` session persistence, role-based post-login routing, route guards, and an admin user/role management console (`/admin/users`).
- **Incident Reporting & Automated Prioritization** — Authenticated users submit geo-tagged incident reports via an interactive map picker or browser geolocation (`/report`). A PostgreSQL trigger (`compute_priority`) automatically calculates priority scores and labels (`critical`, `high`, `medium`, `low`) from severity, affected population, vulnerable groups, hazard type, and verification score.
- **Prioritized Incident Queue & Audit Timeline** — Filterable staff queue sorted by priority (`/incidents`), detailed incident view with priority factor breakdown, verify/reject/resolve actions, and an immutable event timeline (`/incidents/{id}`), plus an operations KPI dashboard (`/dashboard`).
- **Live GIS Map & Public Advisory Feed** — Full-screen Leaflet + OpenStreetMap view (`/map`) with layer toggles (incidents, units, evacuation centers, active dispatch polylines), type/status filters, top-10 incident side panel, and critical-incident toast/pulse alerts. Includes an unauthenticated public advisory map (`/public-map`) exposing only verified, non-simulated incidents and evacuation centers.
- **Geospatial Resource Dispatch** — PostGIS-powered unit recommendation RPC (`suggest_units`) ranking available units by capability match first and true geographic distance second, human-in-the-loop confirmation (`confirm_dispatch`), unit CRUD management (`/units`), and a responder assignment workflow (`/my-assignments`) with `En route` → `On scene` → `Completed` transitions and GPS location updates.

### Roadmap (Planned)

- Evacuation center capacity & evacuee check-in/out management (`/evac`)
- Multi-agency supply inventory & inter-agency transfer requests (`/inventory`)
- Real-time incident communication threads & public announcements (`/comms`)
- Automated stale-incident escalation, report verification heuristics, hotspot analytics, disaster simulation mode, and an offline-first citizen PWA

---

## Architecture & Tech Stack

| Layer | Technology |
| --- | --- |
| **Frontend** | Blazor WebAssembly (`.NET 10`), Tailwind CSS v4 |
| **Mapping** | Leaflet `1.9.4` (ES module JS interop) + OpenStreetMap tiles |
| **Backend / Database** | Supabase (PostgreSQL + PostGIS) |
| **Auth & Security** | Supabase Auth (GoTrue), PostgreSQL Row-Level Security (RLS), `SECURITY DEFINER` RPCs |
| **Live Updates** | 5-second polling heartbeat (`LiveTicker`) with Supabase Realtime publication enabled |

### Design Principles

- **Database-first logic:** Priority calculation (`compute_priority` trigger), dispatch ranking (`suggest_units`), and multi-table state transitions (`confirm_dispatch`, `advance_dispatch`, `set_incident_status`) execute atomically in PostgreSQL.
- **Defense in depth:** UI role guards (`RoleGuard`) control navigation UX, while PostgreSQL RLS policies and `SECURITY DEFINER` functions enforce actual permissions at the data layer.
- **Geo simplification:** Tables store `lat`/`lng` doubles alongside generated PostGIS `geography(point, 4326)` columns (`geom`) indexed with GiST, keeping client models free of geometry types.

---

## Roles & Permissions

| Capability | Citizen | Responder | Facility | Dispatcher | Admin |
| --- | :---: | :---: | :---: | :---: | :---: |
| Public advisory map (`/public-map`) | Yes | Yes | Yes | Yes | Yes |
| Submit incident reports & view own reports | Yes | Yes | Yes | Yes | Yes |
| View all incidents, live map & timelines | — | Yes | Yes | Yes | Yes |
| Verify / reject / resolve incidents | — | — | — | Yes | Yes |
| Suggest & confirm resource dispatch, manage units | — | — | — | Yes | Yes |
| Advance own dispatch & update unit GPS location | — | Yes | — | Yes | Yes |
| Manage users, roles & agency assignments | — | — | — | — | Yes |

---

## Project Structure

```text
CrisisGrid/
├── supabase/
│   └── migrations/
│       ├── 001_base.sql                 # Extensions, enums, tables, triggers, RLS, views
│       ├── 001b_grants.sql              # Explicit schema/table/function grants for API roles
│       ├── 002_seed.sql                 # Demo agencies, units, evac centers, inventory, incidents
│       ├── 003_incidents.sql            # Status RPC, creation audit trigger, incident_stats view
│       ├── 004_dispatch.sql             # PostGIS suggest_units, confirm_dispatch, advance_dispatch
│       └── 004b_security_hardening.sql  # Location RPC, tightened RLS, state transition & lock guards
└── command-center/                      # Blazor WebAssembly application
    ├── Layout/                          # MainLayout, NavMenu, EmptyLayout
    ├── Models/                          # PostgREST table/view models and enum constants
    ├── Pages/                           # Routable pages (Dashboard, Map, Incidents, Units, etc.)
    ├── Services/                        # Supabase, Auth, Incident, Dispatch, Map, LiveTicker, Toast
    ├── Shared/                          # RoleGuard, DispatchPanel, LocationPicker, badges, map UI
    ├── Styles/                          # Tailwind CSS v4 entry point (app.css)
    └── wwwroot/
        ├── appsettings.example.json     # Template configuration (copy to appsettings.json)
        ├── css/app.css                  # Pre-built Tailwind CSS output
        └── js/map.js                    # Leaflet map & location picker ES module
```

---

## Prerequisites

- [.NET 10 SDK](https://dotnet.microsoft.com/download)
- A [Supabase](https://supabase.com/) project (free tier is sufficient)
- *(Optional)* [Tailwind CSS v4 standalone CLI](https://github.com/tailwindlabs/tailwindcss/releases) — only needed if you modify CSS/Tailwind classes; compiled styles are already committed in `command-center/wwwroot/css/app.css`.

---

## Getting Started

### 1. Clone the Repository

```bash
git clone <your-repo-url>
cd CrisisGrid
```

### 2. Set Up Supabase

1. Create a new Supabase project and note your **Project URL** and **Publishable (anon) key** from **Project Settings → API**.
2. In **Database → Extensions**, ensure **`postgis`** is enabled.
3. In **Authentication → Providers → Email**, enable Email authentication. For local demos, turn **Confirm email** off.
4. Open the **SQL Editor** and run the migration files in `supabase/migrations/` **in exact order**:
   1. `001_base.sql`
   2. `001b_grants.sql`
   3. `002_seed.sql`
   4. `003_incidents.sql`
   5. `004_dispatch.sql`
   6. `004b_security_hardening.sql`

### 3. Create Demo Accounts (Optional)

In **Authentication → Users → Add user**, create these accounts with **Auto Confirm User** checked:

- `admin@demo.ph`
- `dispatch@demo.ph`
- `responder@demo.ph`
- `facility@demo.ph`
- `citizen@demo.ph`

Then run **only the promotion block at the bottom of `supabase/migrations/002_seed.sql`** in the SQL Editor to assign roles, agencies, and link `responder@demo.ph` to `Fire Truck 1`.

### 4. Configure the Application

Copy the example configuration file and add your Supabase credentials:

```bash
cp command-center/wwwroot/appsettings.example.json command-center/wwwroot/appsettings.json
```

Edit `command-center/wwwroot/appsettings.json`:

```json
{
  "SupabaseUrl": "https://YOUR_PROJECT_REF.supabase.co",
  "SupabaseAnonKey": "YOUR_SUPABASE_PUBLISHABLE_OR_ANON_KEY"
}
```

> `command-center/wwwroot/appsettings.json` is listed in `.gitignore` so environment-specific credentials are not committed.

### 5. Run Locally

```bash
cd command-center
dotnet run
```

Open `http://localhost:5224` in your browser. Visit `/public-map` for the unauthenticated advisory view, or `/login` to sign in.

---

## Rebuilding Styles (Optional)

If you modify Tailwind utility classes or `command-center/Styles/app.css`, place the [Tailwind CSS v4 standalone CLI binary](https://github.com/tailwindlabs/tailwindcss/releases) at `command-center/tailwindcss` (`chmod +x command-center/tailwindcss`). `dotnet build` will automatically compile `Styles/app.css` to `wwwroot/css/app.css`.

---

## Security Notes

- **Never use the Supabase `service_role` / secret key in client code.** Only the publishable (`anon`) key is used in Blazor WebAssembly.
- **Row-Level Security (RLS)** is enabled on all tables. Sensitive state transitions and responder GPS updates are restricted to `SECURITY DEFINER` RPCs with role checks, row locks (`FOR UPDATE`), and transition validation.
- External CDN assets (Leaflet CSS/JS) are loaded with SHA-512 Subresource Integrity (`integrity`) hashes and `crossorigin="anonymous"`.
- Map popups escape all user-supplied text before rendering to prevent XSS.
