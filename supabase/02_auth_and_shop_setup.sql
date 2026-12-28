-- MYDIGI Dukan migration 002: auth profiles, owner membership, and role protection
-- Run after supabase/schema.sql in the MYDIGI Dukan Supabase project.

-- Create a public profile for every new Auth user.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, full_name, phone, platform_role)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name', ''),
    coalesce(new.phone, new.raw_user_meta_data->>'phone', ''),
    'user'
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

-- Automatically make the creator an owner-member of each new shop.
create or replace function public.add_shop_creator_as_owner()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.shop_members (shop_id, user_id, member_role)
  values (new.id, new.owner_id, 'owner')
  on conflict (shop_id, user_id) do update set member_role = 'owner';
  return new;
end;
$$;

drop trigger if exists on_shop_created_add_owner on public.shops;
create trigger on_shop_created_add_owner
after insert on public.shops
for each row execute function public.add_shop_creator_as_owner();

-- Prevent users from promoting themselves to super_admin through profile updates.
create or replace function public.protect_platform_role()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.platform_role is distinct from old.platform_role
     and not public.is_super_admin() then
    raise exception 'Only an existing MYDIGI Super Admin can change platform roles';
  end if;
  return new;
end;
$$;

drop trigger if exists protect_profile_platform_role on public.profiles;
create trigger protect_profile_platform_role
before update on public.profiles
for each row execute function public.protect_platform_role();

-- Existing users (if any) get a profile row as well.
insert into public.profiles (id, full_name, phone, platform_role)
select
  u.id,
  coalesce(u.raw_user_meta_data->>'full_name', ''),
  coalesce(u.phone, u.raw_user_meta_data->>'phone', ''),
  'user'
from auth.users u
on conflict (id) do nothing;

-- IMPORTANT: promote the first Super Admin manually, once, in SQL Editor.
-- Replace the email below with the exact email used for your MYDIGI Dukan login,
-- uncomment the UPDATE, and run it. Never put this command in browser code.
--
-- update public.profiles
-- set platform_role = 'super_admin'
-- where id = (select id from auth.users where email = 'YOUR_LOGIN_EMAIL');
