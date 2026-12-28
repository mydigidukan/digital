-- MYDIGI Dukan migration 014: database-level guard for MYDIGI delivery completion
-- Run after migration 013. Safe to re-run.
-- A MYDIGI-managed customer delivery cannot become delivered without a proof row.
-- This protects the database even if another UI/RPC attempts a direct status update.

create or replace function public.enforce_mydigi_delivery_proof_before_delivered()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.order_status = 'delivered'
     and old.order_status is distinct from 'delivered'
     and new.delivery_control = 'mydigi'
     and new.fulfilment_type = 'delivery' then
    if not exists (
      select 1
      from public.order_delivery_proofs p
      where p.order_id = new.id
    ) then
      raise exception 'MYDIGI-managed delivery requires verified OTP, photo, or signature proof before marking delivered';
    end if;
  end if;
  return new;
end;
$$;

revoke all on function public.enforce_mydigi_delivery_proof_before_delivered() from public, anon, authenticated;

drop trigger if exists enforce_mydigi_delivery_proof_before_delivered on public.orders;
create trigger enforce_mydigi_delivery_proof_before_delivered
before update of order_status on public.orders
for each row
execute function public.enforce_mydigi_delivery_proof_before_delivered();

select
  exists (
    select 1 from pg_trigger
    where tgname = 'enforce_mydigi_delivery_proof_before_delivered'
      and not tgisinternal
  ) as delivery_proof_guard_ready,
  has_function_privilege('authenticated','public.enforce_mydigi_delivery_proof_before_delivered()','execute') as trigger_function_exposed_to_authenticated;
