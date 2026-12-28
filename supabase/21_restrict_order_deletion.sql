-- MYDIGI Dukan migration 021: remove direct browser deletion of orders
-- Orders are operational and financial records. No current browser workflow
-- requires deleting them; retain them for auditability.
-- Run after migration 020. Safe to re-run.

revoke delete on table public.orders from anon, authenticated;

select
  has_table_privilege('authenticated', 'public.orders', 'delete') as authenticated_can_delete_orders,
  has_table_privilege('anon', 'public.orders', 'delete') as anon_can_delete_orders;
