# MYDIGI Dukan — setup and current build status

## Live app routes
- `/` — public landing page.
- `/demo/` — static role-based preview (sample data only).
- `/app/` — customer/shop-owner sign-in and account creation.
- `/app/workspace/` — authenticated role-aware workspace.
- `/app/showroom/` — customer shop and product discovery, cart and checkout.
- `/app/orders/` — customer order history and tracking.
- `/app/shop/` — shop-owner dashboard: shop details, catalogue, photos and recent orders.
- `/app/shop/create/` — shop registration.
- `/app/admin/` — MYDIGI Super Admin CRM.

Base URL: https://mydigidukan.github.io/digital/

## Supabase connection
The browser app reads its project URL and publishable key from `app/config.js`.
Use only the Supabase publishable key (or legacy anon key) in browser code. Never put a service-role or secret key in this repository.

## Required SQL setup — run in this exact order
In Supabase Dashboard → SQL Editor, run each complete file from this repository in order:

1. `supabase/schema.sql` — base multi-tenant tables and RLS.
2. `supabase/02_auth_and_shop_setup.sql` — auth profile/shop-owner setup and protected platform-role handling.
3. `supabase/03_shop_media_storage.sql` — tenant-scoped shop and product image storage bucket/policies.
4. `supabase/04_secure_customer_checkout.sql` — secure customer checkout RPC.
5. `supabase/05_stock_reservation_and_shop_acceptance.sql` — stock reservation plus shop accept/reject RPCs.
6. `supabase/06_shop_order_progress.sql` — secure order progression from accepted through preparation, ready, dispatch and delivery/collection.
7. `supabase/07_platform_delivery_assignments.sql`
8. `supabase/08_delivery_partner_read_access.sql` — assigned delivery-partner read access.
9. `supabase/09_cod_collection_and_settlement.sql`
10. `supabase/10_shop_subscriptions.sql` — secure COD collection records and shop settlement confirmation.

Do not skip or reorder migrations. Re-running a migration may not be safe if it contains one-time policies/triggers; inspect any SQL error before retrying. The GitHub deployment does not execute Supabase SQL automatically.

## Authentication and first Super Admin
Enable Email/Password under Supabase Authentication. Set the Site URL to the deployed app origin and add the deployed app paths to the redirect allow-list as required by Supabase.

Create the first account through `/app/` and confirm its email if confirmation is enabled. Then, once only, promote that account from the Supabase SQL Editor by replacing the email below:

```sql
alter table public.profiles disable trigger protect_profile_platform_role;

update public.profiles
set platform_role = 'super_admin'
where id = (
  select id from auth.users
  where lower(email) = lower('YOUR_LOGIN_EMAIL')
);

alter table public.profiles enable trigger protect_profile_platform_role;
```

Verify that exactly one profile row was updated. Do not disable this protection for normal account management.

## Current implemented workflows
- Multi-tenant shop registration as a private draft, with shop logo/banner upload.
- Shop-owner product create/edit/delete, price, stock, unit, publication toggle and up to five product photos.
- Customer showroom with published shops/products, product photos, a one-shop-per-cart checkout and delivery/pickup choice.
- Checkout currently requires a signed-in customer and supports COD or shop UPI. The current checkout RPC reserves stock; the shop can accept (commit stock deduction) or reject (release reservation).
- Customer order history and basic status timeline.
- Shop-owner dashboard shows recent orders and provides accept/reject, preparation, ready, dispatch and delivery/collection actions. Dispatch actions are limited to shop-controlled delivery; MYDIGI-controlled delivery waits for a future platform dispatch module.
- Super Admin CRM provides initial shop review/status controls and platform-level listings.

## Not yet live / important limitations
- Supabase migrations 001–007 must be run manually before the database-backed workflows can work. A successful GitHub Pages deployment does not mean Supabase is configured.
- Cashfree gateway / marketplace split settlement is not integrated. MYDIGI must not collect or hold independent shops' funds without the appropriate provider-approved structure.
- MYDIGI-controlled delivery has its first database foundation in migration 007: Super Admin can register an existing profile as a delivery partner and assign a ready MYDIGI-delivery order; a partner can accept/decline, pick up and mark delivered through secured RPCs. The partner dashboard and Super Admin assignment UI are built. Migration 009 adds COD collection recording by the assigned delivery partner and shop confirmation when cash is received. This is a recordkeeping workflow only: it does not transfer or hold funds. Live GPS and automated bank settlement remain future stages.
- GST invoicing, returns/refunds automation, service bookings/quotations and industry-specific workflows are not yet implemented.
- The `/demo/` route is a visual preview and uses sample data; it is not a live commerce backend.

## Image uploads
The shop-media bucket accepts JPG, PNG and WebP images with a 5 MB per-file limit. Upload permissions are tenant-scoped; do not make the bucket or tenant folders broadly writable. Owners can upload from a mobile camera or gallery through the browser file picker.


## Delivery screens
- Super Admin dispatch: `/app/admin/delivery/`
- Delivery partner dashboard: `/app/delivery/`
- Run migrations 008 and 009 after migration 007. Partner accounts must already exist as normal MYDIGI login profiles before the Super Admin registers them as delivery partners. These screens depend on migrations 007 and 008 being applied in Supabase.


### Subscription foundation (migration 010)

Creates configurable Starter, Growth and Business plan records and one subscription entitlement per shop. The Super Admin CRM includes a subscription visibility tab. Migration 010 records plan/status dates only; it does not collect subscription payments or automatically suspend shops. Plan prices are placeholders (₹0) and must be configured before commercial launch.
