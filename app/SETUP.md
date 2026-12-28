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
10. `supabase/10_shop_subscriptions.sql` — subscription plans and shop entitlement records.
11. `supabase/11_table_grants_and_rls_recursion_fix.sql` — authenticated table grants and recursion-free delivery access.
12. `supabase/12_local_logistics.sql` — separate pickup and transporter-handover workflow.
13. `supabase/13_secure_order_delivery_proof.sql` — mandatory OTP or private photo/signature proof for MYDIGI-controlled customer-order delivery.
14. `supabase/14_mydigi_delivery_proof_guard.sql` — database trigger blocks MYDIGI-managed delivery from becoming delivered without a proof record.
15. `supabase/15_bind_pod_to_mydigi_order_state.sql` — restricts partner transitions and proof completion to the active MYDIGI-controlled dispatched order.
16. `supabase/16_restrict_delivery_proof_upload.sql` — restricts private proof uploads to an active partner's picked-up, dispatched MYDIGI delivery.
17. `supabase/17_active_partner_cod_visibility.sql` — removes COD history visibility from inactive delivery partners.
18. `supabase/18_force_secure_checkout_rpc.sql` — revokes direct order/order-item inserts and requires customers to use the validated checkout RPC.
19. `supabase/19_force_order_changes_through_rpcs.sql` — revokes direct browser updates to orders and order items; validated RPCs remain available.
20. `supabase/20_protect_shop_platform_fields.sql` — protects shop ownership, slug and approval/publication fields from shop-owner changes while preserving shop settings and Super Admin review.
21. `supabase/21_restrict_order_deletion.sql` — removes direct browser deletion of order records; preserve order history for auditability.
22. `supabase/22_secure_shop_registration_insert.sql` — forces non-admin shop registrations to create only their own unpublished draft shops.
23. `supabase/23_restrict_shop_category_deletion.sql` — removes unused browser deletion privileges for shops and global categories.
24. `supabase/24_multi_destination_delivery.sql` — adds customer delivery destination and transporter receipt proof.
25. `supabase/25_order_expiry_and_cancellation.sql` — reservation expiry and guarded cancellation RPCs.
26. `supabase/26_local_logistics_private_proofs.sql` — private Local Logistics proof uploads and job-bound evidence validation.
27. `supabase/27_whatsapp_campaigns.sql` — prospect business contacts, consent preferences and campaign history tables; browser access is blocked.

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
- WhatsApp Campaign Manager source is committed: category tagging, consent evidence, approved-template lookup, individual previews, 25-recipient campaigns, manual send confirmation, campaign history and webhook status/opt-out handling. SQL 027 and Edge Function deployment/secrets are still required.

## Not yet live / important limitations
- Supabase migrations 001–027 are tracked in the migration sequence. Migrations 001–025 have been reported as applied with their recorded verification checks. Migration 026 is pending manual execution; migration 027 is committed and pending manual execution. A successful GitHub Pages deployment does not mean Supabase is configured.
- Cashfree gateway / marketplace split settlement is not integrated. MYDIGI must not collect or hold independent shops' funds without the appropriate provider-approved structure.
- MYDIGI-controlled delivery uses migration 007 for partner registration and assignment, migration 009 for COD collection recordkeeping, and migration 013 for mandatory delivery proof. After migration 013 is applied, the assigned active partner can complete delivery only through verified customer OTP or a private photo/signature upload. Customer order history shows the OTP request action and proof record. The customer currently sees the OTP in their authenticated order page; automatic SMS/WhatsApp delivery is not integrated. Live GPS and automated bank settlement remain future stages.
- GST invoicing, returns/refunds automation, service bookings/quotations and industry-specific workflows are not yet implemented.
- The `/demo/` route is a visual preview and uses sample data; it is not a live commerce backend.

## WhatsApp Campaign Manager — migration 027 and Edge Function

The Super Admin CRM now contains a WhatsApp Campaign tab in source. It is not live until the SQL migration and Edge Function are applied/deployed.

### Secure setup sequence

1. Apply migration 026 first and verify all six Local Logistics proof checks.
2. Apply `supabase/27_whatsapp_campaigns.sql` and confirm its six verification values.
3. Link the Supabase CLI to project `yvvfohrfrvvumthpnkov`.
4. Deploy the Edge Function:

```bash
supabase link --project-ref yvvfohrfrvvumthpnkov
supabase functions deploy whatsapp-campaigns --no-verify-jwt
```

5. Set these secrets in Supabase Edge Function secrets. Never put their values in GitHub, browser code, or chat:

- `META_WHATSAPP_ACCESS_TOKEN` — permanent System User token with the required WhatsApp permissions.
- `META_WHATSAPP_PHONE_NUMBER_ID`
- `META_WHATSAPP_BUSINESS_ACCOUNT_ID` — WABA ID.
- `META_APP_SECRET` — Meta app secret used to verify webhook signatures.
- `META_WEBHOOK_VERIFY_TOKEN` — a strong random string chosen for webhook verification.
- `META_GRAPH_API_VERSION` — the supported Graph API version enabled for the Meta app (format such as `vXX.X`).

