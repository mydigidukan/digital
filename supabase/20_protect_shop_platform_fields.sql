-- MYDIGI Dukan migration 020: protect shop ownership and platform review fields
-- Run after migration 019. Shop owners may edit business settings, but only
-- a Super Admin may activate/publish, suspend, expire, transfer, or rename a shop slug.

create or replace function public.protect_shop_platform_fields()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if not public.is_super_admin() then
    if new.id is distinct from old.id
       or new.owner_id is distinct from old.owner_id
       or new.slug is distinct from old.slug
       or new.created_at is distinct from old.created_at then
      raise exception 'Only MYDIGI Super Admin can change protected shop identity fields';
    end if;

    -- Shop owners may submit or resubmit an activation request, but cannot
    -- activate, publish, suspend, or expire a shop themselves.
    if new.status is distinct from old.status
       and not (new.status = 'pending' and new.is_published = false) then
      raise exception 'Only MYDIGI Super Admin can change shop approval status';
    end if;

    if new.is_published is distinct from old.is_published
       and new.is_published is distinct from false then
      raise exception 'Only MYDIGI Super Admin can publish a shop';
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public.protect_shop_platform_fields() from public, anon, authenticated;

drop trigger if exists protect_shop_platform_fields on public.shops;
create trigger protect_shop_platform_fields
before update on public.shops
for each row execute function public.protect_shop_platform_fields();

select
  exists (
    select 1
    from pg_trigger t
    join pg_class c on c.oid = t.tgrelid
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname = 'shops'
      and t.tgname = 'protect_shop_platform_fields'
      and not t.tgisinternal
  ) as shop_platform_fields_guard_ready,
  has_function_privilege(
    'authenticated',
    'public.protect_shop_platform_fields()',
    'execute'
  ) as trigger_function_exposed_to_authenticated;
