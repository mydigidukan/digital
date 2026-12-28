-- MYDIGI Dukan migration 005: reserve stock until shop acceptance
create table if not exists public.order_stock_reservations (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid not null references public.products(id),
  quantity numeric(12,3) not null check(quantity > 0),
  status text not null default 'reserved' check(status in ('reserved','committed','released')),
  expires_at timestamptz not null default now() + interval '15 minutes',
  created_at timestamptz not null default now(),
  unique(order_id,product_id)
);
alter table public.order_stock_reservations enable row level security;
create policy "reservation shop or customer read" on public.order_stock_reservations
for select using (
 exists(select 1 from public.orders o where o.id=order_id and
 (o.customer_id=auth.uid() or public.can_manage_shop(o.shop_id)))
);
revoke all on public.order_stock_reservations from anon,authenticated;

create or replace function public.place_customer_order(
 p_shop_id uuid,p_customer_name text,p_customer_phone text,p_delivery_address jsonb,
 p_fulfilment_type text,p_delivery_control text,p_payment_method text,p_items jsonb
) returns uuid language plpgsql security definer set search_path=public as $$
declare v_order_id uuid; v_item jsonb; v_product public.products%rowtype;
 v_qty numeric(12,3); v_subtotal numeric(12,2):=0; v_reserved numeric(12,3);
begin
 if auth.uid() is null then raise exception 'Please sign in before placing an order'; end if;
 if nullif(trim(p_customer_name),'') is null or nullif(trim(p_customer_phone),'') is null then raise exception 'Customer name and phone are required'; end if;
 if p_fulfilment_type not in ('delivery','pickup') or p_delivery_control not in ('shop','mydigi') then raise exception 'Invalid fulfilment choice'; end if;
 if p_payment_method not in ('cod','shop_upi') then raise exception 'This payment method is not enabled yet'; end if;
 if jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 then raise exception 'Your cart is empty'; end if;
 perform 1 from public.shops where id=p_shop_id and status='active' and is_published for share;
 if not found then raise exception 'This shop is not currently accepting orders'; end if;
 for v_item in select value from jsonb_array_elements(p_items) loop
  v_qty:=(v_item->>'quantity')::numeric;
  if v_qty<=0 or v_qty>99999 then raise exception 'Invalid item quantity'; end if;
  select * into v_product from public.products where id=(v_item->>'product_id')::uuid and shop_id=p_shop_id and is_published and is_available for update;
  if not found then raise exception 'A product is no longer available'; end if;
  select coalesce(sum(r.quantity),0) into v_reserved from public.order_stock_reservations r
   where r.product_id=v_product.id and r.status='reserved' and r.expires_at>now();
  if v_product.stock_quantity-v_reserved<v_qty then raise exception 'Insufficient available stock for %',v_product.name; end if;
  v_subtotal:=v_subtotal+v_product.price*v_qty;
 end loop;
 insert into public.orders(shop_id,customer_id,order_number,customer_name,customer_phone,delivery_address,
 fulfilment_type,delivery_control,payment_method,payment_status,order_status,subtotal,delivery_fee,total)
 values(p_shop_id,auth.uid(),'MD-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10)),
 trim(p_customer_name),trim(p_customer_phone),case when p_fulfilment_type='delivery' then coalesce(p_delivery_address,'{}'::jsonb) else null end,
 p_fulfilment_type,p_delivery_control,p_payment_method,'pending','placed',v_subtotal,0,v_subtotal)
 returning id into v_order_id;
 for v_item in select value from jsonb_array_elements(p_items) loop
  v_qty:=(v_item->>'quantity')::numeric;
  select * into v_product from public.products where id=(v_item->>'product_id')::uuid and shop_id=p_shop_id for update;
  insert into public.order_items(order_id,product_id,product_name,quantity,unit_price,line_total)
  values(v_order_id,v_product.id,v_product.name,v_qty,v_product.price,v_product.price*v_qty);
  insert into public.order_stock_reservations(order_id,product_id,quantity)
  values(v_order_id,v_product.id,v_qty);
 end loop;
 return v_order_id;
end;$$;
revoke all on function public.place_customer_order(uuid,text,text,jsonb,text,text,text,jsonb) from public,anon;
grant execute on function public.place_customer_order(uuid,text,text,jsonb,text,text,text,jsonb) to authenticated;

create or replace function public.shop_accept_order(p_order_id uuid)
returns boolean language plpgsql security definer set search_path=public as $$
declare v_shop uuid; r record;
begin
 select shop_id into v_shop from public.orders where id=p_order_id for update;
 if v_shop is null or not public.can_manage_shop(v_shop) then raise exception 'Not authorized for this shop order'; end if;
 if not exists(select 1 from public.orders where id=p_order_id and order_status='placed') then raise exception 'Order is no longer awaiting acceptance'; end if;
 for r in select * from public.order_stock_reservations where order_id=p_order_id and status='reserved' for update loop
  if r.expires_at<=now() then raise exception 'Stock reservation expired; refresh stock and contact customer'; end if;
  update public.products set stock_quantity=stock_quantity-r.quantity,updated_at=now() where id=r.product_id and stock_quantity>=r.quantity;
  if not found then raise exception 'Insufficient stock to accept order'; end if;
  update public.order_stock_reservations set status='committed' where id=r.id;
 end loop;
 update public.orders set order_status='accepted',updated_at=now() where id=p_order_id;
 return true;
end;$$;
revoke all on function public.shop_accept_order(uuid) from public,anon;
grant execute on function public.shop_accept_order(uuid) to authenticated;

create or replace function public.shop_reject_order(p_order_id uuid)
returns boolean language plpgsql security definer set search_path=public as $$
declare v_shop uuid;
begin
 select shop_id into v_shop from public.orders where id=p_order_id for update;
 if v_shop is null or not public.can_manage_shop(v_shop) then raise exception 'Not authorized for this shop order'; end if;
 update public.orders set order_status='rejected',updated_at=now() where id=p_order_id and order_status='placed';
 if not found then raise exception 'Order is no longer awaiting acceptance'; end if;
 update public.order_stock_reservations set status='released' where order_id=p_order_id and status='reserved';
 return true;
end;$$;
revoke all on function public.shop_reject_order(uuid) from public,anon;
grant execute on function public.shop_reject_order(uuid) to authenticated;
