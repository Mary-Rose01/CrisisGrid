"""
CrisisGrid Live API Integration Tests
Verifies:
  1. Public map privacy (no PII leak on anon public_incidents)
  2. 5-role RLS enforcement (citizen, responder, facility, dispatcher, admin)
  3. Privilege escalation prevention (citizen cannot update own profiles.role)
  4. 10-case priority scoring sensitivity & DB CHECK constraints
  5. Dispatch ranking (capability > distance), invalid transitions, & concurrent double-dispatch race
  6. Evacuation center check-in/out bounds, auto-'full' status, & facility ownership

Usage:
  export SUPABASE_URL="https://YOUR_PROJECT.supabase.co"
  export SUPABASE_ANON_KEY="YOUR_PUBLISHABLE_OR_ANON_KEY"
  export DEMO_PASSWORD="your-demo-accounts-password"
  pytest -v tests/api-integration/test_crisisgrid_api.py
"""
from __future__ import annotations

import asyncio
import os
import uuid
import httpx
import pytest

SUPABASE_URL = os.getenv("SUPABASE_URL", "").rstrip("/")
SUPABASE_ANON_KEY = os.getenv("SUPABASE_ANON_KEY", "")
DEMO_PASSWORD = os.getenv("DEMO_PASSWORD", "")

pytestmark = pytest.mark.skipif(
    not (SUPABASE_URL and SUPABASE_ANON_KEY and DEMO_PASSWORD),
    reason="Set SUPABASE_URL, SUPABASE_ANON_KEY, and DEMO_PASSWORD to run live integration tests.",
)

ROLE_EMAILS = {
    "admin": os.getenv("ADMIN_EMAIL", "admin@demo.ph"),
    "dispatcher": os.getenv("DISPATCHER_EMAIL", "dispatch@demo.ph"),
    "responder": os.getenv("RESPONDER_EMAIL", "responder@demo.ph"),
    "facility": os.getenv("FACILITY_EMAIL", "facility@demo.ph"),
    "citizen": os.getenv("CITIZEN_EMAIL", "citizen@demo.ph"),
}


def base_headers(token: str | None = None) -> dict[str, str]:
    h = {
        "apikey": SUPABASE_ANON_KEY,
        "Content-Type": "application/json",
    }
    if token:
        h["Authorization"] = f"Bearer {token}"
    return h


def sign_in(email: str, password: str) -> tuple[str, str]:
    r = httpx.post(
        f"{SUPABASE_URL}/auth/v1/token?grant_type=password",
        headers=base_headers(),
        json={"email": email, "password": password},
        timeout=15.0,
    )
    assert r.status_code == 200, f"Login failed for {email}: {r.text}"
    data = r.json()
    return data["access_token"], data["user"]["id"]


@pytest.fixture(scope="module")
def tokens() -> dict[str, tuple[str, str]]:
    return {role: sign_in(email, DEMO_PASSWORD) for role, email in ROLE_EMAILS.items()}


# ---------------------------------------------------------------------------
# 1. Public Map Privacy & Anon Access
# ---------------------------------------------------------------------------

def test_anon_public_map_has_no_pii_and_blocks_private_tables():
    # public_incidents should be readable and expose only sanitized columns
    r = httpx.get(f"{SUPABASE_URL}/rest/v1/public_incidents?select=*", headers=base_headers(), timeout=15.0)
    assert r.status_code == 200, r.text
    rows = r.json()
    allowed_cols = {"id", "type", "title", "severity", "lat", "lng", "status", "priority_label", "created_at"}
    for row in rows:
        assert set(row.keys()).issubset(allowed_cols), f"Unexpected column leaked: {set(row.keys()) - allowed_cols}"
        assert "reporter_id" not in row
        assert "description" not in row

    # Private tables must not return rows to anon
    for table in ("incidents", "units", "dispatches", "profiles"):
        resp = httpx.get(f"{SUPABASE_URL}/rest/v1/{table}?select=*&limit=5", headers=base_headers(), timeout=15.0)
        assert resp.status_code in (401, 403) or resp.json() == [], f"Anon leaked data from {table}: {resp.text}"


# ---------------------------------------------------------------------------
# 2. Privilege Escalation & 5-Role RLS Matrix
# ---------------------------------------------------------------------------

