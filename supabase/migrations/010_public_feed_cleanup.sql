-- Keep test/demo rows off the public map, and keep only genuinely active incidents.
create or replace view public_incidents as
  select id, type, title, severity, lat, lng, status, priority_label, created_at
  from incidents
  where status in ('verified','assigned','en_route','on_scene')
    and is_simulated = false
    and title !~* '^\s*\[test\]';
grant select on public_incidents to anon, authenticated;
