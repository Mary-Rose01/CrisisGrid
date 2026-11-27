-- 001b_grants.sql: newer Supabase projects do not auto-grant table privileges to API roles.
-- RLS policies still decide which rows are visible; these grants only let the roles reach the tables.
grant usage on schema public to anon, authenticated;

grant select, insert, update, delete on all tables in schema public to authenticated;
grant select on evac_centers to anon;
grant select on public_incidents to anon, authenticated;
grant execute on all functions in schema public to authenticated;
grant execute on function auth_role(), auth_agency(), is_staff(), is_ops() to anon;

-- also apply to future objects created by later migrations
alter default privileges in schema public grant select, insert, update, delete on tables to authenticated;
alter default privileges in schema public grant execute on functions to authenticated;
