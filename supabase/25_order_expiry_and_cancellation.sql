-- MYDIGI Dukan migration 025: reservation expiry, customer cancellation and Local Logistics cancellation
-- Run after migration 024. Safe to re-run.

alter table public.orders
  add column if not exists cancellation_reason text,
  add column if not exists cancelled_at timestamptz,
  add column if not exists cancelled_by uuid references public.profiles(id) on delete set null;

alter table public.local_logistics_jobs
  add column if not exists cancellation_reason text,
  add column if not exists cancelled_at timestamptz,
  add column if not exists cancelled_by uuid references public.profiles(id) on delete set null;

create or replace function public.expire_stale_orders_for_current_user()
returns integer
language plpgsql security definer set search_path=public
as $$
declare r record; v_count integer:=0;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 for r in
   select o.id
   from public.orders o
   where o.order_status='placed'
     and (o.customer_id=auth.uid() or public.can_manage_shop(o.shop_id) or public.is_super_admin())
     and (
       exists(select 1 from public.order_stock_reservations sr
         where sr.order_id=o.id and sr.status='reserved' and sr.expires_at<=now())
       or exists(select 1 from public.order_items oi
         where oi.order_id=o.id and not exists(
           select 1 from public.order_stock_reservations sr
           where sr.order_id=o.id and sr.product_id=oi.product_id and sr.status='reserved' and sr.expires_at>now()
         ))
     )
   order by o.created_at
   for update of o skip locked
 loop
   update public.orders
     set order_status='cancelled',cancellation_reason='stock_reservation_expired',
         cancelled_at=now(),cancelled_by=null,updated_at=now()
   where id=r.id and order_status='placed';
   if found then
     update public.order_stock_reservations set status='released'
     where order_id=r.id and status='reserved';
     v_count:=v_count+1;
   end if;
 end loop;
 return v_count;
end;
$$;

create or replace function public.customer_cancel_order(p_order_id uuid)
returns boolean
language plpgsql security definer set search_path=public
as $$
declare v_customer uuid; v_status text;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select customer_id,order_status into v_customer,v_status
 from public.orders where id=p_order_id for update;
 if not found or v_customer is distinct from auth.uid() then
   raise exception 'Order not found or not owned by this customer';
 end if;
 if v_status is distinct from 'placed' then
   raise exception 'An order can only be cancelled by the customer before shop acceptance';
 end if;
 update public.orders
 set order_status='cancelled',cancellation_reason='customer_requested',
     cancelled_at=now(),cancelled_by=auth.uid(),updated_at=now()
 where id=p_order_id and order_status='placed';
 if not found then raise exception 'Order status changed; refresh and try again'; end if;
 update public.order_stock_reservations set status='released'
 where order_id=p_order_id and status='reserved';
 return true;
end;
$$;

create or replace function public.shop_accept_order(p_order_id uuid)
returns boolean
language plpgsql security definer set search_path=public
as $$
declare v_order public.orders%rowtype; r record;
 v_expected integer; v_reserved integer;
begin
 select * into v_order from public.orders where id=p_order_id for update;
 if not found or not public.can_manage_shop(v_order.shop_id) then
   raise exception 'Not authorized for this shop order';
 end if;
 if v_order.order_status is distinct from 'placed' then
   raise exception 'Order is no longer awaiting acceptance';
 end if;
 select count(*) into v_expected from public.order_items where order_id=p_order_id;
 select count(*) into v_reserved from public.order_stock_reservations
 where order_id=p_order_id and status='reserved' and expires_at>now();
 if v_expected=0 or v_reserved<>v_expected or exists(
   select 1 from public.order_stock_reservations
   where order_id=p_order_id and status='reserved' and expires_at<=now()
 ) then
   update public.orders
   set order_status='cancelled',cancellation_reason='stock_reservation_expired',
       cancelled_at=now(),cancelled_by=null,updated_at=now()
   where id=p_order_id and order_status='placed';
   update public.order_stock_reservations set status='released'
   where order_id=p_order_id and status='reserved';
   return false;
 end if;
 for r in select * from public.order_stock_reservations
   where order_id=p_order_id and status='reserved' and expires_at>now()
   for update
 loop
   update public.products
   set stock_quantity=stock_quantity-r.quantity,updated_at=now()
   where id=r.product_id and stock_quantity>=r.quantity;
   if not found then raise exception 'Insufficient stock to accept order'; end if;
   update public.order_stock_reservations set status='committed' where id=r.id;
 end loop;
 update public.orders set order_status='accepted',updated_at=now()
 where id=p_order_id and order_status='placed';
 if not found then raise exception 'Order status changed; refresh and try again'; end if;
 return true;
end;
$$;

create or replace function public.cancel_local_logistics_job(p_job_id uuid,p_reason text default null)
returns boolean
language plpgsql security definer set search_path=public
as $$
declare v_job public.local_logistics_jobs%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into v_job from public.local_logistics_jobs where id=p_job_id for update;
 if not found then raise exception 'Logistics job not found'; end if;
 if v_job.requester_user_id is distinct from auth.uid()
    and not public.is_super_admin()
    and (v_job.shop_id is null or not public.can_manage_shop(v_job.shop_id)) then
   raise exception 'Only the requester, shop manager or Super Admin can cancel this job';
 end if;
 if v_job.status not in ('requested','accepted','assigned','partner_accepted') then
   raise exception 'A job cannot be cancelled after pickup; contact MYDIGI support for assistance';
 end if;
 update public.local_logistics_jobs
 set status='cancelled',cancellation_reason=nullif(trim(coalesce(p_reason,'')),''),
     cancelled_at=now(),cancelled_by=auth.uid(),updated_at=now()
 where id=p_job_id;
 return true;
end;
$$;

revoke all on function public.expire_stale_orders_for_current_user() from public,anon;
grant execute on function public.expire_stale_orders_for_current_user() to authenticated;
revoke all on function public.customer_cancel_order(uuid) from public,anon;
grant execute on function public.customer_cancel_order(uuid) to authenticated;
revoke all on function public.shop_accept_order(uuid) from public,anon;
grant execute on function public.shop_accept_order(uuid) to authenticated;
revoke all on function public.cancel_local_logistics_job(uuid,text) from public,anon;
grant execute on function public.cancel_local_logistics_job(uuid,text) to authenticated;

select
 has_function_privilege('authenticated','public.expire_stale_orders_for_current_user()','execute') as reservation_expiry_rpc_ready,
 has_function_privilege('authenticated','public.customer_cancel_order(uuid)','execute') as customer_cancel_rpc_ready,
 has_function_privilege('authenticated','public.shop_accept_order(uuid)','execute') as guarded_shop_accept_rpc_ready,
 has_function_privilege('authenticated','public.cancel_local_logistics_job(uuid,text)','execute') as logistics_cancel_rpc_ready,
 exists(select 1 from information_schema.columns where table_schema='public' and table_name='orders' and column_name='cancellation_reason') as order_cancellation_fields_ready,
 exists(select 1 from information_schema.columns where table_schema='public' and table_name='local_logistics_jobs' and column_name='cancelled_at') as logistics_cancellation_fields_ready;