def test_citizen_cannot_escalate_own_role(tokens):
    token, uid = tokens["citizen"]
    r = httpx.patch(
        f"{SUPABASE_URL}/rest/v1/profiles?id=eq.{uid}",
        headers={**base_headers(token), "Prefer": "return=representation"},
        json={"role": "admin"},
        timeout=15.0,
    )
    # RLS blocks update: either 403 or 200 with empty updated row list
    if r.status_code == 200:
        assert r.json() == [], f"Privilege escalation succeeded! {r.text}"

    # Confirm role is still citizen
    check = httpx.get(f"{SUPABASE_URL}/rest/v1/profiles?id=eq.{uid}&select=role", headers=base_headers(token), timeout=15.0)
    assert check.status_code == 200
    assert check.json()[0]["role"] == "citizen"


def test_citizen_cannot_read_staff_tables_or_call_ops_rpcs(tokens):
    token, uid = tokens["citizen"]
    for table in ("units", "dispatches", "incident_events", "inventory_items"):
        r = httpx.get(f"{SUPABASE_URL}/rest/v1/{table}?select=*&limit=5", headers=base_headers(token), timeout=15.0)
        assert r.status_code in (401, 403) or r.json() == [], f"Citizen read {table}: {r.text}"

    # Citizen cannot see other users' incidents (only reporter_id == uid)
    r = httpx.get(f"{SUPABASE_URL}/rest/v1/incidents?select=id,reporter_id", headers=base_headers(token), timeout=15.0)
    assert r.status_code == 200
    for row in r.json():
        assert row["reporter_id"] == uid

    # Citizen cannot invoke ops-only RPCs
    fake_id = str(uuid.uuid4())
    for fn, payload in (
        ("set_incident_status", {"p_incident": fake_id, "p_status": "verified"}),
        ("confirm_dispatch", {"p_incident": fake_id, "p_unit": fake_id}),
        ("suggest_units", {"p_incident": fake_id}),
    ):
        resp = httpx.post(f"{SUPABASE_URL}/rest/v1/rpc/{fn}", headers=base_headers(token), json=payload, timeout=15.0)
        assert resp.status_code >= 400, f"Citizen should not be allowed to call {fn}: {resp.text}"


def test_dispatcher_cannot_manage_user_roles(tokens):
    d_token, _ = tokens["dispatcher"]
    _, c_uid = tokens["citizen"]
    r = httpx.patch(
        f"{SUPABASE_URL}/rest/v1/profiles?id=eq.{c_uid}",
        headers={**base_headers(d_token), "Prefer": "return=representation"},
        json={"role": "admin"},
        timeout=15.0,
    )
    if r.status_code == 200:
        assert r.json() == [], f"Dispatcher should not update roles: {r.text}"


def test_facility_can_only_modify_assigned_center(tokens):
    f_token, f_uid = tokens["facility"]
    centers = httpx.get(f"{SUPABASE_URL}/rest/v1/evac_centers?select=id,name,manager_id,needs", headers=base_headers(f_token), timeout=15.0).json()
    other = next((c for c in centers if c.get("manager_id") != f_uid), None)
    assert other is not None, "Need at least one evac center not managed by facility@demo.ph"

    r = httpx.patch(
        f"{SUPABASE_URL}/rest/v1/evac_centers?id=eq.{other['id']}",
        headers={**base_headers(f_token), "Prefer": "return=representation"},
        json={"needs": "Unauthorized edit"},
        timeout=15.0,
    )
    if r.status_code == 200:
        assert r.json() == [], f"Facility user modified another center! {r.text}"


# ---------------------------------------------------------------------------
# 3. 10-Case Priority Scoring Sensitivity & Validation Constraints
# ---------------------------------------------------------------------------

