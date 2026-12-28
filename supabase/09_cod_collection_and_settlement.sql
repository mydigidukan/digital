-- MYDIGI Dukan migration 009: COD collection and shop settlement ledger
-- Run after migrations 001–008. Records cash custody only; it does not move money.
create table if not exists public.cod_collections (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders(id) on delete cascade,
  amount numeric(12,2) not null check (amount > 0),
  collector_user_id uuid not null references public.profiles(id),
  collector_role text not null check (collector_role in ('shop','delivery_partner')),
  settlement_status text not null check (settlement_status in ('pending_shop','settled_to_shop')),
  collected_at timestamptz not null default now(),
  settled_at timestamptz,
  note text,
  created_at timestamptz not null default now(),
  check ((settlement_status='pending_shop' and settled_at is null)
      or (settlement_status='settled_to_shop' and settled_at is not null))
);
create index if not exists cod_collections_status_idx
  on public.cod_collections(settlement_status, collected_at desc);
alter table public.cod_collections enable row level security;

drop policy if exists "COD collection visible to involved parties" on public.cod_collections;
create policy "COD collection visible to involved parties"
on public.cod_collections for select
using (
  public.is_super_admin()
  or exists(select 1 from public.orders o where o.id=order_id and
      (o.customer_id=auth.uid() or public.can_manage_shop(o.shop_id)))
  or exists(select 1 from public.delivery_assignments da
      join public.delivery_partners dp on dp.id=da.partner_id
      where da.order_id=cod_collections.order_id and dp.user_id=auth.uid())
);
revoke all on public.cod_collections from anon, authenticated;
grant select on public.cod_collections to authenticated;

create or replace function public.record_cod_collection(
  p_order_id uuid,
  p_amount numeric,
  p_note text default null
) returns uuid
language plpgsql
security definer
set search_path=public
as $$
declare
  v_order public.orders%rowtype;
  v_role text;
  v_assignment_status text;
  v_id uuid;
  v_settlement text;
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found then raise exception 'Order not found'; end if;
  if v_order.payment_method <> 'cod' then raise exception 'This order is not cash on delivery'; end if;
  if v_order.payment_status='paid' then raise exception 'COD is already marked as collected'; end if;
  if v_order.order_status <> 'delivered' then raise exception 'Mark the order delivered or collected before recording COD'; end if;
  if abs(coalesce(p_amount,0)-v_order.total)>0.005 then
    raise exception 'Collected amount must match the order total of %',v_order.total;
  end if;

  if public.can_manage_shop(v_order.shop_id) then
    if v_order.delivery_control='mydigi' and v_order.fulfilment_type='delivery' then
      raise exception 'For MYDIGI-controlled delivery, the assigned delivery partner must record COD collection';
    end if;
    v_role := 'shop';
    v_settlement := 'settled_to_shop';
  else
    select da.status into v_assignment_status
    from public.delivery_assignments da
    join public.delivery_partners dp on dp.id=da.partner_id
    where da.order_id=p_order_id and dp.user_id=auth.uid() and dp.is_active;
    if v_assignment_status is distinct from 'delivered' then
      raise exception 'Only the assigned delivery partner can record COD after delivery';
    end if;
    v_role := 'delivery_partner';
    v_settlement := 'pending_shop';
  end if;

  insert into public.cod_collections(order_id,amount,collector_user_id,collector_role,settlement_status,settled_at,note)
  values(p_order_id,v_order.total,auth.uid(),v_role,v_settlement,
    case when v_settlement='settled_to_shop' then now() else null end,
    nullif(trim(coalesce(p_note,'')),''))
  returning id into v_id;

  update public.orders set payment_status='paid',updated_at=now() where id=p_order_id;
  return v_id;
end;
$$;

create or replace function public.confirm_cod_settlement_to_shop(p_collection_id uuid)
returns boolean
language plpgsql
security definer
set search_path=public
as $$
declare v_order_id uuid; v_shop_id uuid;
begin
  select cc.order_id,o.shop_id into v_order_id,v_shop_id
  from public.cod_collections cc
  join public.orders o on o.id=cc.order_id
  where cc.id=p_collection_id and cc.settlement_status='pending_shop'
  for update of cc;
  if v_order_id is null then raise exception 'Pending COD settlement not found'; end if;
  if not public.can_manage_shop(v_shop_id) then
    raise exception 'Only the shop owner or authorised manager can confirm settlement';
  end if;
  update public.cod_collections
  set settlement_status='settled_to_shop',settled_at=now()
  where id=p_collection_id and settlement_status='pending_shop';
  return true;
end;
$$;

revoke all on function public.record_cod_collection(uuid,numeric,text) from public,anon;
grant execute on function public.record_cod_collection(uuid,numeric,text) to authenticated;
revoke all on function public.confirm_cod_settlement_to_shop(uuid) from public,anon;
grant execute on function public.confirm_cod_settlement_to_shop(uuid) to authenticated;
