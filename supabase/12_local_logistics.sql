-- MYDIGI Dukan migration 012: Local Logistics pickup and transporter handover
-- Run after migrations 001-011. Safe to re-run.
alter table public.shops
  add column if not exists local_logistics_enabled boolean not null default false,
  add column if not exists local_logistics_base_fee numeric(12,2) not null default 0
    check (local_logistics_base_fee >= 0);

create table if not exists public.local_logistics_jobs (
  id uuid primary key default gen_random_uuid(),
  job_number text not null unique default ('ML-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10))),
  requester_user_id uuid not null references public.profiles(id),
  shop_id uuid references public.shops(id) on delete set null,
  sender_name text not null,
  sender_phone text not null,
  pickup_address text not null,
  destination_type text not null check (destination_type in ('bus_stand','railway_station','transporter','logistics_agency','other')),
  destination_name text not null,
  destination_address text not null,
  receiver_name text,
  receiver_phone text,
  parcel_description text not null,
  parcel_quantity integer not null default 1 check (parcel_quantity > 0),
  weight_kg numeric(10,3) check (weight_kg is null or weight_kg > 0),
  dimensions text,
  declared_value numeric(12,2) check (declared_value is null or declared_value >= 0),
  quoted_fee numeric(12,2) not null default 0 check (quoted_fee >= 0),
  payment_status text not null default 'pending' check (payment_status in ('pending','paid','waived','refunded')),
  status text not null default 'requested'
    check (status in ('requested','accepted','assigned','partner_accepted','picked_up','handed_over','cancelled','failed')),
  partner_id uuid references public.delivery_partners(id),
  assigned_by uuid references public.profiles(id),
  pickup_proof_note text,
  pickup_proof_url text,
  picked_up_at timestamptz,
  handover_method text check (handover_method is null or handover_method in ('otp','photo','signature','receipt')),
  handover_reference text,
  handover_proof_url text,
  handover_notes text,
  handed_over_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists local_logistics_jobs_requester_idx on public.local_logistics_jobs(requester_user_id,created_at desc);
create index if not exists local_logistics_jobs_shop_idx on public.local_logistics_jobs(shop_id,created_at desc);
create index if not exists local_logistics_jobs_partner_idx on public.local_logistics_jobs(partner_id,status,created_at desc);

alter table public.local_logistics_jobs enable row level security;
revoke all on public.local_logistics_jobs from anon, authenticated;
grant select on public.local_logistics_jobs to authenticated;

drop policy if exists "local logistics involved parties read" on public.local_logistics_jobs;
create policy "local logistics involved parties read"
on public.local_logistics_jobs for select to authenticated
using (
  requester_user_id = auth.uid()
  or public.is_super_admin()
  or (shop_id is not null and public.can_manage_shop(shop_id))
  or exists (
    select 1 from public.delivery_partners dp
    where dp.id = partner_id and dp.user_id = auth.uid() and dp.is_active
  )
);

create or replace function public.create_local_logistics_job(
  p_shop_id uuid,
  p_sender_name text,
  p_sender_phone text,
  p_pickup_address text,
  p_destination_type text,
  p_destination_name text,
  p_destination_address text,
  p_receiver_name text,
  p_receiver_phone text,
  p_parcel_description text,
  p_parcel_quantity integer default 1,
  p_weight_kg numeric default null,
  p_dimensions text default null,
  p_declared_value numeric default null
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare v_id uuid; v_fee numeric(12,2) := 0;
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  if nullif(trim(p_sender_name),'') is null or nullif(trim(p_sender_phone),'') is null
     or nullif(trim(p_pickup_address),'') is null or nullif(trim(p_destination_name),'') is null
     or nullif(trim(p_destination_address),'') is null or nullif(trim(p_parcel_description),'') is null then
    raise exception 'Complete sender, pickup, destination and parcel details';
  end if;
  if p_destination_type not in ('bus_stand','railway_station','transporter','logistics_agency','other') then
    raise exception 'Invalid destination type';
  end if;
  if p_parcel_quantity is null or p_parcel_quantity < 1 then raise exception 'Parcel quantity must be at least one'; end if;
  if p_shop_id is not null then
    if not exists(select 1 from public.shops s where s.id=p_shop_id and
      ((s.status='active' and s.is_published and s.local_logistics_enabled) or public.can_manage_shop(s.id))) then
      raise exception 'This shop has not enabled Local Logistics';
    end if;
    select local_logistics_base_fee into v_fee from public.shops where id=p_shop_id;
  end if;
  insert into public.local_logistics_jobs(
    requester_user_id,shop_id,sender_name,sender_phone,pickup_address,destination_type,
    destination_name,destination_address,receiver_name,receiver_phone,parcel_description,
    parcel_quantity,weight_kg,dimensions,declared_value,quoted_fee
  ) values (
    auth.uid(),p_shop_id,trim(p_sender_name),trim(p_sender_phone),trim(p_pickup_address),p_destination_type,
    trim(p_destination_name),trim(p_destination_address),nullif(trim(coalesce(p_receiver_name,'')),''),
    nullif(trim(coalesce(p_receiver_phone,'')),''),trim(p_parcel_description),
    p_parcel_quantity,p_weight_kg,nullif(trim(coalesce(p_dimensions,'')),''),p_declared_value,v_fee
  ) returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.admin_assign_local_logistics_partner(p_job_id uuid,p_partner_id uuid)
returns uuid language plpgsql security definer set search_path=public
as $$
begin
  if not public.is_super_admin() then raise exception 'Only MYDIGI Super Admin can assign logistics jobs'; end if;
  if not exists(select 1 from public.delivery_partners where id=p_partner_id and is_active) then
    raise exception 'Active delivery partner not found';
  end if;
  update public.local_logistics_jobs
    set partner_id=p_partner_id,assigned_by=auth.uid(),status='assigned',updated_at=now()
  where id=p_job_id and status in ('requested','accepted','assigned');
  if not found then raise exception 'Job not available for assignment'; end if;
  return p_job_id;
end;
$$;

create or replace function public.delivery_partner_update_logistics_job(
  p_job_id uuid,p_new_status text,p_pickup_proof_note text default null,
  p_pickup_proof_url text default null,p_handover_method text default null,
  p_handover_reference text default null,p_handover_proof_url text default null,
  p_handover_notes text default null
) returns boolean language plpgsql security definer set search_path=public
as $$
declare v_job public.local_logistics_jobs%rowtype;
begin
  select * into v_job from public.local_logistics_jobs
    where id=p_job_id and status <> 'cancelled' for update;
  if not found then raise exception 'Logistics job not found'; end if;
  if not exists(select 1 from public.delivery_partners dp
    where dp.id=v_job.partner_id and dp.user_id=auth.uid() and dp.is_active) then
    raise exception 'Only the assigned active delivery partner can update this job';
  end if;
  if p_new_status='partner_accepted' and v_job.status='assigned' then
    update public.local_logistics_jobs set status='partner_accepted',updated_at=now() where id=p_job_id;
  elsif p_new_status='picked_up' and v_job.status='partner_accepted' then
    if nullif(trim(coalesce(p_pickup_proof_note,'')),'') is null and nullif(trim(coalesce(p_pickup_proof_url,'')),'') is null then
      raise exception 'Pickup proof note or photo is required';
    end if;
    update public.local_logistics_jobs set status='picked_up',pickup_proof_note=nullif(trim(coalesce(p_pickup_proof_note,'')),''),
      pickup_proof_url=nullif(trim(coalesce(p_pickup_proof_url,'')),''),picked_up_at=now(),updated_at=now()
      where id=p_job_id;
  elsif p_new_status='handed_over' and v_job.status='picked_up' then
    if p_handover_method not in ('otp','photo','signature','receipt') then raise exception 'Select a valid handover proof method'; end if;
    if p_handover_method in ('otp','receipt') and nullif(trim(coalesce(p_handover_reference,'')),'') is null then
      raise exception 'OTP confirmation or transport receipt reference is required';
    end if;
    if p_handover_method in ('photo','signature') and nullif(trim(coalesce(p_handover_proof_url,'')),'') is null then
      raise exception 'Handover photo or signature proof is required';
    end if;
    update public.local_logistics_jobs set status='handed_over',handover_method=p_handover_method,
      handover_reference=nullif(trim(coalesce(p_handover_reference,'')),''),handover_proof_url=nullif(trim(coalesce(p_handover_proof_url,'')),''),
      handover_notes=nullif(trim(coalesce(p_handover_notes,'')),''),handed_over_at=now(),updated_at=now()
      where id=p_job_id;
  elsif p_new_status='failed' and v_job.status in ('assigned','partner_accepted','picked_up') then
    update public.local_logistics_jobs set status='failed',handover_notes=nullif(trim(coalesce(p_handover_notes,'')),''),
      updated_at=now() where id=p_job_id;
  else raise exception 'Invalid logistics job status transition'; end if;
  return true;
end;
$$;

revoke all on function public.create_local_logistics_job(uuid,text,text,text,text,text,text,text,text,text,integer,numeric,text,numeric) from public,anon;
grant execute on function public.create_local_logistics_job(uuid,text,text,text,text,text,text,text,text,text,integer,numeric,text,numeric) to authenticated;
revoke all on function public.admin_assign_local_logistics_partner(uuid,uuid) from public,anon;
grant execute on function public.admin_assign_local_logistics_partner(uuid,uuid) to authenticated;
revoke all on function public.delivery_partner_update_logistics_job(uuid,text,text,text,text,text,text,text) from public,anon;
grant execute on function public.delivery_partner_update_logistics_job(uuid,text,text,text,text,text,text,text) to authenticated;

-- Verification
select
  to_regclass('public.local_logistics_jobs') is not null as local_logistics_table_ready,
  has_function_privilege('authenticated','public.create_local_logistics_job(uuid,text,text,text,text,text,text,text,text,text,integer,numeric,text,numeric)','execute') as booking_rpc_ready,
  has_function_privilege('authenticated','public.admin_assign_local_logistics_partner(uuid,uuid)','execute') as admin_assignment_rpc_ready,
  has_function_privilege('authenticated','public.delivery_partner_update_logistics_job(uuid,text,text,text,text,text,text,text)','execute') as partner_update_rpc_ready;