Supabase supplies `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` to the Edge Function runtime. Do not add these to the website.

6. In Meta Developer Dashboard, configure the WhatsApp Business Account webhook callback as:

`https://yvvfohrfrvvumthpnkov.supabase.co/functions/v1/whatsapp-campaigns`

Use the same `META_WEBHOOK_VERIFY_TOKEN` and subscribe to the `messages` webhook field. The endpoint validates Meta's `X-Hub-Signature-256` using `META_APP_SECRET`. Confirm the app is subscribed to the correct WABA.

### Campaign safeguards and current scope

- The Super Admin CRM manages a separate prospective-business contact list (not limited to registered MYDIGI tenant shops). It supports CSV import with columns `Business Name,Phone,Category`; 10-digit Indian mobile numbers are normalized to +91, and imported contacts start with UNKNOWN consent. Admin can tag categories (Kirana, Food, Clothing, Restaurant, Book, Bakery, Other), record consent source/evidence, and suppress opted-out contacts.
- Unknown consent is not eligible. The server re-checks consent immediately before each send.
- One campaign is limited to 25 recipients. Campaign creation does not send messages; the Super Admin must separately confirm Send.
- Only Meta templates currently returned as `APPROVED` are listed. Templates with unsupported media/dynamic non-body parameters are excluded.
- Messages are sent one-by-one from the Edge Function; the permanent token never reaches the browser.
- Delivery/read/failure callbacks update recipient history. Inbound STOP/refusal keywords update the shop preference to opted out.
- The first campaign requires valid contact phone numbers and recorded marketing opt-in evidence. A phone number in the prospect CSV is not permission.
- Test send and a controlled 25-shop campaign remain operational steps; source code being committed does not mean the function is deployed or sending is enabled.

### Edge Function secrets example

Run `supabase secrets set` with the secret names above and your actual values in your local terminal. Do not paste the real token into a SQL migration or GitHub file.

## Image uploads
The shop-media bucket accepts JPG, PNG and WebP images with a 5 MB per-file limit. Upload permissions are tenant-scoped; do not make the bucket or tenant folders broadly writable. Owners can upload from a mobile camera or gallery through the browser file picker.


## Delivery screens
- Super Admin dispatch: `/app/admin/delivery/`
- Delivery partner dashboard: `/app/delivery/`
- Run migrations 008 and 009 after migration 007. Partner accounts must already exist as normal MYDIGI login profiles before the Super Admin registers them as delivery partners. These screens depend on migrations 007 and 008 being applied in Supabase.


### Subscription foundation (migration 010)

Creates configurable Starter, Growth and Business plan records and one subscription entitlement per shop. The Super Admin CRM includes a subscription visibility tab. Migration 010 records plan/status dates only; it does not collect subscription payments or automatically suspend shops. Plan prices are placeholders (₹0) and must be configured before commercial launch.


### Migration 013 — standard customer-order proof of delivery

- Creates a private `delivery-proofs` Storage bucket and a restricted `order_delivery_proofs` record for each completed MYDIGI-controlled customer delivery.
- Customer requests a short-lived OTP from their own authenticated order history. The OTP is never displayed to the delivery partner by the system; the customer shares it at handover.
- Assigned active delivery partner verifies the OTP, or uploads a delivery photo / drawn signature. Only then are the assignment and order marked delivered.
- Direct partner status updates to `delivered` are rejected.
- Customer, shop manager and Super Admin can read proof metadata under RLS; private proof files are restricted to involved parties.
- Current OTP delivery is in-app display to the authenticated customer. SMS/WhatsApp OTP sending requires an approved provider and credentials.
- Migration 013 was applied and all five verification columns returned true. Migration 014 must be run manually after migration 013; confirm `delivery_proof_guard_ready=true` and `trigger_function_exposed_to_authenticated=false`.


### Migration 014 — database-level delivery proof guard

A database trigger prevents any update from changing a MYDIGI-controlled delivery order to `delivered` unless a corresponding `order_delivery_proofs` row exists. This adds protection beyond the delivery dashboard's button visibility and the partner RPC. Run migration 014 manually after migration 013 and verify both returned fields: `delivery_proof_guard_ready=true` and `trigger_function_exposed_to_authenticated=false`.


### Migration 015 — delivery state binding

Migration 015 strengthens the partner status and proof-completion RPCs. It verifies the linked order is a MYDIGI-controlled customer delivery, enforces the ready-to-dispatched pickup transition, and requires the order to remain dispatched when OTP/photo/signature proof is completed. Run after migration 014 and confirm all three RPC verification fields return true.


### Migration 016 — proof upload restriction

Migration 016 tightens the Storage upload authorization helper. A partner can upload a delivery-proof object only when the partner is active and assigned to that order, the assignment is picked up, and the order is dispatched with MYDIGI delivery control and delivery fulfilment. Run it after migration 015 and confirm both verification fields return true.


### Migration 017 — COD history access

