-- MYDIGI Dukan migration 035: grant Super Admin browser read access to shop KYC register
-- Run in the MYDIGI Dukan Supabase SQL Editor after migration 034.
-- The RLS policy remains the authority: only public.is_super_admin() can read rows.

grant usage on schema public to authenticated;
grant select on public.shop_kyc_records to authenticated;

drop policy if exists "shop kyc super admin read" on public.shop_kyc_records;
create policy "shop kyc super admin read"
  on public.shop_kyc_records
  for select
  to authenticated
  using (public.is_super_admin());

-- Verify both SQL privilege and row-level policy are in place.
select
  has_table_privilege('authenticated', 'public.shop_kyc_records', 'select')
    as authenticated_has_select_grant,
  exists (
    select 1
    from pg_policies
    where schemaname = 'public'
      and tablename = 'shop_kyc_records'
      and policyname = 'shop kyc super admin read'
      and cmd = 'SELECT'
  ) as super_admin_select_policy_exists;
