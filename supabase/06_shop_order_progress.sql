-- MYDIGI Dukan migration 006: secure shop order progress
-- Run after migrations 001–005.
create or replace function public.shop_update_order_status(
  p_order_id uuid,
  p_new_status text
) returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_allowed boolean := false;
begin
  select * into v_order
  from public.orders
  where id = p_order_id
  for update;

  if not found or not public.can_manage_shop(v_order.shop_id) then
    raise exception 'Not authorized for this shop order';
  end if;

  if p_new_status not in ('preparing','ready','dispatched','delivered') then
    raise exception 'Invalid order status';
  end if;

  v_allowed :=
    (v_order.order_status = 'accepted' and p_new_status = 'preparing')
    or (v_order.order_status = 'preparing' and p_new_status = 'ready')
    or (v_order.order_status = 'ready' and p_new_status = 'dispatched'
        and v_order.delivery_control = 'shop' and v_order.fulfilment_type = 'delivery')
    or (v_order.order_status = 'ready' and p_new_status = 'delivered'
        and v_order.fulfilment_type = 'pickup')
    or (v_order.order_status = 'dispatched' and p_new_status = 'delivered'
        and v_order.delivery_control = 'shop' and v_order.fulfilment_type = 'delivery');

  if not v_allowed then
    raise exception 'This order cannot move from % to % under its current fulfilment settings',
      v_order.order_status, p_new_status;
  end if;

  update public.orders
  set order_status = p_new_status, updated_at = now()
  where id = p_order_id;

  return true;
end;
$$;

revoke all on function public.shop_update_order_status(uuid,text) from public, anon;
grant execute on function public.shop_update_order_status(uuid,text) to authenticated;
