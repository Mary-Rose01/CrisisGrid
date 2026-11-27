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
