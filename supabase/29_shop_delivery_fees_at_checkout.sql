-- MYDIGI Dukan migration 029: shop-configured delivery fees at checkout
-- Run after migration 028 in the MYDIGI Dukan Supabase SQL Editor.
-- Delivery charges are calculated and stored server-side; browser values are display estimates only.

alter table public.shops
  add column if not exists delivery_fee_mode text not null default 'fixed',
  add column if not exists delivery_fee numeric(12,2) not null default 0,
  add column if not exists free_delivery_minimum numeric(12,2) not null default 500;

alter table public.shops
  drop constraint if exists shops_delivery_fee_mode_check,
  add constraint shops_delivery_fee_mode_check
    check (delivery_fee_mode in ('fixed','free','free_over')),
  drop constraint if exists shops_delivery_fee_nonnegative_check,
  add constraint shops_delivery_fee_nonnegative_check
    check (delivery_fee >= 0 and free_delivery_minimum >= 0);

create or replace function public.place_customer_order(
 p_shop_id uuid,p_customer_name text,p_customer_phone text,p_delivery_address jsonb,
 p_fulfilment_type text,p_delivery_control text,p_payment_method text,p_items jsonb
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare
 v_order_id uuid;
 v_item jsonb;
 v_product public.products%rowtype;
 v_qty numeric(12,3);
 v_subtotal numeric(12,2):=0;
 v_reserved numeric(12,3);
 v_destination_type text;
 v_delivery_address jsonb;
 v_product_id uuid;
 v_seen_products uuid[] := '{}'::uuid[];
 v_shop public.shops%rowtype;
 v_delivery_fee numeric(12,2):=0;
begin
 if auth.uid() is null then raise exception 'Please sign in before placing an order'; end if;
 if nullif(trim(p_customer_name),'') is null or nullif(trim(p_customer_phone),'') is null then
   raise exception 'Customer name and phone are required';
 end if;
 if p_fulfilment_type is null or p_fulfilment_type not in ('delivery','pickup') then
   raise exception 'Choose delivery or pickup';
 end if;
 if p_delivery_control is null or p_delivery_control not in ('shop','mydigi') then
   raise exception 'Choose who manages delivery';
 end if;
 if p_payment_method is null or p_payment_method not in ('cod','shop_upi') then
   raise exception 'This payment method is not enabled yet';
 end if;
 if p_items is null or jsonb_typeof(p_items) is distinct from 'array' then
   raise exception 'Your cart is empty or invalid';
 end if;
 if jsonb_array_length(p_items)=0 then raise exception 'Your cart is empty'; end if;

 if p_fulfilment_type='delivery' then
   if p_delivery_address is null or jsonb_typeof(p_delivery_address) is distinct from 'object' then
     raise exception 'Enter the delivery destination details';
   end if;
   v_destination_type := coalesce(nullif(trim(p_delivery_address->>'destination_type'),''),'home');
   if v_destination_type not in ('home','office','bus_stand','railway_station','transporter','logistics_agency','other') then
     raise exception 'Choose a valid delivery destination';
   end if;
   if nullif(trim(p_delivery_address->>'full_address'),'') is null then
     raise exception 'Enter the complete destination address';
   end if;
   if v_destination_type not in ('home','office')
      and nullif(trim(p_delivery_address->>'destination_name'),'') is null then
     raise exception 'Enter the station, bus stand, transporter or logistics point name';
   end if;
   v_delivery_address := p_delivery_address || jsonb_build_object('destination_type',v_destination_type);
 else
   if p_delivery_control <> 'shop' then
     raise exception 'Pickup orders are collected from the shop; choose shop-managed fulfilment';
   end if;
   v_delivery_address := null;
 end if;

 select * into v_shop from public.shops s
 where s.id=p_shop_id and s.status='active' and s.is_published
 for share;
 if not found then raise exception 'This shop is not currently accepting orders'; end if;

 -- Lock every product row before checking active reservations. Reject duplicate lines
 -- explicitly so one product can only have one reservation row per order.
 for v_item in select value from jsonb_array_elements(p_items) loop
   if coalesce(v_item->>'product_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
     raise exception 'A cart item has an invalid product';
   end if;
   v_product_id := (v_item->>'product_id')::uuid;
   if v_product_id = any(v_seen_products) then
     raise exception 'A product appears more than once in your cart. Refresh and try again';
   end if;
   v_seen_products := array_append(v_seen_products,v_product_id);
   if coalesce(v_item->>'quantity','') !~ '^[0-9]+(\.[0-9]{1,3})?$' then
     raise exception 'Invalid item quantity';
   end if;
   v_qty := (v_item->>'quantity')::numeric;
   if v_qty is null or v_qty<=0 or v_qty>99999 then raise exception 'Invalid item quantity'; end if;

   select * into v_product from public.products
   where id=v_product_id and shop_id=p_shop_id and is_published and is_available
   for update;
   if not found then raise exception 'A product is no longer available'; end if;
   select coalesce(sum(r.quantity),0) into v_reserved
   from public.order_stock_reservations r
   where r.product_id=v_product.id and r.status='reserved' and r.expires_at>now();
   if v_product.stock_quantity-v_reserved<v_qty then
     raise exception 'Insufficient available stock for %',v_product.name;
   end if;
   v_subtotal:=v_subtotal+v_product.price*v_qty;
 end loop;

 if p_fulfilment_type='delivery' then
   if v_shop.delivery_fee_mode='fixed' then
     v_delivery_fee:=coalesce(v_shop.delivery_fee,0);
   elsif v_shop.delivery_fee_mode='free_over' then
     if v_subtotal < coalesce(v_shop.free_delivery_minimum,0) then
       v_delivery_fee:=coalesce(v_shop.delivery_fee,0);
     end if;
   else
     v_delivery_fee:=0;
   end if;
 end if;

 insert into public.orders(
   shop_id,customer_id,order_number,customer_name,customer_phone,delivery_address,
   fulfilment_type,delivery_control,payment_method,payment_status,order_status,
   subtotal,delivery_fee,total
 ) values (
   p_shop_id,auth.uid(),'MD-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10)),
   trim(p_customer_name),trim(p_customer_phone),v_delivery_address,
   p_fulfilment_type,p_delivery_control,p_payment_method,'pending','placed',
   v_subtotal,v_delivery_fee,v_subtotal+v_delivery_fee
 ) returning id into v_order_id;

 for v_item in select value from jsonb_array_elements(p_items) loop
   v_qty := (v_item->>'quantity')::numeric;
   v_product_id := (v_item->>'product_id')::uuid;
   select * into v_product from public.products
   where id=v_product_id and shop_id=p_shop_id
   for update;
   insert into public.order_items(order_id,product_id,product_name,quantity,unit_price,line_total)
   values(v_order_id,v_product.id,v_product.name,v_qty,v_product.price,v_product.price*v_qty);
   insert into public.order_stock_reservations(order_id,product_id,quantity)
   values(v_order_id,v_product.id,v_qty);
 end loop;
 return v_order_id;
end;
$$;

-- Confirm delivery-fee settings are available and the secure checkout RPC remains executable.
select
  exists(select 1 from information_schema.columns where table_schema='public' and table_name='shops' and column_name='delivery_fee_mode') as shop_delivery_fee_mode_ready,
  exists(select 1 from information_schema.columns where table_schema='public' and table_name='shops' and column_name='delivery_fee') as shop_delivery_fee_ready,
  exists(select 1 from information_schema.columns where table_schema='public' and table_name='shops' and column_name='free_delivery_minimum') as shop_free_delivery_minimum_ready,
  has_function_privilege('authenticated','public.place_customer_order(uuid,text,text,jsonb,text,text,text,jsonb)','execute') as secure_checkout_rpc_ready;
