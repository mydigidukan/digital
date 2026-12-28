-- MYDIGI Dukan migration 024: multi-destination delivery and carrier handover proof
-- Run after migration 023. Safe to re-run.
-- Home/office, bus stand, railway station, transporter and logistics-agency destinations
-- all remain customer orders. Local Logistics remains a separate pickup-and-handover service.

alter table public.order_delivery_proofs
  drop constraint if exists order_delivery_proofs_confirmation_method_check;

alter table public.order_delivery_proofs
  add constraint order_delivery_proofs_confirmation_method_check
  check (
    confirmation_method in ('otp','photo','signature','receipt')
    and (
      (confirmation_method='otp' and storage_path is null)
      or (confirmation_method in ('photo','signature','receipt') and storage_path is not null)
    )
  );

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

 perform 1 from public.shops s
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

 insert into public.orders(
   shop_id,customer_id,order_number,customer_name,customer_phone,delivery_address,
   fulfilment_type,delivery_control,payment_method,payment_status,order_status,
   subtotal,delivery_fee,total
 ) values (
   p_shop_id,auth.uid(),'MD-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10)),
   trim(p_customer_name),trim(p_customer_phone),v_delivery_address,
   p_fulfilment_type,p_delivery_control,p_payment_method,'pending','placed',
   v_subtotal,0,v_subtotal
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

revoke all on function public.place_customer_order(uuid,text,text,jsonb,text,text,text,jsonb) from public,anon;
grant execute on function public.place_customer_order(uuid,text,text,jsonb,text,text,text,jsonb) to authenticated;

create or replace function public.complete_order_delivery_with_file(
 p_order_id uuid,p_method text,p_storage_path text,p_note text default null
) returns boolean
language plpgsql security definer set search_path=public
as $$
declare
 v_assignment public.delivery_assignments%rowtype;
 v_partner_user uuid;
 v_order public.orders%rowtype;
begin
 if p_method not in ('photo','signature','receipt') then
   raise exception 'Choose photo, signature or transporter receipt proof';
 end if;
 if p_storage_path is null or split_part(p_storage_path,'/',1)<>p_order_id::text
    or position('..' in p_storage_path)>0 then
   raise exception 'Invalid proof file path';
 end if;
 if p_method='receipt' and nullif(trim(coalesce(p_note,'')),'') is null then
   raise exception 'Enter the transporter receipt number or handover reference';
 end if;

 select * into v_order from public.orders where id=p_order_id for update;
 if not found or v_order.order_status is distinct from 'dispatched'
    or v_order.delivery_control is distinct from 'mydigi'
    or v_order.fulfilment_type is distinct from 'delivery' then
   raise exception 'Order is not an active MYDIGI-managed customer delivery';
 end if;
 select * into v_assignment from public.delivery_assignments
 where order_id=p_order_id for update;
 if not found or v_assignment.status is distinct from 'picked_up' then
   raise exception 'This order is not awaiting delivery confirmation';
 end if;
 select user_id into v_partner_user from public.delivery_partners
 where id=v_assignment.partner_id and is_active=true;
 if v_partner_user is distinct from auth.uid() then
   raise exception 'Only the assigned active delivery partner can confirm delivery';
 end if;
 if not exists(select 1 from storage.objects
   where bucket_id='delivery-proofs' and name=p_storage_path) then
   raise exception 'Upload the proof file before submitting';
 end if;

 insert into public.order_delivery_proofs(order_id,partner_user_id,confirmation_method,storage_path,note)
 values(p_order_id,auth.uid(),p_method,p_storage_path,nullif(trim(coalesce(p_note,'')),''));
 update public.delivery_assignments set status='delivered',updated_at=now() where id=v_assignment.id;
 update public.orders set order_status='delivered',updated_at=now()
 where id=p_order_id and order_status='dispatched'
   and delivery_control='mydigi' and fulfilment_type='delivery';
 if not found then raise exception 'Order is no longer eligible for MYDIGI delivery completion'; end if;
 return true;
end;
$$;

revoke all on function public.complete_order_delivery_with_file(uuid,text,text,text) from public,anon;
grant execute on function public.complete_order_delivery_with_file(uuid,text,text,text) to authenticated;

select
 has_function_privilege('authenticated','public.place_customer_order(uuid,text,text,jsonb,text,text,text,jsonb)','execute') as secure_checkout_rpc_ready,
 has_function_privilege('authenticated','public.complete_order_delivery_with_file(uuid,text,text,text)','execute') as delivery_proof_rpc_ready,
 exists(select 1 from pg_constraint where conrelid='public.order_delivery_proofs'::regclass
   and conname='order_delivery_proofs_confirmation_method_check') as receipt_proof_constraint_ready;
