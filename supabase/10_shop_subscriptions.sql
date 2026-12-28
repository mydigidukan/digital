-- MYDIGI Dukan migration 010: subscription foundation
-- This records subscription entitlement only. It does not charge or transfer money.

create table if not exists public.subscription_plans (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  monthly_price numeric(12,2) not null default 0 check (monthly_price >= 0),
  yearly_price numeric(12,2) not null default 0 check (yearly_price >= 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.shop_subscriptions (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  plan_id uuid not null references public.subscription_plans(id),
  billing_cycle text not null check (billing_cycle in ('monthly','yearly')),
  status text not null default 'trial' check (status in ('trial','active','grace','expired','cancelled')),
  starts_at timestamptz not null default now(),
  ends_at timestamptz,
  grace_ends_at timestamptz,
  admin_note text,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(shop_id)
);

alter table public.subscription_plans enable row level security;
alter table public.shop_subscriptions enable row level security;

drop policy if exists "active plans readable" on public.subscription_plans;
create policy "active plans readable" on public.subscription_plans
for select using (is_active or public.is_super_admin());

drop policy if exists "admin manage plans" on public.subscription_plans;
create policy "admin manage plans" on public.subscription_plans
for all using (public.is_super_admin()) with check (public.is_super_admin());

drop policy if exists "shop subscription owner read" on public.shop_subscriptions;
create policy "shop subscription owner read" on public.shop_subscriptions
for select using (public.is_super_admin() or public.can_manage_shop(shop_id));

drop policy if exists "admin manage subscriptions" on public.shop_subscriptions;
create policy "admin manage subscriptions" on public.shop_subscriptions
for all using (public.is_super_admin()) with check (public.is_super_admin());

insert into public.subscription_plans(code,name,monthly_price,yearly_price)
values
 ('starter','Starter',0,0),
 ('growth','Growth',0,0),
 ('business','Business',0,0)
on conflict (code) do nothing;

create or replace function public.admin_set_shop_subscription(
  p_shop_id uuid,
  p_plan_code text,
  p_billing_cycle text,
  p_status text,
  p_starts_at timestamptz default now(),
  p_ends_at timestamptz default null,
  p_admin_note text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_plan_id uuid;
  v_subscription_id uuid;
begin
  if not public.is_super_admin() then
    raise exception 'Only MYDIGI Super Admin can manage subscriptions';
  end if;
  if p_billing_cycle not in ('monthly','yearly') then
    raise exception 'Invalid billing cycle';
  end if;
  if p_status not in ('trial','active','grace','expired','cancelled') then
    raise exception 'Invalid subscription status';
  end if;
  select id into v_plan_id from public.subscription_plans
  where code = p_plan_code and is_active;
  if v_plan_id is null then raise exception 'Active plan not found'; end if;
  if not exists(select 1 from public.shops where id = p_shop_id) then
    raise exception 'Shop not found';
  end if;
  insert into public.shop_subscriptions
    (shop_id,plan_id,billing_cycle,status,starts_at,ends_at,admin_note,created_by,updated_at)
  values
    (p_shop_id,v_plan_id,p_billing_cycle,p_status,coalesce(p_starts_at,now()),p_ends_at,p_admin_note,auth.uid(),now())
  on conflict (shop_id) do update set
    plan_id=excluded.plan_id,
    billing_cycle=excluded.billing_cycle,
    status=excluded.status,
    starts_at=excluded.starts_at,
    ends_at=excluded.ends_at,
    admin_note=excluded.admin_note,
    created_by=auth.uid(),
    updated_at=now()
  returning id into v_subscription_id;
  return v_subscription_id;
end;
$$;

revoke all on function public.admin_set_shop_subscription(uuid,text,text,text,timestamptz,timestamptz,text) from public;
grant execute on function public.admin_set_shop_subscription(uuid,text,text,text,timestamptz,timestamptz,text) to authenticated;
