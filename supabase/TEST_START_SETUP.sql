-- MYDIGI DUKAN · TEST START SETUP
-- Run once in Supabase SQL Editor for project yvvfohrfrvvumthpnkov.
-- This is a safe, re-runnable consolidation of setup migrations 003, 020, 021, 022 and 031.
-- Prerequisite: supabase/schema.sql and supabase/02_auth_and_shop_setup.sql
-- (plus the earlier order/security migrations already used by this project) must be applied.
-- This script does NOT create/promote a Super Admin. Promote the intended admin account separately.

do $$
begin
  if to_regclass('public.shops') is null then
    raise exception 'Missing public.shops. Apply supabase/schema.sql first.';
  end if;
  if to_regprocedure('public.can_manage_shop(uuid)') is null then
    raise exception 'Missing public.can_manage_shop(uuid). Apply supabase/schema.sql and supabase/02_auth_and_shop_setup.sql first.';
  end if;
  if to_regclass('storage.objects') is null or to_regclass('storage.buckets') is null then
    raise exception 'Supabase Storage is unavailable in this project.';
  end if;
end $$;

-- 003 · Shop/product image storage
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('shop-media','shop-media',true,5242880,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update
set public=excluded.public,
    file_size_limit=excluded.file_size_limit,
    allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "shop media public read" on storage.objects;
create policy "shop media public read" on storage.objects for select
using (bucket_id='shop-media');

drop policy if exists "shop owners upload own media" on storage.objects;
create policy "shop owners upload own media" on storage.objects for insert to authenticated
with check (
  bucket_id='shop-media'
  and (storage.foldername(name))[1] is not null
  and public.can_manage_shop(((storage.foldername(name))[1])::uuid)
);

drop policy if exists "shop owners update own media" on storage.objects;
create policy "shop owners update own media" on storage.objects for update
using (
  bucket_id='shop-media'
  and (storage.foldername(name))[1] is not null
  and public.can_manage_shop(((storage.foldername(name))[1])::uuid)
)
with check (
  bucket_id='shop-media'
  and (storage.foldername(name))[1] is not null
  and public.can_manage_shop(((storage.foldername(name))[1])::uuid)
);

drop policy if exists "shop owners delete own media" on storage.objects;
create policy "shop owners delete own media" on storage.objects for delete
using (
  bucket_id='shop-media'
  and (storage.foldername(name))[1] is not null
  and public.can_manage_shop(((storage.foldername(name))[1])::uuid)
);

-- 020 · Protect shop identity and approval/publication fields
create or replace function public.protect_shop_platform_fields()
returns trigger language plpgsql set search_path=public as $$
begin
  if not public.is_super_admin() then
    if new.id is distinct from old.id
       or new.owner_id is distinct from old.owner_id
       or new.slug is distinct from old.slug
       or new.created_at is distinct from old.created_at then
      raise exception 'Only MYDIGI Super Admin can change protected shop identity fields';
    end if;
    if new.status is distinct from old.status
       and not (new.status='pending' and new.is_published=false) then
      raise exception 'Only MYDIGI Super Admin can change shop approval status';
    end if;
    if new.is_published is distinct from old.is_published
       and new.is_published is distinct from false then
      raise exception 'Only MYDIGI Super Admin can publish a shop';
    end if;
  end if;
  return new;
end $$;

revoke all on function public.protect_shop_platform_fields() from public,anon,authenticated;
drop trigger if exists protect_shop_platform_fields on public.shops;
create trigger protect_shop_platform_fields before update on public.shops
for each row execute function public.protect_shop_platform_fields();

-- 021 · Retain order records; no browser-side delete
revoke delete on table public.orders from anon,authenticated;

-- 022 · New shops must be the signed-in user's unpublished draft
create or replace function public.protect_shop_registration_insert()
returns trigger language plpgsql set search_path=public as $$
begin
  if not public.is_super_admin() then
    if auth.uid() is null or new.owner_id is distinct from auth.uid() then
      raise exception 'A shop must be created for the signed-in owner';
    end if;
    if new.status is distinct from 'draft' or new.is_published is distinct from false then
      raise exception 'New shops must start as unpublished drafts pending MYDIGI review';
    end if;
  end if;
  return new;
end $$;

revoke all on function public.protect_shop_registration_insert() from public,anon,authenticated;
drop trigger if exists protect_shop_registration_insert on public.shops;
create trigger protect_shop_registration_insert before insert on public.shops
for each row execute function public.protect_shop_registration_insert();

-- 031 · Marketplace business categories
alter table public.shops
  add column if not exists business_category text not null default 'Other services';
create index if not exists shops_marketplace_category_idx
  on public.shops(business_category,status,is_published);

-- Final readiness report. All *_ready values should be true; super_admin_account_exists
-- must be true before using the Admin CRM. This checks database configuration, not a live UI transaction.
select
  (select exists(select 1 from information_schema.columns
    where table_schema='public' and table_name='shops' and column_name='business_category')) as marketplace_category_ready,
  (select exists(select 1 from storage.buckets where id='shop-media' and public=true
    and file_size_limit=5242880)) as shop_media_bucket_ready,
  (select exists(select 1 from pg_policies where schemaname='storage' and tablename='objects'
    and policyname='shop owners upload own media')) as shop_media_upload_policy_ready,
  (select exists(select 1 from pg_trigger where tgrelid='public.shops'::regclass
    and tgname='protect_shop_platform_fields' and not tgisinternal)) as shop_platform_guard_ready,
  (select exists(select 1 from pg_trigger where tgrelid='public.shops'::regclass
    and tgname='protect_shop_registration_insert' and not tgisinternal)) as shop_registration_guard_ready,
  (select relrowsecurity from pg_class where oid='public.shops'::regclass) as shops_rls_enabled,
  (select relrowsecurity from pg_class where oid='public.products'::regclass) as products_rls_enabled,
  (select relrowsecurity from pg_class where oid='public.orders'::regclass) as orders_rls_enabled,
  (select has_table_privilege('authenticated','public.orders','delete')) as authenticated_can_delete_orders,
  (select exists(select 1 from public.profiles where platform_role='super_admin')) as super_admin_account_exists;
