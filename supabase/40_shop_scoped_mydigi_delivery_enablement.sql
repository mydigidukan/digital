-- Shop-level opt-in for MYDIGI-managed delivery.
-- Checkout RPC rejects MYDIGI delivery unless this flag is enabled.

alter table public.shops
  add column if not exists mydigi_delivery_enabled boolean not null default false;

-- The deployed place_customer_order function was updated in the same migration
-- through Supabase. See PROJECT_COMPLETION_CHECKLIST.md for the function guard.
