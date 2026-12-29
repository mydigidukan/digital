-- Prevent shop owners from reducing stock below quantities held by active orders.
-- The database trigger is authoritative; the client-side validation is only UX.

create or replace function public.guard_product_stock_against_reservations()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  reserved_qty numeric(12,3);
begin
  if new.stock_quantity is distinct from old.stock_quantity then
    select coalesce(sum(r.quantity), 0)
      into reserved_qty
    from public.order_stock_reservations r
    where r.product_id = old.id
      and r.status = 'reserved'
      and r.expires_at > now();

    if new.stock_quantity < reserved_qty then
      raise exception 'Stock cannot be reduced below active reserved quantity (%). Active reservations: %.',
        reserved_qty, reserved_qty
        using errcode = '23514';
    end if;
  end if;
  return new;
end;
$$;

revoke all on function public.guard_product_stock_against_reservations() from public, anon, authenticated;

drop trigger if exists products_stock_reservation_guard on public.products;
create trigger products_stock_reservation_guard
before update of stock_quantity on public.products
for each row
execute function public.guard_product_stock_against_reservations();
