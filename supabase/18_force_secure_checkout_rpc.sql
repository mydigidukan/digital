-- MYDIGI Dukan migration 018: force customer orders through the secure checkout RPC
-- Run after migration 017. Safe to re-run.
--
-- Direct INSERT grants and permissive RLS policies allowed clients to bypass
-- place_customer_order(), including its server-side price, stock and shop checks.
-- The SECURITY DEFINER checkout RPC remains executable by authenticated users.

revoke insert on table public.orders from anon, authenticated;
revoke insert on table public.order_items from anon, authenticated;

drop policy if exists "orders customer create" on public.orders;
drop policy if exists "order items customer create" on public.order_items;

-- Verify direct inserts are disabled and the old insert policies are absent.
select
  has_table_privilege('authenticated', 'public.orders', 'insert') as authenticated_can_insert_orders,
  has_table_privilege('authenticated', 'public.order_items', 'insert') as authenticated_can_insert_order_items,
  not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'orders'
      and policyname = 'orders customer create'
  ) as orders_insert_policy_removed,
  not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'order_items'
      and policyname = 'order items customer create'
  ) as order_items_insert_policy_removed,
  has_function_privilege(
    'authenticated',
    'public.place_customer_order(uuid,text,text,jsonb,text,text,text,jsonb)',
    'execute'
  ) as secure_checkout_rpc_executable;
