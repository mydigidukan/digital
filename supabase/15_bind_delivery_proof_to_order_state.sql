-- MYDIGI Dukan migration 015: bind partner actions and POD to the MYDIGI delivery order state
-- Run after migration 014. Safe to re-run.
-- Prevents stale/misconfigured assignments from completing shop-managed or non-delivery orders.

create or replace function public.delivery_partner_update_assignment(
  p_assignment_id uuid,
  p_new_status text
) returns boolean
language plpgsql
security definer
set search_path=public
as $$
declare
  v_assignment public.delivery_assignments%rowtype;
  v_partner public.delivery_partners%rowtype;
  v_order public.orders%rowtype;
begin
  select * into v_assignment
  from public.delivery_assignments
  where id=p_assignment_id
  for update;
  if not found then raise exception 'Delivery assignment not found'; end if;

  select * into v_partner
  from public.delivery_partners
  where id=v_assignment.partner_id and user_id=auth.uid() and is_active=true;
  if not found then raise exception 'Not authorized for this delivery assignment'; end if;

  select * into v_order
  from public.orders
  where id=v_assignment.order_id
  for update;
  if not found then raise exception 'Order not found'; end if;

  if v_order.delivery_control is distinct from 'mydigi'
     or v_order.fulfilment_type is distinct from 'delivery' then
    raise exception 'This assignment is not a MYDIGI-managed customer delivery';
  end if;

  if p_new_status not in ('accepted','picked_up','declined') then
    raise exception 'Delivered status requires verified OTP or uploaded photo/signature proof';
  end if;

  if not (
    (v_assignment.status='assigned' and p_new_status in ('accepted','declined')
      and v_order.order_status='ready')
    or (v_assignment.status='accepted' and p_new_status='picked_up'
      and v_order.order_status='ready')
  ) then
    raise exception 'Invalid delivery status transition or order state';
  end if;

  update public.delivery_assignments
  set status=p_new_status,updated_at=now()
  where id=p_assignment_id;

  if p_new_status='picked_up' then
    update public.orders
    set order_status='dispatched',updated_at=now()
    where id=v_assignment.order_id and order_status='ready'
      and delivery_control='mydigi' and fulfilment_type='delivery';
    if not found then raise exception 'Order is not ready for MYDIGI delivery pickup'; end if;
  end if;
  return true;
end;
$$;

create or replace function public.complete_order_delivery_with_otp(
  p_order_id uuid,
  p_otp text
) returns boolean
language plpgsql
security definer
set search_path=public
as $$
declare
  v_assignment public.delivery_assignments%rowtype;
  v_otp public.order_delivery_otps%rowtype;
  v_partner_user uuid;
  v_order public.orders%rowtype;
begin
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

  select * into v_otp from public.order_delivery_otps
  where order_id=p_order_id for update;
  if not found or v_otp.verified_at is not null or v_otp.expires_at<=now() then
    raise exception 'Customer OTP is missing or expired. Ask the customer to request a new OTP.';
  end if;
  if v_otp.customer_id is distinct from v_order.customer_id then
    raise exception 'OTP does not belong to this order customer';
  end if;
  if v_otp.attempts>=5 then raise exception 'OTP attempt limit reached. Request a new OTP.'; end if;
  if p_otp is null or p_otp !~ '^[0-9]{6}$'
     or extensions.crypt(p_otp,v_otp.otp_hash)<>v_otp.otp_hash then
    update public.order_delivery_otps set attempts=attempts+1 where order_id=p_order_id;
    return false;
  end if;

  insert into public.order_delivery_proofs(order_id,partner_user_id,confirmation_method,note)
  values(p_order_id,auth.uid(),'otp','Customer OTP verified');
  update public.order_delivery_otps set verified_at=now() where order_id=p_order_id;
  update public.delivery_assignments set status='delivered',updated_at=now() where id=v_assignment.id;
  update public.orders set order_status='delivered',updated_at=now()
  where id=p_order_id and order_status='dispatched'
    and delivery_control='mydigi' and fulfilment_type='delivery';
  if not found then raise exception 'Order is no longer eligible for MYDIGI delivery completion'; end if;
  return true;
end;
$$;

create or replace function public.complete_order_delivery_with_file(
  p_order_id uuid,
  p_method text,
  p_storage_path text,
  p_note text default null
) returns boolean
language plpgsql
security definer
set search_path=public
as $$
declare
  v_assignment public.delivery_assignments%rowtype;
  v_partner_user uuid;
  v_order public.orders%rowtype;
begin
  if p_method not in ('photo','signature') then raise exception 'Choose photo or signature proof'; end if;
  if p_storage_path is null or split_part(p_storage_path,'/',1)<>p_order_id::text
     or position('..' in p_storage_path)>0 then
    raise exception 'Invalid proof file path';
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
    raise exception 'Upload the proof image before submitting';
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

revoke all on function public.delivery_partner_update_assignment(uuid,text) from public,anon;
grant execute on function public.delivery_partner_update_assignment(uuid,text) to authenticated;
revoke all on function public.complete_order_delivery_with_otp(uuid,text) from public,anon;
grant execute on function public.complete_order_delivery_with_otp(uuid,text) to authenticated;
revoke all on function public.complete_order_delivery_with_file(uuid,text,text,text) from public,anon;
grant execute on function public.complete_order_delivery_with_file(uuid,text,text,text) to authenticated;

select
  has_function_privilege('authenticated','public.delivery_partner_update_assignment(uuid,text)','execute') as partner_update_rpc_ready,
  has_function_privilege('authenticated','public.complete_order_delivery_with_otp(uuid,text)','execute') as partner_otp_rpc_ready,
  has_function_privilege('authenticated','public.complete_order_delivery_with_file(uuid,text,text,text)','execute') as partner_file_rpc_ready;
