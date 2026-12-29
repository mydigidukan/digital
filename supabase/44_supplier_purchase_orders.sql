-- Separate wholesale / supplier purchase orders. Not retail customer orders.
create table if not exists public.purchase_orders (
 id uuid primary key default gen_random_uuid(), po_number text not null unique,
 buyer_user_id uuid not null references public.profiles(id), buyer_shop_id uuid references public.shops(id),
 seller_shop_id uuid not null references public.shops(id), buyer_name text not null, buyer_phone text not null,
 delivery_address text, notes text,
 status text not null default 'submitted' check(status in ('submitted','accepted','processing','ready','dispatched','delivered','rejected','cancelled')),
 payment_status text not null default 'pending' check(payment_status in ('pending','payment_reported','paid')),
 subtotal numeric(12,2) not null default 0 check(subtotal>=0), created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(), accepted_at timestamptz, dispatched_at timestamptz, delivered_at timestamptz,
 payment_reported_at timestamptz, payment_confirmed_at timestamptz
);
create table if not exists public.purchase_order_items (
 id uuid primary key default gen_random_uuid(), purchase_order_id uuid not null references public.purchase_orders(id) on delete cascade,
 product_id uuid references public.products(id) on delete set null, product_name text not null, sku text,
 quantity numeric(12,3) not null check(quantity>0), unit text not null,
 unit_price numeric(12,2) not null check(unit_price>=0), line_total numeric(12,2) not null check(line_total>=0)
);
create index if not exists purchase_orders_buyer_idx on public.purchase_orders(buyer_user_id,created_at desc);
create index if not exists purchase_orders_seller_idx on public.purchase_orders(seller_shop_id,status,created_at desc);
create index if not exists purchase_order_items_po_idx on public.purchase_order_items(purchase_order_id);
alter table public.purchase_orders enable row level security;
alter table public.purchase_order_items enable row level security;
revoke all on public.purchase_orders,public.purchase_order_items from anon,authenticated;
grant select on public.purchase_orders,public.purchase_order_items to authenticated;
drop policy if exists purchase_orders_party_read on public.purchase_orders;
create policy purchase_orders_party_read on public.purchase_orders for select to authenticated using(buyer_user_id=(select auth.uid()) or public.can_manage_shop(seller_shop_id));
drop policy if exists purchase_order_items_party_read on public.purchase_order_items;
create policy purchase_order_items_party_read on public.purchase_order_items for select to authenticated using(exists(select 1 from public.purchase_orders po where po.id=purchase_order_id and (po.buyer_user_id=(select auth.uid()) or public.can_manage_shop(po.seller_shop_id))));
create or replace function public.create_supplier_purchase_order(p_seller_shop_id uuid,p_buyer_shop_id uuid,p_buyer_name text,p_buyer_phone text,p_delivery_address text,p_notes text,p_items jsonb)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_seller public.shops%rowtype; v_buyer public.shops%rowtype; v_item jsonb; v_product public.products%rowtype; v_qty numeric(12,3); v_total numeric(12,2):=0; v_po uuid; v_seen uuid[]:='{}'::uuid[];
begin
 if v_uid is null then raise exception 'Please sign in first'; end if;
 if nullif(trim(p_buyer_name),'') is null or nullif(trim(p_buyer_phone),'') is null then raise exception 'Buyer name and phone are required'; end if;
 if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 then raise exception 'Add at least one product to the purchase order'; end if;
 select * into v_seller from public.shops where id=p_seller_shop_id and business_type in ('seller','manufacturer') and status='active' and is_published for share;
 if not found then raise exception 'This seller / manufacturer is not accepting purchase orders'; end if;
 if p_buyer_shop_id is not null then
  select * into v_buyer from public.shops where id=p_buyer_shop_id and public.can_manage_shop(id) and status='active';
  if not found then raise exception 'You cannot place an order for this buyer business'; end if;
  if p_buyer_shop_id=p_seller_shop_id then raise exception 'A business cannot place a purchase order with itself'; end if;
 end if;
 for v_item in select value from jsonb_array_elements(p_items) loop
  if coalesce(v_item->>'product_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' or coalesce(v_item->>'quantity','') !~ '^[0-9]+(\.[0-9]{1,3})?$' then raise exception 'Invalid product or quantity in purchase order'; end if;
  v_qty:=(v_item->>'quantity')::numeric;
  if v_qty<=0 or v_qty>999999 then raise exception 'Invalid purchase quantity'; end if;
  if (v_item->>'product_id')::uuid=any(v_seen) then raise exception 'A product appears more than once'; end if;
  v_seen:=array_append(v_seen,(v_item->>'product_id')::uuid);
  select * into v_product from public.products where id=(v_item->>'product_id')::uuid and shop_id=p_seller_shop_id and is_published and is_available for share;
  if not found then raise exception 'A seller product is unavailable'; end if;
  if v_product.stock_quantity<v_qty then raise exception 'Insufficient stock for %',v_product.name; end if;
  v_total:=v_total+v_product.price*v_qty;
 end loop;
 insert into public.purchase_orders(po_number,buyer_user_id,buyer_shop_id,seller_shop_id,buyer_name,buyer_phone,delivery_address,notes,subtotal)
 values('PO-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10)),v_uid,p_buyer_shop_id,p_seller_shop_id,trim(p_buyer_name),trim(p_buyer_phone),nullif(trim(p_delivery_address),''),nullif(trim(p_notes),''),v_total) returning id into v_po;
 for v_item in select value from jsonb_array_elements(p_items) loop
  select * into v_product from public.products where id=(v_item->>'product_id')::uuid;
  v_qty:=(v_item->>'quantity')::numeric;
  insert into public.purchase_order_items(purchase_order_id,product_id,product_name,sku,quantity,unit,unit_price,line_total)
  values(v_po,v_product.id,v_product.name,v_product.sku,v_qty,v_product.unit,v_product.price,v_product.price*v_qty);
 end loop;
 return v_po;
end $$;
create or replace function public.seller_update_purchase_order(p_purchase_order_id uuid,p_action text)
returns boolean language plpgsql security definer set search_path=public as $$
declare v_po public.purchase_orders%rowtype; v_item record; v_product public.products%rowtype;
begin
 select * into v_po from public.purchase_orders where id=p_purchase_order_id for update;
 if not found or not public.can_manage_shop(v_po.seller_shop_id) then raise exception 'Purchase order not found or access denied'; end if;
 if p_action='accept' then
  if v_po.status<>'submitted' then raise exception 'Only submitted purchase orders can be accepted'; end if;
  for v_item in select * from public.purchase_order_items where purchase_order_id=v_po.id loop
   select * into v_product from public.products where id=v_item.product_id and shop_id=v_po.seller_shop_id for update;
   if not found or not v_product.is_available or not v_product.is_published or v_product.stock_quantity<v_item.quantity then raise exception 'Insufficient or unavailable stock for %',v_item.product_name; end if;
   update public.products set stock_quantity=stock_quantity-v_item.quantity,updated_at=now() where id=v_product.id;
  end loop;
  update public.purchase_orders set status='accepted',accepted_at=now(),updated_at=now() where id=v_po.id;
 elsif p_action='reject' then
  if v_po.status<>'submitted' then raise exception 'Only submitted purchase orders can be rejected'; end if;
  update public.purchase_orders set status='rejected',updated_at=now() where id=v_po.id;
 elsif p_action='processing' then
  if v_po.status<>'accepted' then raise exception 'Only accepted purchase orders can move to processing'; end if;
  update public.purchase_orders set status='processing',updated_at=now() where id=v_po.id;
 elsif p_action='ready' then
  if v_po.status not in ('accepted','processing') then raise exception 'Only accepted / processing orders can be marked ready'; end if;
  update public.purchase_orders set status='ready',updated_at=now() where id=v_po.id;
 elsif p_action='dispatch' then
  if v_po.status<>'ready' then raise exception 'Only ready purchase orders can be dispatched'; end if;
  update public.purchase_orders set status='dispatched',dispatched_at=now(),updated_at=now() where id=v_po.id;
 elsif p_action='confirm_payment' then
  if v_po.payment_status<>'payment_reported' then raise exception 'Buyer has not reported payment'; end if;
  update public.purchase_orders set payment_status='paid',payment_confirmed_at=now(),updated_at=now() where id=v_po.id;
 else raise exception 'Unsupported seller action'; end if;
 return true;
end $$;
create or replace function public.buyer_update_purchase_order(p_purchase_order_id uuid,p_action text)
returns boolean language plpgsql security definer set search_path=public as $$
declare v_po public.purchase_orders%rowtype;
begin
 select * into v_po from public.purchase_orders where id=p_purchase_order_id for update;
 if not found or v_po.buyer_user_id is distinct from auth.uid() then raise exception 'Purchase order not found or access denied'; end if;
 if p_action='cancel' then
  if v_po.status<>'submitted' then raise exception 'Only submitted purchase orders can be cancelled'; end if;
  update public.purchase_orders set status='cancelled',updated_at=now() where id=v_po.id;
 elsif p_action='report_payment' then
  if v_po.status in ('rejected','cancelled') or v_po.payment_status<>'pending' then raise exception 'Payment cannot be reported for this purchase order'; end if;
  update public.purchase_orders set payment_status='payment_reported',payment_reported_at=now(),updated_at=now() where id=v_po.id;
 elsif p_action='confirm_received' then
  if v_po.status<>'dispatched' then raise exception 'Only dispatched purchase orders can be marked received'; end if;
  update public.purchase_orders set status='delivered',delivered_at=now(),updated_at=now() where id=v_po.id;
 else raise exception 'Unsupported buyer action'; end if;
 return true;
end $$;
revoke all on function public.create_supplier_purchase_order(uuid,uuid,text,text,text,text,jsonb) from public,anon;
revoke all on function public.seller_update_purchase_order(uuid,text) from public,anon;
revoke all on function public.buyer_update_purchase_order(uuid,text) from public,anon;
grant execute on function public.create_supplier_purchase_order(uuid,uuid,text,text,text,text,jsonb) to authenticated;
grant execute on function public.seller_update_purchase_order(uuid,text) to authenticated;
grant execute on function public.buyer_update_purchase_order(uuid,text) to authenticated;
