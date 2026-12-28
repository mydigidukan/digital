-- MYDIGI Dukan migration 022: secure initial shop registration fields
-- Migration 020 protects UPDATE. This closes the separate INSERT path.
-- Non-admin users may create only their own unpublished draft shop.
-- Run after migration 021. Safe to re-run.

create or replace function public.protect_shop_registration_insert()
returns trigger
language plpgsql
set search_path = public
as $$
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
end;
$$;

revoke all on function public.protect_shop_registration_insert() from public, anon, authenticated;

drop trigger if exists protect_shop_registration_insert on public.shops;
create trigger protect_shop_registration_insert
before insert on public.shops
for each row execute function public.protect_shop_registration_insert();

select
  exists (
    select 1
    from pg_trigger t
    join pg_class c on c.oid = t.tgrelid
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname = 'shops'
      and t.tgname = 'protect_shop_registration_insert'
      and not t.tgisinternal
  ) as shop_registration_insert_guard_ready,
  has_function_privilege(
    'authenticated',
    'public.protect_shop_registration_insert()',
    'execute'
  ) as trigger_function_exposed_to_authenticated;
