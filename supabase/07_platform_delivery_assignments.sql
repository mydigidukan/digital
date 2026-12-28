-- MYDIGI Dukan migration 007: MYDIGI-controlled delivery assignment foundation
-- Run after migrations 001–006.
create table if not exists public.delivery_partners (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references public.profiles(id) on delete cascade,
  display_name text not null,
  phone text not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.delivery_assignments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders(id) on delete cascade,
  partner_id uuid not null references public.delivery_partners(id),
  assigned_by uuid not null references public.profiles(id),
  status text not null default 'assigned'
    check(status in ('assigned','accepted','picked_up','delivered','declined','cancelled')),
  assigned_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists delivery_assignments_partner_idx
  on public.delivery_assignments(partner_id,assigned_at desc);

alter table public.delivery_partners enable row level security;
alter table public.delivery_assignments enable row level security;

create policy "delivery partner self or admin read"
on public.delivery_partners for select
using (user_id=auth.uid() or public.is_super_admin());

create policy "delivery partner admin manage"
on public.delivery_partners for all
using (public.is_super_admin())
with check (public.is_super_admin());

create policy "delivery assignment partner shop or admin read"
on public.delivery_assignments for select
using (
  public.is_super_admin()
  or exists(select 1 from public.delivery_partners dp
            where dp.id=partner_id and dp.user_id=auth.uid())
  or exists(select 1 from public.orders o
            where o.id=order_id and public.can_manage_shop(o.shop_id))
);

revoke all on public.delivery_partners from anon,authenticated;
grant select on public.delivery_partners to authenticated;
revoke all on public.delivery_assignments from anon,authenticated;
grant select on public.delivery_assignments to authenticated;

create or replace function public.admin_create_delivery_partner(
  p_user_id uuid,
  p_display_name text,
  p_phone text
) returns uuid
language plpgsql
security definer
set search_path=public
as $$
declare v_id uuid;
begin
  if not public.is_super_admin() then
    raise exception 'Only MYDIGI Super Admin can register delivery partners';
  end if;
  if nullif(trim(p_display_name),'') is null or nullif(trim(p_phone),'') is null then
    raise exception 'Partner name and phone are required';
  end if;
  if not exists(select 1 from public.profiles where id=p_user_id) then
    raise exception 'Create the partner login account first';
  end if;
  insert into public.delivery_partners(user_id,display_name,phone)
  values(p_user_id,trim(p_display_name),trim(p_phone))
  on conflict(user_id) do update
    set display_name=excluded.display_name,phone=excluded.phone,is_active=true
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.admin_assign_delivery_partner(
  p_order_id uuid,
  p_partner_id uuid
) returns uuid
language plpgsql
security definer
set search_path=public
as $$
declare
  v_order public.orders%rowtype;
  v_assignment uuid;
begin
  if not public.is_super_admin() then
    raise exception 'Only MYDIGI Super Admin can assign platform delivery';
  end if;

  select * into v_order from public.orders where id=p_order_id for update;
  if not found then raise exception 'Order not found'; end if;
  if v_order.delivery_control <> 'mydigi' or v_order.fulfilment_type <> 'delivery' then
    raise exception 'This order is not assigned to MYDIGI delivery';
  end if;
  if v_order.order_status <> 'ready' then
    raise exception 'Shop must mark the order ready before dispatch assignment';
  end if;
  if not exists(select 1 from public.delivery_partners
                where id=p_partner_id and is_active) then
    raise exception 'Delivery partner is unavailable';
  end if;

  insert into public.delivery_assignments(order_id,partner_id,assigned_by)
  values(p_order_id,p_partner_id,auth.uid())
  on conflict(order_id) do update
    set partner_id=excluded.partner_id,
        assigned_by=excluded.assigned_by,
        status='assigned',
        assigned_at=now(),
        updated_at=now()
  returning id into v_assignment;

  return v_assignment;
end;
$$;

create or replace function public.delivery_partner_update_assignment(
  p_assignment_id uuid,
  p_new_status text
) returns boolean
language plpgsql
security definer
set search_path=public
as $$
declare
  v_assignment public.delivery_assignments%rowtype;
  v_partner public.delivery_partners%rowtype;
  v_next_order_status text;
begin
  select * into v_assignment from public.delivery_assignments
  where id=p_assignment_id for update;
  if not found then raise exception 'Delivery assignment not found'; end if;

  select * into v_partner from public.delivery_partners
  where id=v_assignment.partner_id and user_id=auth.uid() and is_active;
  if not found then raise exception 'Not authorized for this delivery assignment'; end if;

  if p_new_status not in ('accepted','picked_up','delivered','declined') then
    raise exception 'Invalid delivery update';
  end if;

  if not (
    (v_assignment.status='assigned' and p_new_status in ('accepted','declined'))
    or (v_assignment.status='accepted' and p_new_status='picked_up')
    or (v_assignment.status='picked_up' and p_new_status='delivered')
  ) then
    raise exception 'Invalid delivery status transition';
  end if;

  update public.delivery_assignments
  set status=p_new_status,updated_at=now()
  where id=p_assignment_id;

  if p_new_status='picked_up' then
    update public.orders set order_status='dispatched',updated_at=now()
    where id=v_assignment.order_id and order_status='ready';
    if not found then raise exception 'Order is not ready for pickup'; end if;
  elsif p_new_status='delivered' then
    update public.orders set order_status='delivered',updated_at=now()
    where id=v_assignment.order_id and order_status='dispatched';
    if not found then raise exception 'Order is not dispatched'; end if;
  end if;

  return true;
end;
$$;

revoke all on function public.admin_create_delivery_partner(uuid,text,text) from public,anon;
grant execute on function public.admin_create_delivery_partner(uuid,text,text) to authenticated;
revoke all on function public.admin_assign_delivery_partner(uuid,uuid) from public,anon;
grant execute on function public.admin_assign_delivery_partner(uuid,uuid) to authenticated;
revoke all on function public.delivery_partner_update_assignment(uuid,text) from public,anon;
grant execute on function public.delivery_partner_update_assignment(uuid,text) to authenticated;
