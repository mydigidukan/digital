-- MYDIGI Dukan migration 019: force order changes through validated RPCs
-- Run after migration 018. Safe to re-run.
--
-- Migration 011 granted broad UPDATE on orders and order_items. RLS limited
-- which rows could be changed, but did not limit which columns could be changed.
-- A shop manager could therefore alter protected order fields (totals, payment
-- state, customer/order ownership or delivery settings) directly from the client.
--
-- Current shop, delivery, COD and proof workflows use SECURITY DEFINER RPCs.
-- Revoke direct browser UPDATE privileges; those RPCs continue to work.

revoke update on table public.orders from anon, authenticated;
revoke update on table public.order_items from anon, authenticated;

select
  has_table_privilege('authenticated', 'public.orders', 'update') as authenticated_can_update_orders,
  has_table_privilege('authenticated', 'public.order_items', 'update') as authenticated_can_update_order_items,
  has_function_privilege('authenticated', 'public.shop_update_order_status(uuid,text)', 'execute') as shop_status_rpc_executable,
  has_function_privilege('authenticated', 'public.shop_accept_order(uuid)', 'execute') as shop_accept_rpc_executable,
  has_function_privilege('authenticated', 'public.shop_reject_order(uuid)', 'execute') as shop_reject_rpc_executable,
  has_function_privilege('authenticated', 'public.record_cod_collection(uuid,numeric,text)', 'execute') as cod_collection_rpc_executable,
  has_function_privilege('authenticated', 'public.confirm_cod_settlement_to_shop(uuid)', 'execute') as cod_settlement_rpc_executable;
