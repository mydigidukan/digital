-- MYDIGI Dukan migration 037: restrict trigger-only SECURITY DEFINER function execution
-- These functions are invoked by database triggers, not by browser RPC calls.
-- PostgreSQL checks EXECUTE permission when a trigger is created; the trigger
-- continues to invoke its function after client EXECUTE privileges are revoked.

revoke execute on function public.add_shop_creator_as_owner() from public, anon, authenticated;
revoke execute on function public.capture_shop_kyc_record() from public, anon, authenticated;
revoke execute on function public.handle_new_user() from public, anon, authenticated;

-- Verification: all three functions remain attached to triggers and are not callable by API roles.
select
  p.proname,
  not has_function_privilege('anon', p.oid, 'EXECUTE') as anon_execute_blocked,
  not has_function_privilege('authenticated', p.oid, 'EXECUTE') as authenticated_execute_blocked,
  exists (
    select 1 from pg_trigger t
    where t.tgfoid = p.oid and not t.tgisinternal
  ) as trigger_remains_attached
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in (
    'add_shop_creator_as_owner',
    'capture_shop_kyc_record',
    'handle_new_user'
  )
order by p.proname;
