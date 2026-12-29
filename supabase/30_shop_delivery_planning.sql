-- MYDIGI Dukan migration 030: shop-managed delivery planning
-- Run after migration 029. Shop owners manage delivery personnel and schedules
-- only for their own shop-managed customer orders. MYDIGI-managed delivery is unchanged.

create table if not exists public.shop_delivery_people (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  display_name text not null,
  phone text not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint shop_delivery_people_name_check check (length(trim(display_name)) > 0),
  constraint shop_delivery_people_phone_check check (length(trim(phone)) > 0)
);
create index if not exists shop_delivery_people_shop_idx
  on public.shop_delivery_people(shop_id,is_active,display_name);

create table if not exists public.shop_delivery_assignments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders(id) on delete cascade,
  shop_id uuid not null references public.shops(id) on delete cascade,
  delivery_person_id uuid not null references public.shop_delivery_people(id),
  scheduled_for timestamptz not null,
  status text not null default 'scheduled'
    check(status in ('scheduled','picked_up','delivered','cancelled')),
  note text,
  assigned_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists shop_delivery_assignments_shop_idx
  on public.shop_delivery_assignments(shop_id,status,scheduled_for);
create index if not exists shop_delivery_assignments_person_idx
  on public.shop_delivery_assignments(delivery_person_id,status,scheduled_for);

alter table public.shop_delivery_people enable row level security;
alter table public.shop_delivery_assignments enable row level security;
revoke all on public.shop_delivery_people,public.shop_delivery_assignments from anon,authenticated;
grant select on public.shop_delivery_people,public.shop_delivery_assignments to authenticated;

drop policy if exists "shop delivery people owner read" on public.shop_delivery_people;
create policy "shop delivery people owner read" on public.shop_delivery_people
for select to authenticated using (public.can_manage_shop(shop_id) or public.is_super_admin());
drop policy if exists "shop delivery assignments owner read" on public.shop_delivery_assignments;
create policy "shop delivery assignments owner read" on public.shop_delivery_assignments
for select to authenticated using (public.can_manage_shop(shop_id) or public.is_super_admin());

create or replace function public.shop_add_delivery_person(
  p_shop_id uuid,p_display_name text,p_phone text
) returns uuid language plpgsql security definer set search_path=public
as $$
declare v_id uuid;
begin
  if not public.can_manage_shop(p_shop_id) then raise exception 'You cannot manage this shop'; end if;
  if nullif(trim(p_display_name),'') is null or nullif(trim(p_phone),'') is null then
    raise exception 'Delivery person name and phone are required';
  end if;
  insert into public.shop_delivery_people(shop_id,display_name,phone)
  values(p_shop_id,trim(p_display_name),trim(p_phone))
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.shop_assign_delivery(
  p_order_id uuid,p_delivery_person_id uuid,p_scheduled_for timestamptz
) returns uuid language plpgsql security definer set search_path=public
as $$
declare v_order public.orders%rowtype; v_id uuid;
begin
  select * into v_order from public.orders where id=p_order_id for update;
  if not found then raise exception 'Order not found'; end if;
  if not public.can_manage_shop(v_order.shop_id) then raise exception 'You cannot manage this shop'; end if;
  if v_order.fulfilment_type <> 'delivery' or v_order.delivery_control <> 'shop' then
    raise exception 'Only shop-managed delivery orders can be scheduled here';
  end if;
  if v_order.order_status not in ('accepted','preparing','ready') then
    raise exception 'Accept the order before scheduling delivery';
  end if;
  if p_scheduled_for is null or p_scheduled_for < now() - interval '5 minutes' then
    raise exception 'Choose a valid future delivery time';
  end if;
  if not exists(select 1 from public.shop_delivery_people
    where id=p_delivery_person_id and shop_id=v_order.shop_id and is_active) then
    raise exception 'This delivery person is not active for your shop';
  end if;
  insert into public.shop_delivery_assignments(order_id,shop_id,delivery_person_id,scheduled_for,assigned_by,status)
  values(p_order_id,v_order.shop_id,p_delivery_person_id,p_scheduled_for,auth.uid(),'scheduled')
  on conflict(order_id) do update set
    delivery_person_id=excluded.delivery_person_id,
    scheduled_for=excluded.scheduled_for,
    assigned_by=excluded.assigned_by,
    status='scheduled',
    updated_at=now()
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.shop_update_delivery_status(
  p_assignment_id uuid,p_new_status text
) returns boolean language plpgsql security definer set search_path=public
as $$
declare v_assignment public.shop_delivery_assignments%rowtype;
begin
  select * into v_assignment from public.shop_delivery_assignments
  where id=p_assignment_id for update;
  if not found then raise exception 'Delivery plan not found'; end if;
  if not public.can_manage_shop(v_assignment.shop_id) then raise exception 'You cannot manage this shop'; end if;
  if p_new_status not in ('picked_up','delivered','cancelled') then
    raise exception 'Invalid delivery status';
  end if;
  if p_new_status='picked_up' then
    if v_assignment.status <> 'scheduled' then raise exception 'Delivery is not awaiting pickup'; end if;
    update public.orders set order_status='dispatched',updated_at=now()
    where id=v_assignment.order_id and shop_id=v_assignment.shop_id
      and order_status='ready' and delivery_control='shop' and fulfilment_type='delivery';
    if not found then raise exception 'Mark the order ready before pickup'; end if;
  elsif p_new_status='delivered' then
    if v_assignment.status <> 'picked_up' then raise exception 'Confirm pickup before delivery'; end if;
    update public.orders set order_status='delivered',updated_at=now()
    where id=v_assignment.order_id and shop_id=v_assignment.shop_id
      and order_status='dispatched' and delivery_control='shop' and fulfilment_type='delivery';
    if not found then raise exception 'Order is not awaiting delivery completion'; end if;
  elsif p_new_status='cancelled' then
    if v_assignment.status not in ('scheduled') then raise exception 'Only a scheduled delivery can be cancelled'; end if;
  end if;
  update public.shop_delivery_assignments set status=p_new_status,updated_at=now()
  where id=p_assignment_id;
  return true;
end;
$$;

revoke all on function public.shop_add_delivery_person(uuid,text,text) from public,anon;
grant execute on function public.shop_add_delivery_person(uuid,text,text) to authenticated;
revoke all on function public.shop_assign_delivery(uuid,uuid,timestamptz) from public,anon;
grant execute on function public.shop_assign_delivery(uuid,uuid,timestamptz) to authenticated;
revoke all on function public.shop_update_delivery_status(uuid,text) from public,anon;
grant execute on function public.shop_update_delivery_status(uuid,text) to authenticated;

select
  to_regclass('public.shop_delivery_people') is not null as shop_delivery_people_ready,
  to_regclass('public.shop_delivery_assignments') is not null as shop_delivery_assignments_ready,
  has_function_privilege('authenticated','public.shop_add_delivery_person(uuid,text,text)','execute') as add_delivery_person_rpc_ready,
  has_function_privilege('authenticated','public.shop_assign_delivery(uuid,uuid,timestamptz)','execute') as shop_assign_delivery_rpc_ready,
  has_function_privilege('authenticated','public.shop_update_delivery_status(uuid,text)','execute') as shop_delivery_status_rpc_ready;
