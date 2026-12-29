-- MYDIGI Dukan migration 038: inactive delivery partners cannot read old delivery proof rows.
-- Customer, shop manager and Super Admin visibility is unchanged.
-- An assigned delivery partner must still be active and assigned to this order.

drop policy if exists "delivery proof visible to order participants" on public.order_delivery_proofs;

create policy "delivery proof visible to order participants"
on public.order_delivery_proofs
for select
to authenticated
using (
  public.is_super_admin()
  or exists (
    select 1
    from public.orders o
    where o.id = order_delivery_proofs.order_id
      and (
        o.customer_id = auth.uid()
        or public.can_manage_shop(o.shop_id)
      )
  )
  or (
    order_delivery_proofs.partner_user_id = auth.uid()
    and exists (
      select 1
      from public.delivery_assignments da
      join public.delivery_partners dp on dp.id = da.partner_id
      where da.order_id = order_delivery_proofs.order_id
        and dp.user_id = auth.uid()
        and dp.is_active = true
    )
  )
);
