-- 007_inventory_comms.sql (F6 & F7): atomic stock adjustments, inter-agency transfer
-- approval RPC with FOR UPDATE locks, integrity constraints, and messaging indexes.
-- Run after 006_evac_centers.sql. Safe to re-run.

do $$
begin
  alter table inventory_items add constraint inv_qty_nonneg check (quantity >= 0);
exception when duplicate_object then null;
end $$;

do $$
begin
  alter table inventory_requests add constraint invreq_qty_pos check (qty > 0);
exception when duplicate_object then null;
end $$;

create index if not exists idx_messages_incident_created on messages(incident_id, created_at);
create index if not exists idx_messages_announcement_created on messages(is_announcement, created_at desc);
create index if not exists idx_inv_items_agency on inventory_items(agency_id);

create or replace function adjust_inventory(p_item uuid, p_delta int)
returns inventory_items
language plpgsql security definer set search_path=public as $$
declare
  it inventory_items%rowtype;
  new_qty int;
begin
  select * into it from inventory_items where id = p_item for update;
  if not found then raise exception 'inventory item not found'; end if;

  if not (auth_role() = 'admin' or (auth_role() in ('dispatcher','facility') and it.agency_id = auth_agency())) then
    raise exception 'not allowed';
  end if;

  new_qty := it.quantity + p_delta;
  if new_qty < 0 then
    raise exception 'insufficient stock (available: %)', it.quantity;
  end if;

  update inventory_items
  set quantity = new_qty, updated_at = now()
  where id = p_item
  returning * into it;

  return it;
end $$;
grant execute on function adjust_inventory(uuid, int) to authenticated;

create or replace function resolve_inventory_request(p_request uuid, p_decision text)
returns inventory_requests
language plpgsql security definer set search_path=public as $$
declare
  req inventory_requests%rowtype;
  src inventory_items%rowtype;
  dst inventory_items%rowtype;
begin
  if not is_ops() then raise exception 'not allowed'; end if;
  if p_decision not in ('approved','rejected') then
    raise exception 'invalid decision: %', p_decision;
  end if;

  select * into req from inventory_requests where id = p_request for update;
  if not found then raise exception 'request not found'; end if;
  if req.status <> 'pending' then
    raise exception 'request already %', req.status;
  end if;

  if p_decision = 'approved' then
    select * into src from inventory_items
      where agency_id = req.from_agency_id and lower(name) = lower(req.item_name)
      for update;
    if not found then raise exception 'source agency does not stock %', req.item_name; end if;
    if src.quantity < req.qty then
      raise exception 'insufficient stock at source (available: %)', src.quantity;
    end if;

    update inventory_items set quantity = quantity - req.qty, updated_at = now() where id = src.id;

    select * into dst from inventory_items
      where agency_id = req.to_agency_id and lower(name) = lower(req.item_name)
      for update;
    if found then
      update inventory_items set quantity = quantity + req.qty, updated_at = now() where id = dst.id;
    else
      insert into inventory_items(agency_id, name, category, quantity, unit_label, low_threshold)
      values (req.to_agency_id, src.name, src.category, req.qty, src.unit_label, src.low_threshold);
    end if;
  end if;

  update inventory_requests set status = p_decision where id = p_request returning * into req;
  return req;
end $$;
grant execute on function resolve_inventory_request(uuid, text) to authenticated;
