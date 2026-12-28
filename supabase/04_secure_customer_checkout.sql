-- MYDIGI Dukan migration 004: secure atomic customer checkout
-- Run after 001, 002 and 003. Checkout currently requires a signed-in customer.
create or replace function public.place_customer_order(
  p_shop_id uuid,
  p_customer_name text,
  p_customer_phone text,
  p_delivery_address jsonb,
  p_fulfilment_type text,
  p_delivery_control text,
  p_payment_method text,
  p_items jsonb
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order_id uuid;
  v_order_no text;
  v_subtotal numeric(12,2) := 0;
  v_item jsonb;
  v_product public.products%rowtype;
  v_qty numeric(12,3);
  v_total numeric(12,2);
begin
  if auth.uid() is null then raise exception 'Please sign in before placing an order'; end if;
  if nullif(trim(p_customer_name),'') is null or nullif(trim(p_customer_phone),'') is null then
    raise exception 'Customer name and phone are required';
  end if;
  if p_fulfilment_type not in ('delivery','pickup') then raise exception 'Invalid fulfilment choice'; end if;
  if p_delivery_control not in ('shop','mydigi') then raise exception 'Invalid delivery control'; end if;
  if p_payment_method not in ('cod','shop_upi') then raise exception 'This payment method is not enabled yet'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then raise exception 'Your cart is empty'; end if;

  perform 1 from public.shops s
    where s.id = p_shop_id and s.status = 'active' and s.is_published
    for share;
  if not found then raise exception 'This shop is not currently accepting orders'; end if;

  -- Lock and validate every product before changing any stock.
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_qty := (v_item->>'quantity')::numeric;
    if v_qty <= 0 or v_qty > 99999 then raise exception 'Invalid item quantity'; end if;
    select * into v_product from public.products
      where id = (v_item->>'product_id')::uuid and shop_id = p_shop_id
        and is_published and is_available
      for update;
    if not found then raise exception 'A product is no longer available'; end if;
    if v_product.stock_quantity < v_qty then raise exception 'Insufficient stock for %', v_product.name; end if;
    v_subtotal := v_subtotal + (v_product.price * v_qty);
  end loop;

  v_order_no := 'MD-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));
  v_total := v_subtotal;
  insert into public.orders(
    shop_id,customer_id,order_number,customer_name,customer_phone,delivery_address,
    fulfilment_type,delivery_control,payment_method,payment_status,order_status,
    subtotal,delivery_fee,total
  ) values (
    p_shop_id,auth.uid(),v_order_no,trim(p_customer_name),trim(p_customer_phone),
    case when p_fulfilment_type='delivery' then coalesce(p_delivery_address,'{}'::jsonb) else null end,
    p_fulfilment_type,p_delivery_control,p_payment_method,'pending','placed',
    v_subtotal,0,v_total
  ) returning id into v_order_id;

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_qty := (v_item->>'quantity')::numeric;
    select * into v_product from public.products
      where id = (v_item->>'product_id')::uuid and shop_id = p_shop_id for update;
    insert into public.order_items(order_id,product_id,product_name,quantity,unit_price,line_total)
      values(v_order_id,v_product.id,v_product.name,v_qty,v_product.price,v_product.price*v_qty);
    update public.products set stock_quantity=stock_quantity-v_qty, updated_at=now()
      where id=v_product.id;
  end loop;
  return v_order_id;
end;
$$;

revoke all on function public.place_customer_order(uuid,text,text,jsonb,text,text,text,jsonb) from public, anon;
grant execute on function public.place_customer_order(uuid,text,text,jsonb,text,text,text,jsonb) to authenticated;
