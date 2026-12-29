alter table public.purchase_orders add column if not exists carrier_name text,add column if not exists tracking_number text,add column if not exists expected_delivery_date date,add column if not exists dispatch_notes text;
create or replace function public.seller_dispatch_purchase_order(p_purchase_order_id uuid,p_carrier_name text,p_tracking_number text,p_expected_delivery_date date,p_dispatch_notes text)
returns boolean language plpgsql security definer set search_path=public as $$
declare v_po public.purchase_orders%rowtype;
begin
 select * into v_po from public.purchase_orders where id=p_purchase_order_id for update;
 if not found or not public.can_manage_shop(v_po.seller_shop_id) then raise exception 'Purchase order not found or access denied'; end if;
 if v_po.status<>'ready' then raise exception 'Only ready purchase orders can be dispatched'; end if;
 if nullif(trim(p_carrier_name),'') is null and nullif(trim(p_tracking_number),'') is null then raise exception 'Enter a carrier name or tracking / LR number'; end if;
 if p_expected_delivery_date is not null and p_expected_delivery_date<current_date then raise exception 'Expected delivery date cannot be in the past'; end if;
 update public.purchase_orders set status='dispatched',carrier_name=nullif(trim(p_carrier_name),''),tracking_number=nullif(trim(p_tracking_number),''),expected_delivery_date=p_expected_delivery_date,dispatch_notes=nullif(trim(p_dispatch_notes),''),dispatched_at=now(),updated_at=now() where id=v_po.id;
 return true;
end $$;
revoke all on function public.seller_dispatch_purchase_order(uuid,text,text,date,text) from public,anon;
grant execute on function public.seller_dispatch_purchase_order(uuid,text,text,date,text) to authenticated;