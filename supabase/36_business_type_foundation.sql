-- MYDIGI Dukan migration 036: classify independent businesses on the common platform
-- Additive change only. Existing shops remain type 'shop'.
-- Sellers and manufacturers use the same tenant-isolated business foundation;
-- their specialised workflows can be enabled without creating duplicate accounts or databases.
-- This migration does not read, modify, or grant access to WhatsApp CRM tables.

alter table public.shops
  add column if not exists business_type text not null default 'shop';

alter table public.shops
  drop constraint if exists shops_business_type_check;

alter table public.shops
  add constraint shops_business_type_check
  check (business_type in ('shop', 'seller', 'manufacturer'));

create index if not exists shops_business_type_status_idx
  on public.shops (business_type, status, is_published);

comment on column public.shops.business_type is
  'Business identity: shop, seller, or manufacturer. Each business retains its own tenant-isolated showroom and owner workspace.';

-- Verification: existing rows default to shop; allowed business types are enforced.
select
  count(*) as total_business_records,
  count(*) filter (where business_type = 'shop') as shop_records,
  count(*) filter (where business_type = 'seller') as seller_records,
  count(*) filter (where business_type = 'manufacturer') as manufacturer_records,
  exists (
    select 1 from pg_constraint
    where conrelid = 'public.shops'::regclass
      and conname = 'shops_business_type_check'
  ) as business_type_constraint_ready;
