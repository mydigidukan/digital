-- MYDIGI Dukan: initial multi-tenant security foundation
-- Run in a NEW Supabase project created only for MYDIGI Dukan.
-- Never expose the service_role key in browser code.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  phone text,
  platform_role text not null default 'user'
    check (platform_role in ('user','super_admin')),
  created_at timestamptz not null default now()
);

create table if not exists public.shops (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id),
  name text not null,
  slug text not null unique,
  description text,
  logo_url text,
  banner_url text,
  phone text,
  address text,
  status text not null default 'draft'
    check (status in ('draft','pending','active','suspended','expired')),
  is_published boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.shop_members (
  shop_id uuid not null references public.shops(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  member_role text not null default 'owner'
    check (member_role in ('owner','manager','staff')),
  created_at timestamptz not null default now(),
  primary key (shop_id,user_id)
);

create table if not exists public.categories (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null unique,
  image_url text,
  is_active boolean not null default true,
  sort_order integer not null default 0
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  category_id uuid references public.categories(id) on delete set null,
  name text not null,
  description text,
  sku text,
  price numeric(12,2) not null default 0 check (price >= 0),
  compare_at_price numeric(12,2) check (compare_at_price is null or compare_at_price >= 0),
  stock_quantity numeric(12,3) not null default 0 check (stock_quantity >= 0),
  unit text not null default 'piece',
  images text[] not null default '{}',
  is_available boolean not null default true,
  is_published boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(shop_id,sku)
);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id),
  customer_id uuid references public.profiles(id),
  order_number text not null,
  customer_name text not null,
  customer_phone text not null,
  delivery_address jsonb,
  fulfilment_type text not null default 'delivery'
    check (fulfilment_type in ('delivery','pickup')),
  delivery_control text not null default 'shop'
    check (delivery_control in ('shop','mydigi')),
  payment_method text not null default 'cod'
    check (payment_method in ('cod','shop_upi','cashfree','other')),
  payment_status text not null default 'pending'
    check (payment_status in ('pending','paid','failed','refunded')),
  order_status text not null default 'placed'
    check (order_status in ('placed','accepted','preparing','ready','dispatched','delivered','rejected','cancelled')),
  subtotal numeric(12,2) not null default 0,
  delivery_fee numeric(12,2) not null default 0,
  total numeric(12,2) not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(shop_id,order_number)
);

create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  product_name text not null,
  quantity numeric(12,3) not null check (quantity > 0),
  unit_price numeric(12,2) not null check (unit_price >= 0),
  line_total numeric(12,2) not null check (line_total >= 0)
);

create index if not exists shops_owner_idx on public.shops(owner_id);
create index if not exists products_shop_idx on public.products(shop_id);
create index if not exists orders_shop_created_idx on public.orders(shop_id,created_at desc);
create index if not exists orders_customer_idx on public.orders(customer_id);

create or replace function public.is_super_admin()
returns boolean language sql stable security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.platform_role = 'super_admin'
  );
$$;

create or replace function public.can_manage_shop(target_shop uuid)
returns boolean language sql stable security definer
set search_path = public
as $$
  select public.is_super_admin() or exists (
    select 1 from public.shop_members sm
    where sm.shop_id = target_shop
      and sm.user_id = auth.uid()
      and sm.member_role in ('owner','manager')
  );
$$;

alter table public.profiles enable row level security;
alter table public.shops enable row level security;
alter table public.shop_members enable row level security;
alter table public.categories enable row level security;
alter table public.products enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;

create policy "profiles read own or admin" on public.profiles
for select using (id = auth.uid() or public.is_super_admin());
create policy "profiles update own or admin" on public.profiles
for update using (id = auth.uid() or public.is_super_admin())
with check (id = auth.uid() or public.is_super_admin());

create policy "shops public active published" on public.shops
for select using ((status = 'active' and is_published) or owner_id = auth.uid() or public.is_super_admin() or public.can_manage_shop(id));
create policy "shops owner create" on public.shops
for insert with check (owner_id = auth.uid() or public.is_super_admin());
create policy "shops owner or admin update" on public.shops
for update using (public.can_manage_shop(id)) with check (public.can_manage_shop(id));
create policy "shops admin delete" on public.shops
for delete using (public.is_super_admin());

create policy "members visible to self or admin" on public.shop_members
for select using (user_id = auth.uid() or public.is_super_admin() or public.can_manage_shop(shop_id));
create policy "members admin manage" on public.shop_members
for all using (public.is_super_admin()) with check (public.is_super_admin());

create policy "categories public read active" on public.categories
for select using (is_active or public.is_super_admin());
create policy "categories admin manage" on public.categories
for all using (public.is_super_admin()) with check (public.is_super_admin());

create policy "products public published" on public.products
for select using (
  (is_published and is_available and exists (
    select 1 from public.shops s where s.id = shop_id and s.status = 'active' and s.is_published
  )) or public.can_manage_shop(shop_id)
);
create policy "products shop manage" on public.products
for insert with check (public.can_manage_shop(shop_id));
create policy "products shop update" on public.products
for update using (public.can_manage_shop(shop_id)) with check (public.can_manage_shop(shop_id));
create policy "products shop delete" on public.products
for delete using (public.can_manage_shop(shop_id));

create policy "orders customer or shop read" on public.orders
for select using (customer_id = auth.uid() or public.can_manage_shop(shop_id));
create policy "orders customer create" on public.orders
for insert with check (customer_id = auth.uid() or customer_id is null);
create policy "orders shop update" on public.orders
for update using (public.can_manage_shop(shop_id)) with check (public.can_manage_shop(shop_id));
create policy "orders admin delete" on public.orders
for delete using (public.is_super_admin());

create policy "order items customer or shop read" on public.order_items
for select using (
  exists (
    select 1 from public.orders o
    where o.id = order_id
      and (o.customer_id = auth.uid() or public.can_manage_shop(o.shop_id))
  )
);
create policy "order items customer create" on public.order_items
for insert with check (
  exists (select 1 from public.orders o where o.id = order_id and (o.customer_id = auth.uid() or o.customer_id is null))
);
create policy "order items shop update" on public.order_items
for update using (
  exists (select 1 from public.orders o where o.id = order_id and public.can_manage_shop(o.shop_id))
) with check (
  exists (select 1 from public.orders o where o.id = order_id and public.can_manage_shop(o.shop_id))
);

-- Bootstrap: after your own account signs up, run this once in SQL Editor
-- using your exact auth.users email. Never allow users to set this role themselves:
-- update public.profiles set platform_role = 'super_admin'
-- where id = (select id from auth.users where email = 'YOUR_LOGIN_EMAIL');

-- Image storage: create a public bucket named "shop-media" in Supabase Storage.
-- Upload permissions will be added with the authenticated shop-owner UI in the next stage.
