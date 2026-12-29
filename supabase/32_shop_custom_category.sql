-- MYDIGI DUKAN · Custom shop category support
-- Run this migration in the Supabase SQL Editor before using the updated registration form.
alter table public.shops
  add column if not exists custom_category text;

comment on column public.shops.custom_category is
  'Optional seller-defined category detail, used when business_category is Others.';
