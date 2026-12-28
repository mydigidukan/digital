-- MYDIGI Dukan migration 016: restrict delivery-proof uploads to active MYDIGI deliveries
-- Run after migration 015. Safe to re-run.
-- Tightens the upload gate independently of the final proof-completion RPCs.

create or replace function public.can_upload_order_delivery_proof(target_order uuid)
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
    join public.orders o on o.id = da.order_id
    where da.order_id = target_order
      and da.status = 'picked_up'
      and dp.user_id = auth.uid()
      and dp.is_active = true
      and o.order_status = 'dispatched'
      and o.delivery_control = 'mydigi'
      and o.fulfilment_type = 'delivery'
  );
$$;

revoke all on function public.can_upload_order_delivery_proof(uuid) from public, anon;
grant execute on function public.can_upload_order_delivery_proof(uuid) to authenticated;

select
  has_function_privilege('authenticated','public.can_upload_order_delivery_proof(uuid)','execute')
    as proof_upload_guard_rpc_ready,
  exists (
    select 1
    from pg_policies
    where schemaname = 'storage'
      and tablename = 'objects'
      and policyname = 'assigned partner uploads delivery proof'
      and cmd = 'INSERT'
  ) as proof_upload_policy_ready;
