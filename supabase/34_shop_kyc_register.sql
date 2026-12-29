-- MYDIGI DUKAN · Permanent shop-owner KYC register
-- Run in Supabase SQL Editor after migrations 32 and 33.
-- This stores a submission snapshot for MYDIGI's internal business records.
-- It is not government identity verification.

create table if not exists public.shop_kyc_records (
  id uuid primary key default gen_random_uuid(),
  kyc_reference text not null unique default ('MYD-KYC-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10))),
  shop_id uuid unique references public.shops(id) on delete set null,
  owner_id uuid not null,
  shop_name text not null,
  shop_slug text not null,
  business_category text,
  custom_category text,
  description text,
  whatsapp_phone text,
  contact_phone text,
  alternate_phone text,
  business_email text,
  shop_address text,
  pincode text,
  logo_url text,
  banner_url text,
  submitted_at timestamptz not null default now(),
  shop_status text not null default 'pending',
  reviewed_at timestamptz,
  record_source text not null default 'shop_registration'
);

create index if not exists shop_kyc_submitted_idx
  on public.shop_kyc_records(submitted_at desc);
create index if not exists shop_kyc_owner_idx
  on public.shop_kyc_records(owner_id);

alter table public.shop_kyc_records enable row level security;
drop policy if exists "shop kyc super admin read" on public.shop_kyc_records;
create policy "shop kyc super admin read" on public.shop_kyc_records
  for select using (public.is_super_admin());

create or replace function public.capture_shop_kyc_record()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    insert into public.shop_kyc_records (
      shop_id, owner_id, shop_name, shop_slug, business_category,
      custom_category, description, whatsapp_phone, contact_phone,
      alternate_phone, business_email, shop_address, pincode,
      logo_url, banner_url, shop_status, submitted_at
    ) values (
      new.id, new.owner_id, new.name, new.slug, new.business_category,
      new.custom_category, new.description, new.whatsapp_phone, new.phone,
      new.alternate_phone, new.email, new.address, new.pincode,
      new.logo_url, new.banner_url, new.status, new.created_at
    )
    on conflict (shop_id) do nothing;
  else
    update public.shop_kyc_records
       set owner_id = new.owner_id,
           shop_name = new.name,
           shop_slug = new.slug,
           business_category = new.business_category,
           custom_category = new.custom_category,
           description = new.description,
           whatsapp_phone = new.whatsapp_phone,
           contact_phone = new.phone,
           alternate_phone = new.alternate_phone,
           business_email = new.email,
           shop_address = new.address,
           pincode = new.pincode,
           logo_url = new.logo_url,
           banner_url = new.banner_url,
           shop_status = new.status,
           reviewed_at = case
             when new.status in ('active','suspended','expired') then coalesce(reviewed_at, now())
             else reviewed_at
           end
     where shop_id = new.id;
  end if;
  return new;
end;
$$;

drop trigger if exists shops_capture_kyc on public.shops;
create trigger shops_capture_kyc
  after insert or update on public.shops
  for each row execute function public.capture_shop_kyc_record();

-- Backfill shops registered before this KYC register was installed.
insert into public.shop_kyc_records (
  shop_id, owner_id, shop_name, shop_slug, business_category,
  custom_category, description, whatsapp_phone, contact_phone,
  alternate_phone, business_email, shop_address, pincode,
  logo_url, banner_url, shop_status, submitted_at, record_source
)
select s.id, s.owner_id, s.name, s.slug, s.business_category,
       s.custom_category, s.description, s.whatsapp_phone, s.phone,
       s.alternate_phone, s.email, s.address, s.pincode,
       s.logo_url, s.banner_url, s.status, s.created_at, 'existing_shop_backfill'
from public.shops s
on conflict (shop_id) do nothing;

comment on table public.shop_kyc_records is
  'Internal MYDIGI shop registration and business-contact KYC snapshot; not government identity verification.';
