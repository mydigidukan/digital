-- MYDIGI Dukan migration 038: protect platform roles from self-promotion
-- Run after migration 037. This is additive and does not touch WhatsApp CRM tables.
--
-- The existing profiles RLS policy controls which ROW can be updated, but it
-- does not by itself stop an authenticated user from changing platform_role on
-- their own row. Column privileges close that gap; Super Admin role changes use
-- the validated RPC below.

-- Remove broad browser UPDATE access, then allow ordinary profile fields only.
revoke update on table public.profiles from anon, authenticated;
grant update (full_name, phone) on table public.profiles to authenticated;

create or replace function public.admin_set_platform_role(
  p_user_id uuid,
  p_platform_role text
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not public.is_super_admin() then
    raise exception 'Only MYDIGI Super Admin can change platform roles';
  end if;

  if p_user_id is null then
    raise exception 'A target user is required';
  end if;

  if p_platform_role is null or p_platform_role not in ('user', 'super_admin') then
    raise exception 'Invalid platform role';
  end if;

  update public.profiles
  set platform_role = p_platform_role
  where id = p_user_id;

  if not found then
    raise exception 'Target profile was not found';
  end if;

  return true;
end;
$$;

revoke all on function public.admin_set_platform_role(uuid, text) from public, anon;
grant execute on function public.admin_set_platform_role(uuid, text) to authenticated;

-- Verification: authenticated users cannot directly update platform_role;
-- the guarded Super Admin RPC is executable by signed-in users (and rejects
-- non-admin callers internally).
select
  has_table_privilege('authenticated', 'public.profiles', 'update') as authenticated_has_broad_profile_update,
  has_column_privilege('authenticated', 'public.profiles', 'full_name', 'update') as authenticated_can_update_full_name,
  has_column_privilege('authenticated', 'public.profiles', 'phone', 'update') as authenticated_can_update_phone,
  has_column_privilege('authenticated', 'public.profiles', 'platform_role', 'update') as authenticated_can_update_platform_role,
  has_function_privilege('authenticated', 'public.admin_set_platform_role(uuid,text)', 'execute') as role_admin_rpc_available;
