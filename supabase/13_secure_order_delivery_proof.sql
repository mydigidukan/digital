-- MYDIGI Dukan migration 013: mandatory proof of delivery for platform-assigned customer orders
-- Run after migrations 001-012. This is separate from Local Logistics handover proof.
-- OTP is returned only to the authenticated customer by request_order_delivery_otp().
-- Production SMS/WhatsApp delivery is a separate provider integration; do not expose OTP to partners.

create table if not exists public.order_delivery_otps (
  order_id uuid primary key references public.orders(id) on delete cascade,
  customer_id uuid not null references public.profiles(id) on delete cascade,
  otp_hash text not null,
  expires_at timestamptz not null,
  attempts integer not null default 0 check (attempts >= 0),
  created_at timestamptz not null default now(),
  verified_at timestamptz
);
revoke all on public.order_delivery_otps from public, anon, authenticated;

create table if not exists public.order_delivery_proofs (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders(id) on delete cascade,
  partner_user_id uuid not null references public.profiles(id),
  confirmation_method text not null check (confirmation_method in ('otp','photo','signature')),
  storage_path text,
  note text,
  confirmed_at timestamptz not null default now(),
  check (
    (confirmation_method='otp' and storage_path is null)
    or (confirmation_method in ('photo','signature') and storage_path is not null)
  )
);
create index if not exists order_delivery_proofs_partner_idx
  on public.order_delivery_proofs(partner_user_id,confirmed_at desc);
alter table public.order_delivery_proofs enable row level security;
revoke all on public.order_delivery_proofs from public, anon, authenticated;
grant select on public.order_delivery_proofs to authenticated;

drop policy if exists "delivery proof visible to order participants" on public.order_delivery_proofs;
create policy "delivery proof visible to order participants"
on public.order_delivery_proofs for select to authenticated
using (
  public.is_super_admin()
  or exists (
    select 1 from public.orders o
    where o.id=order_id
      and (o.customer_id=auth.uid() or public.can_manage_shop(o.shop_id))
  )
  or partner_user_id=auth.uid()
);

-- Private evidence bucket. Objects are stored as <order-uuid>/<random-file-name>.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('delivery-proofs','delivery-proofs',false,5242880,
        array['image/jpeg','image/png','image/webp'])
on conflict (id) do update
set public=false,file_size_limit=5242880,
    allowed_mime_types=array['image/jpeg','image/png','image/webp'];

