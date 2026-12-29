-- Audit and shop-side confirmation for manually verified Shop UPI payments.
alter table public.orders
  add column if not exists payment_confirmed_at timestamptz,
  add column if not exists payment_confirmed_by uuid references public.profiles(id) on delete set null;

create or replace function public.shop_confirm_upi_payment(p_order_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders%rowtype;
begin
  if (select auth.uid()) is null then
    raise exception 'Sign in required';
  end if;

  select * into v_order
    from public.orders
   where id = p_order_id
   for update;

  if not found or not public.can_manage_shop(v_order.shop_id) then
    raise exception 'Not authorized for this shop order';
  end if;

  if v_order.payment_method <> 'shop_upi' then
    raise exception 'This order was not placed using Shop UPI';
  end if;

  if v_order.payment_status <> 'pending' then
    raise exception 'Only pending Shop UPI payments can be confirmed';
  end if;

  if v_order.order_status in ('rejected','cancelled') then
    raise exception 'Payment cannot be confirmed on a rejected or cancelled order';
  end if;

  update public.orders
     set payment_status = 'paid',
         payment_confirmed_at = now(),
         payment_confirmed_by = (select auth.uid()),
         updated_at = now()
   where id = p_order_id
     and payment_status = 'pending';

  if not found then
    raise exception 'Payment status changed; refresh and try again';
  end if;

  return true;
end;
$$;

revoke all on function public.shop_confirm_upi_payment(uuid) from public, anon;
grant execute on function public.shop_confirm_upi_payment(uuid) to authenticated;

-- Order changes are performed through permission-checked database RPCs, not direct client UPDATEs.
revoke update on table public.orders from authenticated;
