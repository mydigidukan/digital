-- MYDIGI Dukan migration 008: delivery partner read access
-- Run after migration 007. Safe to re-run.
drop policy if exists "assigned delivery partner reads order" on public.orders;
create policy "assigned delivery partner reads order"
on public.orders for select
using (
  exists (
    select 1
    from public.delivery_assignments da
    join public.delivery_partners dp on dp.id=da.partner_id
    where da.order_id=orders.id and dp.user_id=auth.uid() and dp.is_active
  )
);

drop policy if exists "assigned delivery partner reads order items" on public.order_items;
create policy "assigned delivery partner reads order items"
on public.order_items for select
using (
  exists (
    select 1
    from public.delivery_assignments da
    join public.delivery_partners dp on dp.id=da.partner_id
    where da.order_id=order_items.order_id and dp.user_id=auth.uid() and dp.is_active
  )
);
