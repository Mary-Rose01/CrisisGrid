# CrisisGrid Supabase Database Setup

This folder contains the PostgreSQL + PostGIS schema, Row-Level Security (RLS) policies, triggers, `SECURITY DEFINER` RPCs, and Cebu City demo seed data for CrisisGrid.

## Choose Your Setup Method

### Option 1: One-Shot Setup (Recommended for a fresh Supabase project)
1. In the Supabase Dashboard, go to **Database → Extensions** and enable **`postgis`**.
2. Open the **SQL Editor**, paste the full contents of [`setup_all.sql`](./setup_all.sql), and click **Run**.

### Option 2: Chronological Migrations (Recommended for Supabase CLI / incremental upgrades)
Keep and run the numbered files in `migrations/` in exact order:
1. `001_base.sql` — Core tables (`agencies`, `profiles`, `units`, `incidents`, `incident_events`, `dispatches`, `evac_centers`, `inventory_items`, `inventory_requests`, `messages`, `scoring_weights`), PostGIS GiST indexes, and base RLS policies.
2. `001b_grants.sql` — Table/sequence/view grants for `anon` and `authenticated`.
3. `002_seed.sql` — Cebu City demo agencies, evacuation centers, units, and sample incidents.
4. `003_incidents.sql` — Priority scoring trigger (`compute_priority`), `explain_priority`, and `set_incident_status`.
5. `004_dispatch.sql` — PostGIS `suggest_units`, `confirm_dispatch`, `advance_dispatch`, and `update_my_unit_location`.
6. `004b_security_hardening.sql` — Security hardening for `SECURITY DEFINER` RPCs and RLS checks.
7. `005_hardening.sql` — Additional RLS hardening, Realtime publication setup, and facility/responder demo links.
8. `006_evac_centers.sql` — Atomic `evac_checkin_out` and PostGIS `nearest_open_evac_centers`.
9. `007_inventory_comms.sql` — Multi-agency inventory transfer RPCs and real-time comms policies.
10. `008_intelligence_sim.sql` — Stale-incident auto-escalation, barangay hotspot view, and disaster simulation RPCs.
11. `009_staff_onboarding.sql` — Staff role request columns, `handle_new_user()` metadata handling, public agency read policy, and Admin `review_staff_request` RPC.
12. `010_public_feed_cleanup.sql` — Updates `public_incidents` view to exclude `[TEST]` rows from the public advisory feed.

## Linking Demo Accounts (After Creating Auth Users)
After creating the 5 demo users in **Authentication → Users** (`admin@demo.ph`, `dispatch@demo.ph`, `responder@demo.ph`, `facility@demo.ph`, `citizen@demo.ph`), re-run the role/agency/unit/center promotion blocks at the bottom of `migrations/002_seed.sql` and `migrations/005_hardening.sql`.