def test_scoring_10_cases_and_constraints(tokens):
    c_token, c_uid = tokens["citizen"]
    a_token, _ = tokens["admin"]

    # Negative affected_count and out-of-range coordinates must be rejected by DB CHECK constraints
    bad_payloads = [
        {"reporter_id": c_uid, "type": "flood", "title": "[TEST] neg", "severity": 3, "affected_count": -5, "lat": 10.3, "lng": 123.9, "status": "reported"},
        {"reporter_id": c_uid, "type": "flood", "title": "[TEST] bad lat", "severity": 3, "affected_count": 10, "lat": 120.0, "lng": 123.9, "status": "reported"},
        {"reporter_id": c_uid, "type": "flood", "title": "[TEST] bad lng", "severity": 3, "affected_count": 10, "lat": 10.3, "lng": 200.0, "status": "reported"},
    ]
    for bad in bad_payloads:
        r = httpx.post(f"{SUPABASE_URL}/rest/v1/incidents", headers=base_headers(c_token), json=bad, timeout=15.0)
        assert r.status_code >= 400, f"Invalid incident accepted: {bad} -> {r.text}"

    # 10 hand-crafted test cases verifying deterministic scores and ranking order
    cases = [
        # (name, type, severity, affected, vulnerable, expected_score, expected_label)
        ("catastrophic_quake", "earthquake", 5, 500, True, 103, "critical"),
        ("major_fire_vuln", "fire", 5, 125, True, 103, "critical"),
        ("severe_flood_vuln", "flood", 5, 100, True, 95, "critical"),
        ("extreme_affected_cap", "flood", 4, 99999, False, 78, "high"),
        ("landslide_vuln", "landslide", 4, 50, True, 74, "high"),
        ("typhoon_mod", "typhoon", 3, 60, True, 63, "high"),
        ("medical_vuln_zero_aff", "medical", 3, 0, True, 50, "medium"),
        ("flood_mod_no_vuln", "flood", 3, 25, False, 46, "medium"),
        ("other_minor_zero", "other", 1, 0, False, 12, "low"),
        ("fire_minor_few", "fire", 1, 4, False, 20, "low"),
    ]
    created_ids: list[str] = []
    try:
        results = []
        for name, itype, sev, aff, vuln, exp_score, exp_label in cases:
            r = httpx.post(
                f"{SUPABASE_URL}/rest/v1/incidents",
                headers={**base_headers(c_token), "Prefer": "return=representation"},
                json={
                    "reporter_id": c_uid,
                    "type": itype,
                    "title": f"[TEST] {name}",
                    "severity": sev,
                    "affected_count": aff,
                    "has_vulnerable": vuln,
                    "lat": 10.3157,
                    "lng": 123.8854,
                    "status": "reported",
                },
                timeout=15.0,
            )
            assert r.status_code in (200, 201), f"Failed creating {name}: {r.text}"
            inc = r.json()[0]
            created_ids.append(inc["id"])
            assert inc["priority_score"] == exp_score, f"{name}: got {inc['priority_score']}, expected {exp_score}"
            assert inc["priority_label"] == exp_label, f"{name}: got {inc['priority_label']}, expected {exp_label}"
            results.append((name, inc["priority_score"]))

        # Verify catastrophic quake ranks strictly above minor incidents
        scores = dict(results)
        assert scores["catastrophic_quake"] > scores["severe_flood_vuln"] > scores["landslide_vuln"] > scores["flood_mod_no_vuln"] > scores["other_minor_zero"]
    finally:
        for inc_id in created_ids:
            httpx.delete(f"{SUPABASE_URL}/rest/v1/incidents?id=eq.{inc_id}", headers=base_headers(a_token), timeout=15.0)


# ---------------------------------------------------------------------------
# 4. Dispatch Ranking, Invalid State Transition & Concurrency Race Test
# ---------------------------------------------------------------------------

