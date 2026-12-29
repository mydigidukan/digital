-- Shop UPI configuration and server-side order guard.
alter table public.shops
  add column if not exists upi_id text,
  add column if not exists upi_payee_name text;

create or replace function public.guard_shop_upi_order()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_upi text;
begin
  if new.payment_method = 'shop_upi' then
    select nullif(trim(s.upi_id), '') into v_upi
      from public.shops s where s.id = new.shop_id;
    if v_upi is null or v_upi !~* '^[A-Z0-9._-]{2,256}@[A-Z0-9.-]{2,64}$' then
      raise exception 'Shop UPI is not configured. Choose cash on delivery or contact the shop.';
    end if;
  end if;
  return new;
end;
$$;

revoke all on function public.guard_shop_upi_order() from public, anon, authenticated;

drop trigger if exists trg_guard_shop_upi_order on public.orders;
create trigger trg_guard_shop_upi_order
before insert or update of payment_method, shop_id on public.orders
for each row execute function public.guard_shop_upi_order();