create or replace function public.can_upload_order_delivery_proof(target_order uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select exists (
    select 1
    from public.delivery_assignments da
    join public.delivery_partners dp on dp.id=da.partner_id
    join public.orders o on o.id=da.order_id
    where da.order_id=target_order
      and da.status='picked_up'
      and dp.user_id=auth.uid()
      and dp.is_active=true
      and o.order_status='dispatched'
  );
$$;
revoke all on function public.can_upload_order_delivery_proof(uuid) from public,anon;
grant execute on function public.can_upload_order_delivery_proof(uuid) to authenticated;

drop policy if exists "assigned partner uploads delivery proof" on storage.objects;
create policy "assigned partner uploads delivery proof"
on storage.objects for insert to authenticated
with check (
  bucket_id='delivery-proofs'
  and (storage.foldername(name))[1] ~* '^[0-9a-f-]{36}$'
  and public.can_upload_order_delivery_proof(((storage.foldername(name))[1])::uuid)
);

drop policy if exists "order participants read delivery proof files" on storage.objects;
create policy "order participants read delivery proof files"
on storage.objects for select to authenticated
using (
  bucket_id='delivery-proofs'
  and (storage.foldername(name))[1] ~* '^[0-9a-f-]{36}$'
  and exists (
    select 1 from public.orders o
    where o.id=((storage.foldername(name))[1])::uuid
      and (
        public.is_super_admin()
        or o.customer_id=auth.uid()
        or public.can_manage_shop(o.shop_id)
        or public.is_assigned_delivery_partner_order(o.id)
      )
  )
);

-- Replace the old status RPC so a partner cannot bypass proof by sending status='delivered'.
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
begin
  select * into v_assignment from public.delivery_assignments
  where id=p_assignment_id for update;
  if not found then raise exception 'Delivery assignment not found'; end if;

  select * into v_partner from public.delivery_partners
  where id=v_assignment.partner_id and user_id=auth.uid() and is_active;
  if not found then raise exception 'Not authorized for this delivery assignment'; end if;

  if p_new_status not in ('accepted','picked_up','declined') then
    raise exception 'Delivered status requires verified OTP or uploaded photo/signature proof';
  end if;

  if not (
    (v_assignment.status='assigned' and p_new_status in ('accepted','declined'))
    or (v_assignment.status='accepted' and p_new_status='picked_up')
  ) then
    raise exception 'Invalid delivery status transition';
  end if;

  update public.delivery_assignments
  set status=p_new_status,updated_at=now()
  where id=p_assignment_id;

  if p_new_status='picked_up' then
    update public.orders set order_status='dispatched',updated_at=now()
    where id=v_assignment.order_id and order_status='ready';
    if not found then raise exception 'Order is not ready for pickup'; end if;
  end if;
  return true;
end;
$$;

create or replace function public.request_order_delivery_otp(p_order_id uuid)
returns text
language plpgsql
security definer
set search_path=public
as $$
declare
  v_order public.orders%rowtype;
  v_assignment_status text;
  v_otp text;
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.customer_id is distinct from auth.uid() then
    raise exception 'Only the customer who placed this order can request its delivery OTP';
  end if;
  if v_order.order_status<>'dispatched' or v_order.delivery_control<>'mydigi'
     or v_order.fulfilment_type<>'delivery' then
    raise exception 'OTP is available only for an active MYDIGI delivery';
  end if;
  select status into v_assignment_status from public.delivery_assignments
  where order_id=p_order_id;
  if v_assignment_status is distinct from 'picked_up' then
    raise exception 'Delivery partner has not picked up this order yet';
  end if;

  v_otp := lpad(((
    get_byte(extensions.gen_random_bytes(3),0)::bigint * 65536
    + get_byte(extensions.gen_random_bytes(3),1)::bigint * 256
    + get_byte(extensions.gen_random_bytes(3),2)::bigint
  ) % 1000000)::text,6,'0');

  insert into public.order_delivery_otps(order_id,customer_id,otp_hash,expires_at,attempts,created_at,verified_at)
  values(p_order_id,auth.uid(),extensions.crypt(v_otp,extensions.gen_salt('bf')),now()+interval '10 minutes',0,now(),null)
  on conflict(order_id) do update
    set customer_id=excluded.customer_id,otp_hash=excluded.otp_hash,
        expires_at=excluded.expires_at,attempts=0,created_at=now(),verified_at=null;
  return v_otp;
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
begin
  select * into v_assignment from public.delivery_assignments
  where order_id=p_order_id for update;
  if not found or v_assignment.status<>'picked_up' then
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
  if v_otp.attempts>=5 then raise exception 'OTP attempt limit reached. Request a new OTP.'; end if;
  if p_otp is null or p_otp !~ '^[0-9]{6}$' or extensions.crypt(p_otp,v_otp.otp_hash)<>v_otp.otp_hash then
    update public.order_delivery_otps set attempts=attempts+1 where order_id=p_order_id;
    return false; -- Persist failed-attempt count without aborting this transaction.
  end if;

  insert into public.order_delivery_proofs(order_id,partner_user_id,confirmation_method,note)
  values(p_order_id,auth.uid(),'otp','Customer OTP verified')
  on conflict(order_id) do nothing;
  update public.order_delivery_otps set verified_at=now() where order_id=p_order_id;
  update public.delivery_assignments set status='delivered',updated_at=now() where id=v_assignment.id;
  update public.orders set order_status='delivered',updated_at=now()
  where id=p_order_id and order_status='dispatched';
  if not found then raise exception 'Order is not in dispatched status'; end if;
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
begin
  if p_method not in ('photo','signature') then raise exception 'Choose photo or signature proof'; end if;
  if p_storage_path is null or split_part(p_storage_path,'/',1)<>p_order_id::text
     or position('..' in p_storage_path)>0 then
    raise exception 'Invalid proof file path';
  end if;
  select * into v_assignment from public.delivery_assignments
  where order_id=p_order_id for update;
  if not found or v_assignment.status<>'picked_up' then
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
  values(p_order_id,auth.uid(),p_method,p_storage_path,nullif(trim(coalesce(p_note,'')),''))
  on conflict(order_id) do nothing;
  if not found then raise exception 'Delivery proof already exists for this order'; end if;
  update public.delivery_assignments set status='delivered',updated_at=now() where id=v_assignment.id;
  update public.orders set order_status='delivered',updated_at=now()
  where id=p_order_id and order_status='dispatched';
  if not found then raise exception 'Order is not in dispatched status'; end if;
  return true;
end;
$$;

revoke all on function public.request_order_delivery_otp(uuid) from public,anon;
grant execute on function public.request_order_delivery_otp(uuid) to authenticated;
revoke all on function public.complete_order_delivery_with_otp(uuid,text) from public,anon;
grant execute on function public.complete_order_delivery_with_otp(uuid,text) to authenticated;
revoke all on function public.complete_order_delivery_with_file(uuid,text,text,text) from public,anon;
grant execute on function public.complete_order_delivery_with_file(uuid,text,text,text) to authenticated;

-- Verify the proof workflow objects and RPC permissions.
select
  to_regclass('public.order_delivery_proofs') is not null as proof_table_ready,
  to_regclass('public.order_delivery_otps') is not null as otp_table_ready,
  has_function_privilege('authenticated','public.request_order_delivery_otp(uuid)','execute') as customer_otp_rpc_ready,
  has_function_privilege('authenticated','public.complete_order_delivery_with_otp(uuid,text)','execute') as partner_otp_verify_rpc_ready,
  has_function_privilege('authenticated','public.complete_order_delivery_with_file(uuid,text,text,text)','execute') as partner_file_proof_rpc_ready;