def test_dispatch_ranking_transitions_and_race_condition(tokens):
    d_token, d_uid = tokens["dispatcher"]
    a_token, _ = tokens["admin"]

    # Create a fire incident right next to Vicente Sotto (Ambulance 1, medical only)
    # Fire Truck 1 is farther away but HAS 'fire' capability -> must rank above Ambulance 1!
    r = httpx.post(
        f"{SUPABASE_URL}/rest/v1/incidents",
        headers={**base_headers(d_token), "Prefer": "return=representation"},
        json={
            "reporter_id": d_uid,
            "type": "fire",
            "title": "[TEST] Dispatch race fire",
            "severity": 4,
            "affected_count": 20,
            "has_vulnerable": False,
            "lat": 10.3000,
            "lng": 123.8900,
            "status": "reported",
        },
        timeout=15.0,
    )
    assert r.status_code in (200, 201), r.text
    inc_id = r.json()[0]["id"]
    dispatch_id: str | None = None

    try:
        # 1. Ranking check: capability_match=True must come before capability_match=False
        sugg = httpx.post(
            f"{SUPABASE_URL}/rest/v1/rpc/suggest_units",
            headers=base_headers(d_token),
            json={"p_incident": inc_id, "p_limit": 5},
            timeout=15.0,
        )
        assert sugg.status_code == 200, sugg.text
        suggestions = sugg.json()
        assert len(suggestions) >= 1, "No available units for dispatch test"
        top_unit = suggestions[0]
        assert top_unit["capability_match"] is True, f"Top suggested unit should match capability: {suggestions}"

        # 2. Race condition: two simultaneous confirm_dispatch calls for the same unit
        async def race():
            async with httpx.AsyncClient(timeout=15.0) as client:
                req1 = client.post(
                    f"{SUPABASE_URL}/rest/v1/rpc/confirm_dispatch",
                    headers=base_headers(d_token),
                    json={"p_incident": inc_id, "p_unit": top_unit["unit_id"]},
                )
                req2 = client.post(
                    f"{SUPABASE_URL}/rest/v1/rpc/confirm_dispatch",
                    headers=base_headers(a_token),
                    json={"p_incident": inc_id, "p_unit": top_unit["unit_id"]},
                )
                return await asyncio.gather(req1, req2)

        res1, res2 = asyncio.run(race())
        statuses = sorted([res1.status_code, res2.status_code])
        assert statuses[0] == 200 and statuses[1] >= 400, f"Expected 1 win + 1 conflict, got {res1.status_code} ({res1.text}) and {res2.status_code} ({res2.text})"
        winner = res1 if res1.status_code == 200 else res2
        dispatch_id = winner.json()

        # 3. Invalid state transition: confirmed -> completed must fail
        bad_trans = httpx.post(
            f"{SUPABASE_URL}/rest/v1/rpc/advance_dispatch",
            headers=base_headers(d_token),
            json={"p_dispatch": dispatch_id, "p_status": "completed"},
            timeout=15.0,
        )
        assert bad_trans.status_code >= 400, f"Invalid transition should fail: {bad_trans.text}"

        # Cancel cleanly so unit returns to available
        cancel = httpx.post(
            f"{SUPABASE_URL}/rest/v1/rpc/advance_dispatch",
            headers=base_headers(d_token),
            json={"p_dispatch": dispatch_id, "p_status": "cancelled"},
            timeout=15.0,
        )
        assert cancel.status_code in (200, 204), cancel.text
    finally:
        httpx.delete(f"{SUPABASE_URL}/rest/v1/incidents?id=eq.{inc_id}", headers=base_headers(a_token), timeout=15.0)


# ---------------------------------------------------------------------------
# 5. Evacuation Centers: Check-In/Out, Auto-'full', & Nearest Open Lookup
# ---------------------------------------------------------------------------

def test_evac_checkin_out_and_nearest_open(tokens):
    f_token, f_uid = tokens["facility"]
    centers = httpx.get(
        f"{SUPABASE_URL}/rest/v1/evac_centers?select=id,name,capacity,occupancy,status,manager_id",
        headers=base_headers(f_token),
        timeout=15.0,
    ).json()
    mine = next((c for c in centers if c.get("manager_id") == f_uid), None)
    assert mine is not None, "facility@demo.ph should manage Cebu City Sports Center (run 005_hardening.sql)"

    # Check in 1, then check out 1 (restores state cleanly)
    r_in = httpx.post(
        f"{SUPABASE_URL}/rest/v1/rpc/evac_checkin_out",
        headers=base_headers(f_token),
        json={"p_center": mine["id"], "p_delta": 1},
        timeout=15.0,
    )
    assert r_in.status_code == 200, r_in.text
    assert r_in.json()["occupancy"] == mine["occupancy"] + 1

    # Exceeding capacity must fail
    r_over = httpx.post(
        f"{SUPABASE_URL}/rest/v1/rpc/evac_checkin_out",
        headers=base_headers(f_token),
        json={"p_center": mine["id"], "p_delta": mine["capacity"] + 10},
        timeout=15.0,
    )
    assert r_over.status_code >= 400, f"Over-capacity check-in should fail: {r_over.text}"

    # Restore occupancy
    r_out = httpx.post(
        f"{SUPABASE_URL}/rest/v1/rpc/evac_checkin_out",
        headers=base_headers(f_token),
        json={"p_center": mine["id"], "p_delta": -1},
        timeout=15.0,
    )
    assert r_out.status_code == 200, r_out.text

    # Nearest open center PostGIS RPC works for anon as well
    nearest = httpx.post(
        f"{SUPABASE_URL}/rest/v1/rpc/nearest_open_evac_centers",
        headers=base_headers(),
        json={"p_lat": 10.3157, "p_lng": 123.8854, "p_limit": 3},
        timeout=15.0,
    )
    assert nearest.status_code == 200, nearest.text
    assert len(nearest.json()) >= 1


