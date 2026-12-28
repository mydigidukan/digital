-- MYDIGI Dukan migration 011: authenticated table grants + recursion-free delivery RLS
-- Run once in Supabase SQL Editor after migrations 001-010.
-- These SQL grants do NOT bypass RLS; existing tenant/admin policies remain in force.

-- Browser client needs SQL privileges in addition to RLS policies.
grant usage on schema public to authenticated;

grant select, update on public.profiles to authenticated;
grant select, insert, update, delete on public.shops to authenticated;
grant select on public.shop_members to authenticated;
grant select, insert, update, delete on public.categories to authenticated;
grant select, insert, update, delete on public.products to authenticated;
grant select, insert, update, delete on public.orders to authenticated;
grant select, insert, update on public.order_items to authenticated;
grant select on public.delivery_partners to authenticated;
grant select on public.delivery_assignments to authenticated;
grant select on public.cod_collections to authenticated;
grant select on public.subscription_plans to authenticated;
grant select on public.shop_subscriptions to authenticated;

-- Migration 008 previously made the orders policy query delivery_assignments.
-- The delivery_assignments policy itself queries orders, causing infinite RLS recursion.
-- This SECURITY DEFINER helper checks assignment ownership without re-entering RLS.
create or replace function public.is_assigned_delivery_partner_order(target_order uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.delivery_assignments da
    join public.delivery_partners dp on dp.id = da.partner_id
    where da.order_id = target_order
      and dp.user_id = auth.uid()
      and dp.is_active = true
  );
$$;

revoke all on function public.is_assigned_delivery_partner_order(uuid) from public, anon;
grant execute on function public.is_assigned_delivery_partner_order(uuid) to authenticated;

drop policy if exists "assigned delivery partner reads order" on public.orders;
create policy "assigned delivery partner reads order"
on public.orders for select
using (public.is_assigned_delivery_partner_order(id));

drop policy if exists "assigned delivery partner reads order items" on public.order_items;
create policy "assigned delivery partner reads order items"
on public.order_items for select
using (public.is_assigned_delivery_partner_order(order_id));

-- Keep delivery assignment visibility limited to assigned partner, shop managers, and admin.
drop policy if exists "delivery assignment partner shop or admin read" on public.delivery_assignments;
create policy "delivery assignment partner shop or admin read"
on public.delivery_assignments for select
using (
  public.is_super_admin()
  or exists (
    select 1 from public.delivery_partners dp
    where dp.id = partner_id and dp.user_id = auth.uid() and dp.is_active
  )
  or exists (
    select 1 from public.orders o
    where o.id = order_id and public.can_manage_shop(o.shop_id)
  )
);

-- Verify expected grants and helper function are present.
select
  has_table_privilege('authenticated','public.shops','select') as authenticated_can_select_shops,
  has_table_privilege('authenticated','public.orders','select') as authenticated_can_select_orders,
  has_function_privilege('authenticated','public.is_assigned_delivery_partner_order(uuid)','execute') as helper_executable;
