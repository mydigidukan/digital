-- MYDIGI DUKAN · Required shop contact details
-- Run this migration in the Supabase SQL Editor before using the updated registration form.
alter table public.shops
  add column if not exists whatsapp_phone text,
  add column if not exists alternate_phone text,
  add column if not exists email text,
  add column if not exists pincode text;

comment on column public.shops.whatsapp_phone is 'Required 10-digit WhatsApp contact supplied during shop registration.';
comment on column public.shops.alternate_phone is 'Optional alternate contact number supplied during shop registration.';
comment on column public.shops.email is 'Required shop/business email supplied during shop registration.';
comment on column public.shops.pincode is 'Required six-digit Indian PIN code for the shop address.';
