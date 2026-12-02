// CrisisGrid 100-VU load test for public advisory map & PostGIS nearest-evac RPC.
// Run:
//   SUPABASE_URL="https://YOUR_PROJECT.supabase.co" \
//   SUPABASE_ANON_KEY="YOUR_PUBLISHABLE_KEY" \
//   k6 run tests/load/k6_crisisgrid.js
import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  stages: [
    { duration: '15s', target: 50 },
    { duration: '30s', target: 100 },
    { duration: '15s', target: 0 },
  ],
  thresholds: {
    http_req_failed: ['rate<0.01'],
    http_req_duration: ['p(95)<500'],
  },
};

const BASE = (__ENV.SUPABASE_URL || '').replace(/\/$/, '');
const KEY = __ENV.SUPABASE_ANON_KEY || '';
const HEADERS = { apikey: KEY, 'Content-Type': 'application/json' };

export default function () {
  const pub = http.get(`${BASE}/rest/v1/public_incidents?select=*`, { headers: HEADERS });
  check(pub, { 'public_incidents 200': r => r.status === 200 });

  const evac = http.post(
    `${BASE}/rest/v1/rpc/nearest_open_evac_centers`,
    JSON.stringify({ p_lat: 10.3157, p_lng: 123.8854, p_limit: 5 }),
    { headers: HEADERS }
  );
  check(evac, { 'nearest_open_evac_centers 200': r => r.status === 200 });

  sleep(1);
}