Migration 017 updates the COD collection read policy so delivery-partner visibility requires the partner to remain active and assigned to the order. Customers, shop managers and Super Admin retain their existing visibility. Run after migration 016 and confirm `cod_visibility_policy_ready=true`.


### Migration 018 — secure checkout enforcement

Migration 018 removes direct `INSERT` privileges on `orders` and `order_items` for browser roles and drops the permissive customer insert policies. Authenticated customers continue to place orders through `place_customer_order(...)`, which validates the shop, product, price and available stock inside the database. Run after migration 017 and confirm both direct-insert privilege checks are false, both insert-policy removal checks are true, and `secure_checkout_rpc_executable=true`.


### Migration 019 — order mutation through validated RPCs

Migration 019 revokes direct browser `UPDATE` privileges on `orders` and `order_items`. Shop order progression, acceptance/rejection, delivery status, COD recording and settlement continue through their authenticated SECURITY DEFINER RPCs. This prevents shop clients from directly changing protected order fields such as totals, payment state or delivery settings. Run after migration 018 and confirm both direct-update privilege checks are false and all five RPC execution checks are true.


### Migration 020 — protect shop platform fields

Migration 020 adds a database trigger that prevents shop owners/managers from changing the shop owner account, shop slug, or platform-controlled approval/publication fields. A shop owner may still submit an activation request (status `pending`, unpublished) and edit normal business settings, including phone, address, description and Local Logistics settings. Only a Super Admin may activate, publish, suspend, expire or transfer a shop. Run after migration 019 and confirm `shop_platform_fields_guard_ready=true` and `trigger_function_exposed_to_authenticated=false`.


### Migration 021 — preserve order records

Migration 021 revokes direct `DELETE` privileges on `orders` from browser roles (anon and authenticated). The current CRM has no order-deletion workflow; preserving order records supports customer support, COD reconciliation and audit history. Run after migration 020 and confirm both `authenticated_can_delete_orders=false` and `anon_can_delete_orders=false`.


### Migration 023 — preserve shops and global categories

Migration 023 revokes direct browser-role DELETE privileges on shops and global categories. The current CRM has no shop-delete action and no category-management/delete screen; retain records and use a deliberate future admin workflow if archival or deletion is ever required. Run after migration 022 and confirm all four deletion privilege checks return false.


### Migration 022 — secure initial shop registration

Migration 022 complements migration 020. It protects the INSERT path so a non-admin can create only a shop owned by their authenticated account, with `status='draft'` and `is_published=false`. Only Super Admin can create a shop with platform-controlled approval/publication values. Run after migration 021 and confirm `shop_registration_insert_guard_ready=true` and `trigger_function_exposed_to_authenticated=false`.


### Migration 024 — multi-destination delivery and carrier handover proof

Migration 024 keeps customer orders in the normal checkout flow while allowing delivery destinations beyond home: office/business, bus stand, railway station, transporter, logistics agency/drop point and other named destinations. The checkout stores destination type, destination name, full address and optional receiver details in the existing `orders.delivery_address` JSON field. MYDIGI-managed delivery still uses the assigned delivery-partner workflow. For a handover to a transporter or station, the partner can submit a photo of the receipt together with its reference number; direct recipient delivery can continue using customer OTP, photo or signature.

Pickup remains shop collection and cannot be selected as MYDIGI-managed delivery. The separate Local Logistics module remains a pickup-from-sender to transporter/station handover service; it is not merged into customer order checkout. Run migration 024 after migration 023. User confirmed all three verification fields true: `secure_checkout_rpc_ready`, `delivery_proof_rpc_ready` and `receipt_proof_constraint_ready`.


### Migration 025 — reservation expiry and cancellation controls

Migration 025 adds controlled cancellation metadata to customer orders and Local Logistics jobs. A customer may cancel a customer order only while it is still `placed`; the stock reservation is released. Shop acceptance now checks that every order line has a live reservation. If a reservation has expired or is missing, the order is moved to `cancelled`, reservations are released and the shop dashboard reports that the order expired. The customer order history and shop dashboard also run a role-scoped expiry sweep when opened.

A Local Logistics requester, participating shop manager or Super Admin may cancel a job only before pickup (requested, accepted, assigned or partner_accepted). After pickup, the workflow must be handled as a failed/exception case rather than silently cancelled. Migration 025 does not automatically refund a paid Local Logistics fee; any refund must be reconciled separately. Run after migration 024 and confirm all six verification fields are true.


### Migration 026 — private Local Logistics proof files

Migration 026 creates a private `local-logistics-proofs` storage bucket (5 MB; JPG, PNG and WebP), restricts uploads to the assigned active partner while the job is awaiting pickup or handover, and permits evidence reads only for the requester, participating shop manager, Super Admin or assigned partner. The partner update RPC verifies that any supplied pickup or handover file path belongs to that job and exists in the private bucket. The Local Logistics page uploads proof images directly to this bucket and opens evidence through short-lived signed URLs. Local Logistics does not claim automated OTP verification: accepted handover methods are photo, signature image or transporter receipt/reference. Run after migration 025 and confirm all six verification fields are true.
