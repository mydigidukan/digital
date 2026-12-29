# MYDIGI Dukan — Test Start Guide

## 1. Confirm the database prerequisites

This project already has its base schema and earlier order/security migrations. In the Supabase Dashboard, open the project whose reference is `yvvfohrfrvvumthpnkov`, then open **SQL Editor**.

Run the complete contents of [supabase/TEST_START_SETUP.sql](supabase/TEST_START_SETUP.sql).

The final result row must show:
- `marketplace_category_ready = true`
- `shop_media_bucket_ready = true`
- `shop_media_upload_policy_ready = true`
- `shop_platform_guard_ready = true`
- `shop_registration_guard_ready = true`
- `shops_rls_enabled = true`
- `products_rls_enabled = true`
- `orders_rls_enabled = true`
- `authenticated_can_delete_orders = false`
- `super_admin_account_exists = true`

If `super_admin_account_exists` is false, promote the intended MYDIGI admin account once in SQL Editor (replace the email with the exact Auth login email):

```sql
update public.profiles
set platform_role = 'super_admin'
where id = (select id from auth.users where email = 'YOUR_ADMIN_LOGIN_EMAIL');
```

Do not put a service-role key in website code.

**Public showroom read access:** After migrations 001–035, run [supabase/36_public_showroom_column_grants.sql](supabase/36_public_showroom_column_grants.sql). It grants the anonymous website role access only to the shop/product columns used by the public homepage and showroom. Existing RLS policies still restrict rows to active/published shops and published/available products; owner phone/email and product stock quantities remain private. Verify this before testing the showroom without signing in.

**Prerequisite warning:** `TEST_START_SETUP.sql` expects `supabase/schema.sql` and `supabase/02_auth_and_shop_setup.sql`, plus the existing order/security schema and RPC migrations, to have been applied already. If those base migrations are missing, stop and apply the repository migrations in their numbered order first; do not run a random subset.

## 2. Test shop onboarding and product uploads

1. Open the [MYDIGI main website](https://mydigidukan.github.io/digital/).
2. Sign in with a dedicated test seller account and register a test shop.
3. Confirm the new shop appears as **draft / unpublished** in the Shop Owner Portal.
4. Sign in to the Admin CRM with the Super Admin account and use **Approve & publish** for that test shop.
5. Return to the Shop Owner Portal and add 2–3 sample products. Test price, stock, unit, description and JPG/PNG/WebP photos (maximum 5 photos per save, 5 MB each).
6. Publish each sample product.
7. Open the shop's public catalogue and confirm only published/available products are visible.

## 3. Test customer ordering

1. Open the public shop catalogue in a separate browser session and sign in with a dedicated test customer account.
2. Add a sample product to the cart and place a small **COD** test order.
3. Confirm the order appears in the Shop Owner Portal, Admin CRM and customer's My Orders page.
4. Test shop acceptance and status progression. Test cancellation while the order is still in the placed state.
5. If testing delivery, use a test address and select the correct delivery controller. Do not assume MYDIGI-managed delivery is operational until an active delivery partner is configured and assigned.

## 4. Test logistics separately

Create a low-risk test local-logistics job. Confirm it appears in the Logistics Portal, assign an active test partner from the Admin view, then verify the partner can update only their assigned job. This is a separate workflow from a shop marketplace order.

## 5. What this test does not certify

- Online payment gateway settlement is not certified by a COD test.
- Live delivery coverage, partner availability, real customer notifications and production fulfilment are not certified by a successful page load.
- GitHub Pages deployment success does not prove Supabase policies/RPCs are installed; the SQL readiness result and actual end-to-end test are required.

Use test products, test accounts and COD only during the first pass. Do not upload the full live catalogue until the sample shop passes the above checks.
