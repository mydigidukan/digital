-- MYDIGI Dukan migration 017: remove COD history visibility from inactive delivery partners
-- Run after migration 016. Safe to re-run.

drop policy if exists "COD collection visible to involved parties" on public.cod_collections;

create policy "COD collection visible to involved parties"
on public.cod_collections for select
to authenticated
using (
  public.is_super_admin()
  or exists (
    select 1
    from public.orders o
    where o.id = cod_collections.order_id
      and (o.customer_id = auth.uid() or public.can_manage_shop(o.shop_id))
  )
  or exists (
    select 1
    from public.delivery_assignments da
    join public.delivery_partners dp on dp.id = da.partner_id
    where da.order_id = cod_collections.order_id
      and dp.user_id = auth.uid()
      and dp.is_active = true
  )
);

select exists (
  select 1
  from pg_policies
  where schemaname = 'public'
    and tablename = 'cod_collections'
    and policyname = 'COD collection visible to involved parties'
    and cmd = 'SELECT'
) as cod_visibility_policy_ready;
