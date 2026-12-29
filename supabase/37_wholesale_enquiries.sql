-- MYDIGI Dukan migration 037: secure seller / manufacturer wholesale enquiries
-- Additive tenant-scoped enquiry workflow. Enquiries are requests, not accepted orders.
-- Run only after migration 036 has been applied and verified.

create table if not exists public.wholesale_enquiries (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  customer_id uuid not null references public.profiles(id) on delete cascade,
  customer_name text not null check (length(btrim(customer_name)) between 1 and 100),
  customer_phone text not null check (length(btrim(customer_phone)) between 5 and 25),
  quantity numeric(12,3) not null check (quantity > 0),
  unit text not null default 'piece' check (length(btrim(unit)) between 1 and 40),
  destination_city text not null check (length(btrim(destination_city)) between 1 and 100),
  destination_state text,
  destination_pincode text,
  message text,
  status text not null default 'new'
    check (status in ('new','reviewing','quoted','accepted','declined','closed')),
  quoted_unit_price numeric(12,2) check (quoted_unit_price is null or quoted_unit_price >= 0),
  seller_response text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists wholesale_enquiries_shop_created_idx
  on public.wholesale_enquiries (shop_id, created_at desc);
create index if not exists wholesale_enquiries_customer_created_idx
  on public.wholesale_enquiries (customer_id, created_at desc);
create index if not exists wholesale_enquiries_status_idx
  on public.wholesale_enquiries (shop_id, status, created_at desc);

alter table public.wholesale_enquiries enable row level security;

drop policy if exists "wholesale enquiry parties read" on public.wholesale_enquiries;
create policy "wholesale enquiry parties read"
on public.wholesale_enquiries for select
using (customer_id = auth.uid() or public.can_manage_shop(shop_id));

-- No direct browser INSERT / UPDATE / DELETE. Submission and seller response go
-- through validated RPCs so customers cannot forge status or quoted prices.
revoke all on public.wholesale_enquiries from anon, authenticated;
grant select on public.wholesale_enquiries to authenticated;

create or replace function public.submit_wholesale_enquiry(
  p_shop_id uuid,
  p_product_id uuid,
  p_customer_name text,
  p_customer_phone text,
  p_quantity numeric,
  p_unit text,
  p_destination_city text,
  p_destination_state text default null,
  p_destination_pincode text default null,
  p_message text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  new_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Please sign in before sending a wholesale enquiry';
  end if;
  if p_quantity is null or p_quantity <= 0 then
    raise exception 'Enter a quantity greater than zero';
  end if;
  if length(btrim(coalesce(p_customer_name,''))) not between 1 and 100
     or length(btrim(coalesce(p_customer_phone,''))) not between 5 and 25
     or length(btrim(coalesce(p_unit,''))) not between 1 and 40
     or length(btrim(coalesce(p_destination_city,''))) not between 1 and 100 then
    raise exception 'Please complete the required contact and destination details';
  end if;
  if not exists (
    select 1 from public.shops s
    where s.id = p_shop_id
      and s.status = 'active'
      and s.is_published = true
      and s.business_type in ('seller','manufacturer')
  ) then
    raise exception 'This seller or manufacturer showroom is not currently accepting enquiries';
  end if;
  if p_product_id is not null and not exists (
    select 1 from public.products p
    where p.id = p_product_id
      and p.shop_id = p_shop_id
      and p.is_published = true
      and p.is_available = true
  ) then
    raise exception 'Selected product is not available from this business';
  end if;

  insert into public.wholesale_enquiries (
    shop_id, product_id, customer_id, customer_name, customer_phone,
    quantity, unit, destination_city, destination_state,
    destination_pincode, message
  ) values (
    p_shop_id, p_product_id, auth.uid(), btrim(p_customer_name),
    btrim(p_customer_phone), p_quantity, btrim(p_unit),
    btrim(p_destination_city), nullif(btrim(coalesce(p_destination_state,'')),''),
    nullif(btrim(coalesce(p_destination_pincode,'')),''),
    nullif(btrim(coalesce(p_message,'')),'')
  ) returning id into new_id;

  return new_id;
end;
$$;

create or replace function public.respond_to_wholesale_enquiry(
  p_enquiry_id uuid,
  p_status text,
  p_quoted_unit_price numeric default null,
  p_seller_response text default null
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  target_shop uuid;
begin
  select shop_id into target_shop
  from public.wholesale_enquiries
  where id = p_enquiry_id;

  if target_shop is null or not public.can_manage_shop(target_shop) then
    raise exception 'You do not have access to this wholesale enquiry';
  end if;
  if p_status is null or p_status not in ('reviewing','quoted','accepted','declined','closed') then
    raise exception 'Invalid enquiry status';
  end if;
  if p_quoted_unit_price is not null and p_quoted_unit_price < 0 then
    raise exception 'Quoted price cannot be negative';
  end if;

  update public.wholesale_enquiries
  set status = p_status,
      quoted_unit_price = p_quoted_unit_price,
      seller_response = nullif(btrim(coalesce(p_seller_response,'')),''),
      updated_at = now()
  where id = p_enquiry_id;

  return true;
end;
$$;

revoke all on function public.submit_wholesale_enquiry(uuid,uuid,text,text,numeric,text,text,text,text,text) from public, anon;
grant execute on function public.submit_wholesale_enquiry(uuid,uuid,text,text,numeric,text,text,text,text,text) to authenticated;
revoke all on function public.respond_to_wholesale_enquiry(uuid,text,numeric,text) from public, anon;
grant execute on function public.respond_to_wholesale_enquiry(uuid,text,numeric,text) to authenticated;

-- Verification: tenant table, RLS, and authenticated RPC permissions.
select
  to_regclass('public.wholesale_enquiries') is not null as wholesale_enquiries_table_ready,
  coalesce((select relrowsecurity from pg_class where oid = 'public.wholesale_enquiries'::regclass), false) as wholesale_enquiries_rls_enabled,
  has_table_privilege('authenticated','public.wholesale_enquiries','select') as authenticated_can_read_scoped_enquiries,
  has_table_privilege('authenticated','public.wholesale_enquiries','insert') as authenticated_direct_insert_blocked,
  has_table_privilege('authenticated','public.wholesale_enquiries','update') as authenticated_direct_update_blocked,
  has_function_privilege('authenticated','public.submit_wholesale_enquiry(uuid,uuid,text,text,numeric,text,text,text,text,text)','execute') as submit_rpc_ready,
  has_function_privilege('authenticated','public.respond_to_wholesale_enquiry(uuid,text,numeric,text)','execute') as response_rpc_ready;
