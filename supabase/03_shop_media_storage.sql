-- MYDIGI Dukan migration 003: shop media bucket and tenant-scoped upload permissions
-- Run after schema.sql and 02_auth_and_shop_setup.sql.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'shop-media',
  'shop-media',
  true,
  5242880,
  array['image/jpeg','image/png','image/webp']
)
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

-- Public storefronts can display approved shop/product images.
drop policy if exists "shop media public read" on storage.objects;
create policy "shop media public read"
on storage.objects for select
using (bucket_id = 'shop-media');

-- Upload path must begin with the shop UUID: {shop_id}/{file_name}
drop policy if exists "shop owners upload own media" on storage.objects;
create policy "shop owners upload own media"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'shop-media'
  and (storage.foldername(name))[1] is not null
  and public.can_manage_shop(((storage.foldername(name))[1])::uuid)
);

drop policy if exists "shop owners update own media" on storage.objects;
create policy "shop owners update own media"
on storage.objects for update to authenticated
using (
  bucket_id = 'shop-media'
  and (storage.foldername(name))[1] is not null
  and public.can_manage_shop(((storage.foldername(name))[1])::uuid)
)
with check (
  bucket_id = 'shop-media'
  and (storage.foldername(name))[1] is not null
  and public.can_manage_shop(((storage.foldername(name))[1])::uuid)
);

drop policy if exists "shop owners delete own media" on storage.objects;
create policy "shop owners delete own media"
on storage.objects for delete to authenticated
using (
  bucket_id = 'shop-media'
  and (storage.foldername(name))[1] is not null
  and public.can_manage_shop(((storage.foldername(name))[1])::uuid)
);
