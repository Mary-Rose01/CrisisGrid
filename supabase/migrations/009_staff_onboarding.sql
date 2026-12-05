-- 009_staff_onboarding.sql: Secure worker (Responder/Dispatcher/Facility) signup & Admin approval workflow.
-- Workers request a staff role on /register; PostgreSQL always creates them as 'citizen' with
-- approval_status = 'pending' until an Admin approves or rejects via review_staff_request().

-- 1. Extend profiles with staff onboarding request columns
alter table profiles
  add column if not exists requested_role user_role,
  add column if not exists requested_agency_id uuid references agencies(id),
  add column if not exists request_note text,
  add column if not exists approval_status text not null default 'none'
    check (approval_status in ('none', 'pending', 'approved', 'rejected'));

-- 2. Allow unauthenticated /register page to populate the Agencies dropdown
drop policy if exists agencies_public_read on agencies;
create policy agencies_public_read on agencies for select to anon using (true);
grant select on agencies to anon;

-- 3. Update handle_new_user() trigger: ALWAYS assign role='citizen', record safe staff requests
create or replace function handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  req_role_text text;
  req_role user_role := null;
  req_agency_text text;
  req_agency uuid := null;
  req_note text;
  app_status text := 'none';
begin
  req_role_text := nullif(trim(coalesce(new.raw_user_meta_data->>'requested_role', '')), '');
  -- Only responder, dispatcher, and facility can be self-requested (never admin)
  if req_role_text in ('responder', 'dispatcher', 'facility') then
    req_role := req_role_text::user_role;
    app_status := 'pending';
  end if;

  req_agency_text := nullif(trim(coalesce(new.raw_user_meta_data->>'requested_agency_id', '')), '');
  if req_agency_text is not null and req_agency_text ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    select id into req_agency from agencies where id = req_agency_text::uuid;
  end if;

  req_note := nullif(left(trim(coalesce(new.raw_user_meta_data->>'request_note', '')), 200), '');

  insert into profiles(id, full_name, role, requested_role, requested_agency_id, request_note, approval_status)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name', ''),
    'citizen',
    req_role,
    req_agency,
    req_note,
    app_status
  );
  return new;
end $$;

-- 4. Admin-only RPC to approve or reject pending staff role requests
create or replace function review_staff_request(
  p_user uuid,
  p_decision text,
  p_role user_role default null,
  p_agency uuid default null
) returns void
language plpgsql security definer set search_path = public as $$
declare
  prof profiles;
  target_role user_role;
  target_agency uuid;
begin
  if auth_role() <> 'admin' then
    raise exception 'not allowed';
  end if;

  if p_decision not in ('approved', 'rejected') then
    raise exception 'decision must be approved or rejected';
  end if;

  select * into prof from profiles where id = p_user for update;
  if not found then
    raise exception 'profile not found';
  end if;

  if p_decision = 'approved' then
    target_role := coalesce(p_role, prof.requested_role, prof.role);
    target_agency := coalesce(p_agency, prof.requested_agency_id, prof.agency_id);

    update profiles
    set role = target_role,
        agency_id = target_agency,
        approval_status = 'approved',
        requested_role = null,
        requested_agency_id = null
    where id = p_user;
  else
    update profiles
    set approval_status = 'rejected',
        requested_role = null,
        requested_agency_id = null
    where id = p_user;
  end if;
end $$;

grant execute on function review_staff_request(uuid, text, user_role, uuid) to authenticated;
