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