# ---------------------------------------------------------------------------
# 6. Comms Hub Audience RLS (F7) & Simulation Isolation (F11)
# ---------------------------------------------------------------------------

def test_comms_rls_enforces_announcement_audience(tokens):
    c_token, c_uid = tokens["citizen"]
    d_token, d_uid = tokens["dispatcher"]
    a_token, _ = tokens["admin"]

    # Citizen cannot post a public announcement or staff message
    bad_ann = httpx.post(
        f"{SUPABASE_URL}/rest/v1/messages",
        headers=base_headers(c_token),
        json={"sender_id": c_uid, "body": "[TEST] fake alert", "is_announcement": True},
        timeout=15.0,
    )
    assert bad_ann.status_code >= 400, f"Citizen should not post announcement: {bad_ann.text}"

    # Dispatcher posts an announcement AND a private staff message
    r_ann = httpx.post(
        f"{SUPABASE_URL}/rest/v1/messages",
        headers={**base_headers(d_token), "Prefer": "return=representation"},
        json={"sender_id": d_uid, "body": "[TEST] Official flood advisory", "is_announcement": True},
        timeout=15.0,
    )
    assert r_ann.status_code in (200, 201), r_ann.text
    ann_id = r_ann.json()[0]["id"]

    r_staff = httpx.post(
        f"{SUPABASE_URL}/rest/v1/messages",
        headers={**base_headers(d_token), "Prefer": "return=representation"},
        json={"sender_id": d_uid, "body": "[TEST] Internal staff note", "is_announcement": False},
        timeout=15.0,
    )
    assert r_staff.status_code in (200, 201), r_staff.text
    staff_id = r_staff.json()[0]["id"]

    try:
        # Citizen reads messages: must see announcement, must NOT see staff note
        seen = httpx.get(
            f"{SUPABASE_URL}/rest/v1/messages?id=in.({ann_id},{staff_id})&select=id,is_announcement",
            headers=base_headers(c_token),
            timeout=15.0,
        ).json()
        seen_ids = {m["id"] for m in seen}
        assert ann_id in seen_ids
        assert staff_id not in seen_ids, "Citizen leaked internal staff message!"
    finally:
        httpx.delete(f"{SUPABASE_URL}/rest/v1/messages?id=eq.{ann_id}", headers=base_headers(a_token), timeout=15.0)
        httpx.delete(f"{SUPABASE_URL}/rest/v1/messages?id=eq.{staff_id}", headers=base_headers(a_token), timeout=15.0)


def test_simulation_is_hidden_from_public_map_and_hotspots_work(tokens):
    d_token, _ = tokens["dispatcher"]
    c_token, _ = tokens["citizen"]

    # Citizen cannot run simulation
    bad_sim = httpx.post(
        f"{SUPABASE_URL}/rest/v1/rpc/run_simulation",
        headers=base_headers(c_token),
        json={"p_count": 5},
        timeout=15.0,
    )
    assert bad_sim.status_code >= 400

    try:
        r_sim = httpx.post(
            f"{SUPABASE_URL}/rest/v1/rpc/run_simulation",
            headers=base_headers(d_token),
            json={"p_count": 10},
            timeout=15.0,
        )
        assert r_sim.status_code == 200, r_sim.text
        assert r_sim.json() == 10

        # Public map must NOT expose any [SIM] incidents
        pub = httpx.get(f"{SUPABASE_URL}/rest/v1/public_incidents?select=title", headers=base_headers(), timeout=15.0).json()
        assert not any(row["title"].startswith("[SIM]") for row in pub), "Simulated incident leaked to public_incidents!"

        # Hotspots RPC returns rows for staff
        hs = httpx.post(
            f"{SUPABASE_URL}/rest/v1/rpc/get_hotspots",
            headers=base_headers(d_token),
            json={"p_limit": 5},
            timeout=15.0,
        )
        assert hs.status_code == 200, hs.text
        assert len(hs.json()) >= 1
    finally:
        httpx.post(f"{SUPABASE_URL}/rest/v1/rpc/clear_simulation", headers=base_headers(d_token), json={}, timeout=15.0)


