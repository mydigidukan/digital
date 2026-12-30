# MYDIGI Dukan — Basic Business Activities (14)

> **These 14 activities are the BASIC, top-level business activities of MYDIGI Dukan.**
> They describe what the three real user categories do. They are the product-requirement structure and must remain at the top of this data sheet.
>
> **The 36 activities below are the DETAILED BIFURCATION / implementation breakdown of these basic activities.**
> The 36 are not a replacement for the 14 basic activities and must be mapped back to them. A technical checklist item is not considered complete merely because a database object or source-code component exists; the corresponding real business activity must work for its intended user.

## A. Shop owner — 5 basic activities

1. Set up and manage the shop's online showroom.
2. Add and manage products/services, prices and stock.
3. Receive, confirm and manage customer orders.
4. Manage checkout, payments and collections.
5. Manage delivery: own delivery staff or MYDIGI delivery as a service.

## B. Seller / Manufacturer — 4 basic activities

6. Register and manage the seller/manufacturer profile.
7. List and manage products, prices and availability.
8. Receive and process purchase orders from buyers/shops.
9. Manage dispatch, delivery and order/payment status.

## C. Real end user / Buyer — 5 basic activities

10. Discover shops, sellers and products.
11. Browse, compare and select products/services.
12. Purchase and complete checkout.
13. Choose delivery as a service and track the order.
14. Receive the order, view order history and reorder.



## Current status against the 14 BASIC activities — 30 December 2026

**Status rule:** Green = real role workflow verified; Yellow = implementation/source or backend evidence exists but full real-user workflow is not verified; Red = required workflow is absent.

| # | Basic activity | Status | Evidence / exact remaining gap |
|---:|---|:---:|---|
| 1 | Shop online showroom setup and management | Yellow | Shop setup, approval and owner/manager preview are implemented; separate-account preview test remains pending. |
| 2 | Products/services, prices and stock | Yellow | Shop product CRUD and stock-reservation guard have backend smoke evidence; full owner browser workflow remains pending. |
| 3 | Receive, confirm and manage customer orders | Yellow | Checkout and shop order-control RPCs have transaction smoke evidence; real customer-to-shop browser flow remains pending. |
| 4 | Checkout, payments and collections | Yellow | COD and shop-UPI paths exist. The live checkout RPC now independently rejects Shop UPI when the shop has no configured UPI ID; authenticated-only execution was rechecked. Payment confirmation/settlement browser tests remain pending. |
| 5 | Own delivery staff or MYDIGI delivery service | Yellow | Both delivery-control paths and assignment/status RPCs exist; real two-account tests remain pending. |
| 6 | Seller/manufacturer profile | Yellow | Existing `shops` table supports `business_type` = seller/manufacturer. Registration form now lets the business choose Shop / Retail, Seller / Wholesaler or Manufacturer and saves the selected type. Real registration and Super Admin approval test remains pending. |
| 7 | Seller/manufacturer product, price and availability management | Yellow | Seller/manufacturer businesses use the existing tenant-isolated `products` catalogue and Shop Owner product/price/stock/availability controls. Separate role-based browser test remains pending. |
| 8 | Seller/manufacturer receives/processes buyer/shop purchase orders | Yellow | Separate `purchase_orders` / `purchase_order_items`, buyer submission, seller accept/reject, stock deduction on acceptance, status workflow and payment reporting/confirmation RPCs are deployed. Purchase-order workspace is live. The supplier selector requires active/published sellers or manufacturers; the buyer-business selector now shows only active shops the signed-in user can manage, and incoming PO classification checks actual shop-management permission. Live data currently has zero active/published seller or manufacturer businesses, so no eligible supplier can populate the selector; the page shows an explicit empty state and seller-registration link. Separate buyer/seller account E2E test remains pending. |
| 9 | Seller/manufacturer dispatch, delivery and order/payment status | Yellow | Supplier PO workflow includes processing, ready, dispatched, buyer receipt confirmation, payment report/confirmation, carrier name, tracking/LR number, expected delivery date and dispatch notes. Real transport-provider integration and separate-account E2E test remain pending. |
| 10 | Discover shops, sellers and products | Yellow | Public marketplace now loads active published businesses with explicit All Businesses / Retail Shops / Sellers & Wholesalers / Manufacturers filters. Cards identify business type and open the relevant catalogue. Buyer browser discovery test remains pending. |
| 11 | Browse, compare and select products/services | Yellow | Customer showroom now supports product search, browse, selection and side-by-side comparison of 2–3 products from the same shop (price, unit, description and availability). Deployed source; real buyer browser test remains pending. |
| 12 | Purchase and complete checkout | Yellow | Secure checkout RPC and stock reservation are implemented and transaction-smoke-tested. Fixed a post-success read-back failure path that could misleadingly show checkout failure after the order had already been created, leaving the cart available for duplicate submission; the cart now clears immediately after RPC success and order-detail read-back is best-effort. Real browser purchase remains pending. |
| 13 | Choose delivery service and track order | Yellow | Delivery choice, customer order tracking and proof/OTP paths exist. Customer order history now labels each tracking stage and shows explicit rejected/cancelled terminal states instead of a blank progress bar; source committed in `96a03a8e83cdeafc8dca09c9d0b716959a04f7a2`. Real customer/partner E2E test remains pending. |
| 14 | Receive order, view history and reorder | Yellow | Customer order history now has a Buy Again action. It reloads currently published/available products from the previous order into the existing showroom cart for that shop. Deployed in commit `93c6d8916624f490dd99635f1af014fca9c44576` (workflow #318 succeeded); real buyer browser test remains pending. |

**Important:** These are the 14 BASIC requirements. The 36 detailed activities remain the implementation breakdown beneath them; none of the 14 is Green until its intended user's complete workflow is tested. Seller/manufacturer activities 6–9 are a genuine product area and must be validated through buyer/seller workflows, not treated as a security-audit task.

---

# MYDIGI Dukan — Testing-Ready Release Checklist

Last updated: 29 December 2026

## Latest evidence reconciliation — 29 December 2026

This update supersedes stale pending notes below where live checks are explicitly recorded. It does not mark end-to-end workflows complete merely because database objects exist.

- GitHub Pages: COD settlement review commit `622939f500276212ceab65e6faa7e504fe12322c` deployed successfully (workflow run #267). Shop dashboard proof display, customer order proof view and delivery-partner proof form are present in the deployed source.
- Supabase migration 026: all six migration-provided checks returned true (private bucket, upload guard, partner RPC, upload/read policies).
- Supabase migration 027: all six migration-provided checks returned true (contacts, campaigns, recipients, category index, browser read/insert blocked).
- Supabase migration 036: added column-limited `anon` SELECT for the public showroom only. Exact homepage/shop/product queries were executed under `SET LOCAL ROLE anon`; they succeeded. Shop phone/email and product stock quantity remain unreadable to anon.
- Database security inventory: every public base table checked has RLS enabled; direct browser INSERT/UPDATE/DELETE on orders and order_items is blocked; profile-role and shop-platform/registration guard triggers are present with Super Admin-only protection.
- Supabase Security Advisor live recheck (29 Dec 2026): 8 RLS-enabled/no-policy tables are intentional server-only/private tables (WhatsApp tables remain out of scope; OTP table has no browser-role grants). Two anonymous SECURITY DEFINER warnings are for `can_manage_shop` and `is_super_admin`; both are referenced by public showroom and RLS policies, so revoking anon EXECUTE without first redesigning those policies would break public reads. 27 authenticated SECURITY DEFINER warnings are role-gated application RPCs used by checkout, shop, delivery and logistics workflows; do not bulk-revoke them. Each requires role-by-role authorization tests before any privilege change. Leaked-password protection remains disabled (one Auth setting warning).
- Security Advisor still reports leaked-password protection disabled in Supabase Auth; this is a project Auth setting and was not changed by SQL.
- SECURITY DEFINER functions all have a fixed `search_path=public`. `can_manage_shop` and `is_super_admin` are required by public/RLS policy expressions; their anonymous callability is intentional for policy evaluation, not evidence that anonymous users can manage a shop. Operational RPCs remain authenticated and must pass role-specific authorization tests. No bulk permission changes were made.
- Helper authorization smoke tests (transaction-only): anonymous role returned `is_super_admin=false` and `can_manage_shop=false`; simulated ordinary shop-owner role returned `is_super_admin=false`, `can_manage_shop(own shop)=true`, `can_manage_shop(unrelated UUID)=false`. These tests do not replace real two-account/browser isolation tests.
- Performance Advisor reports RLS init-plan and multiple-permissive-policy optimization opportunities plus unused indexes. These are recorded for measured optimization later; no speculative policy/index rewrites were made.
- Storage inventory: delivery proof and Local Logistics proof buckets are private; upload/read policies are present and bound to assigned orders/jobs. Shop media remains public by design.
- Static route-link check: 11 principal HTML pages checked; no broken local file targets found. This does not replace browser interaction testing.
- KYC capture trigger smoke test: updated a test-shop description inside a transaction, confirmed its KYC snapshot row, then rolled back; no persistent data change.
- Shop approval smoke test: a regular owner created an unpublished draft; Super Admin approval changed it to active/published and the KYC snapshot recorded the approved status/review timestamp. Entire test rolled back.
- Referential integrity spot-checks: zero auth users missing profiles, zero shops missing owner profiles, zero products missing shops, zero orders missing shops, zero delivery partners missing profiles, and zero orphan order items/reservations/shop-delivery assignments.
- Transaction-only backend smoke tests passed and were rolled back: secure checkout → stock reservation → shop acceptance; customer cancellation releases reservation without reducing stock; expired reservation sweep cancels and releases stock; shop pickup status progression; shop-managed delivery status progression; shop delivery-person creation/assignment/pickup/delivery; MYDIGI-managed delivery partner assignment and customer OTP proof completion; transporter destination plus fixed delivery-fee calculation; shop COD collection and settlement status; Local Logistics create → assign → partner accept → pickup note → transporter receipt handover.
- Additional transaction-only smoke tests passed and were rolled back: shop-owner product create/update/delete; shop owner registration creates a draft/unpublished shop, owner membership and KYC snapshot; self-registration as active/published shop is blocked; shop rejection releases stock reservation; profile self-promotion and shop approval-status changes are blocked for a normal shop owner.
- Role-guard smoke tests passed and were rolled back: a regular shop owner could not self-promote to Super Admin or change the shop approval status.
- Live test-data readiness: one Super Admin profile, two active/published shops, zero published/available products, zero customer orders and zero Local Logistics jobs. Full checkout/delivery/logistics end-to-end tests cannot be completed from existing data without creating test products/orders/jobs.
- Public data cleanup still required before launch: `MYDIGI Test Shop` and `Test` are currently active/published. A direct SQL update was correctly blocked by the Super Admin-only shop approval trigger; no records were changed. Unpublish these two records through the authenticated MYDIGI Super Admin CRM before public launch; do not bypass the trigger.
- Migration 037: revoked direct API EXECUTE from `PUBLIC`, `anon` and `authenticated` on three trigger-only SECURITY DEFINER functions (`add_shop_creator_as_owner`, `capture_shop_kyc_record`, `handle_new_user`). Live privilege checks confirmed both API roles blocked; transaction smoke test confirmed owner-membership and KYC triggers still run. Test transaction rolled back.
- Migrations 028–035: live database checks confirmed the expected tables/columns/functions for inbound leads/messages, shop delivery fees and planning, marketplace categories, custom category, contact details, KYC register, KYC trigger and Super Admin read grant. These are foundation checks, not full workflow tests.
- Migration ledger note: Supabase `schema_migrations` currently lists five timestamped entries (including the recent `shops.business_type` and WhatsApp campaign updates), not the numbered `supabase/01`–`37` SQL scripts. The numbered scripts were managed separately through SQL Editor; their application state must continue to be assessed using each script's live verification checks, not by treating the migration ledger as a complete record.
- WhatsApp Campaigns is protected from unrelated edits. Its Edge Function is deployed ACTIVE at version 34. Recent code includes 100-recipient batch handling, rolling 250-unique-recipient/24-hour capacity guard, inbox/button context, fixed auto-reply, keyword auto-replies and manual replies. No message was sent in this audit.
- Phase 1 scope remains MYDIGI's own business and own CRM. Phase 2 multi-shop architecture remains planned, not being built now.
- Still required: end-to-end role tests, authorization/isolation tests, and remaining integration checks.



### Migration 038 — inactive delivery-partner proof access
- [x] Found a narrow RLS gap: the delivery-proof row policy allowed the recorded partner user to read the proof row even after their delivery-partner account was deactivated.
- [x] Applied migration 038 live and committed `supabase/38_restrict_inactive_partner_proof_reads.sql` (commit `dbc7cc580ac8927a72e454228903ce09a790ffff`). Partner read now requires both the matching assigned order and an active delivery-partner account.
- [x] Re-read live policy after application; confirmed the active-partner + assigned-order checks are present and RLS remains enabled.
- [x] Reviewed adjacent COD and Local Logistics read policies; both already require active partner status. Customer, shop-manager and Super Admin proof visibility remains unchanged.
- [ ] Full two-account inactive-partner browser denial test remains pending; policy definition and live deployment were verified, not a full role simulation.

### COD settlement UI and authorization review — 29 December 2026

- [x] Source review: the Shop Owner Portal loads COD collections scoped to the selected shop and shows settlement status; only `pending_shop` rows expose the “Confirm cash received by shop” action.
- [x] Source/live RPC review: `confirm_cod_settlement_to_shop` checks shop-management authorization and only settles a pending collection. The shop action calls this RPC after explicit confirmation.
- [ ] Real browser settlement test remains pending. The live database currently has zero orders, so there is no real COD collection to settle. The earlier transaction-only smoke test passed and was rolled back; it is not a live browser test.

### Customer showroom, order history and Super Admin access source audit — 29 December 2026

- [x] Shop-owner showroom preview source check: requires an authenticated session; verifies the requested shop belongs to the signed-in user; loads only that shop's products; labels draft/unpublished products for owner reference; hides cart, checkout and shop-navigation controls in preview mode.
- [x] Customer order-history source check: requires an authenticated user; selects orders only where `customer_id` matches that user; retrieves items and delivery-proof metadata for those returned order IDs; exposes cancellation and OTP request through server RPCs.
- [x] Super Admin CRM source check: requires an active login and a matching `profiles.platform_role = 'super_admin'` record before showing CRM controls.
- [ ] These are source-level checks only. Real browser tests with separate customer, owner and Super Admin accounts, including cross-tenant denial, remain pending.

### Backend smoke-test matrix — 29 December 2026

All PASS tests below ran inside SQL transactions and were rolled back; no temporary products, orders, shops, delivery people or logistics jobs were left in the database.

| Workflow | Result | Boundary |
|---|---|---|
| Guest homepage and showroom reads | PASS | Exact anonymous queries work; public columns only |
| Shop registration, owner membership and KYC snapshot | PASS | Transaction smoke test |
| Super Admin shop approval and KYC review snapshot | PASS | Transaction smoke test |
| Product create, update and delete | PASS | Shop-owner role, transaction smoke test |
| Customer checkout and stock reservation | PASS | Transaction smoke test |
| Shop acceptance and stock deduction | PASS | Transaction smoke test |
| Shop rejection, customer cancellation and reservation expiry | PASS | Reservations released; stock unchanged |
| Shop pickup order progression | PASS | Accepted → preparing → ready → delivered |
| Shop-managed delivery progression | PASS | Accepted → preparing → ready → dispatched → delivered |
| Shop delivery-person scheduling | PASS | Create person → assign → pickup → delivered |
| MYDIGI-managed delivery OTP | PASS | Partner assignment → pickup → customer OTP → proof row → delivered |
| Multi-destination checkout and fixed delivery fee | PASS | Transporter destination; fee and total calculated correctly |
| Shop COD collection | PASS | Payment marked paid; settlement marked settled to shop |
| Local Logistics handover | PASS | Create → assign → partner accept → pickup note → receipt handover |
| Shop owner role guards | PASS | Cannot self-promote or change approval status; cannot self-register published |
| Cross-customer / cross-shop isolation | NOT TESTED | Need at least two separate customer/shop-owner test identities and records |
| Real private-file upload and signed-link expiry | NOT TESTED | Policy inventory passed; actual Storage upload/read test remains |
| Full browser UI journey | PENDING | Live database currently has 0 published products, 0 orders and 0 Local Logistics jobs |
| External notifications and payment integrations | PENDING | Provider credentials, approvals and controlled live tests required |

This is the master release checklist. "Committed" means code exists in GitHub; it does not mean GitHub Pages deployed it or Supabase applied its SQL.

## Release gate

**Current release state: foundation in progress — NOT production-ready and NOT ready for end-to-end testing.**

Do not begin the formal test cycle until the core security, workflows, documentation and release deployment gates below are complete.

## Confirmed foundation

- [x] Multi-tenant base schema, profiles, shops, products, orders and RLS — migration 001.
- [x] Auth/profile and protected Super Admin setup — migration 002.
- [x] Shop/product media storage foundation — migration 003.
- [x] Secure customer checkout — migration 004.
- [x] Stock reservation and shop accept/reject — migration 005.
- [x] Shop order progression — migration 006.
- [x] Delivery partner registration and assignment foundation — migration 007.
- [x] Assigned partner order read access — migration 008.
- [x] COD collection and shop settlement recordkeeping — migration 009.
- [x] Subscription entitlement foundation — migration 010.
- [x] Authenticated grants and delivery RLS recursion fix — migration 011.
- [x] Local Logistics booking/assignment/handover foundation — migration 012.
- [x] User reported migrations 001–012 applied; migration 011 and 012 verification outputs were successful.
- [x] Super Admin login and test account role setup confirmed in prior project session.
- [x] Local Logistics page opened successfully on the deployed site; actual booking/assignment/handover has not been end-to-end tested.
- [x] Core routes exist: landing, auth, workspace, showroom, orders, shop owner, shop onboarding, Super Admin, delivery partner and Local Logistics.

## Standard customer-order delivery proof — current work

- [x] Migration 013 committed: private proof bucket, proof metadata table, customer OTP request, partner OTP verification and photo/signature completion RPCs.
- [x] Migration 013 blocks direct partner "delivered" status updates.
- [x] Delivery partner UI committed with OTP entry, camera/photo upload and drawn-signature option.
- [x] Customer order page committed with OTP request and proof visibility.
- [x] Verified latest GitHub Pages deployment #263 includes shop-dashboard proof display, customer proof view, delivery-partner proof form and migrations 013–017 proof guards.
- [x] User ran migration 013 in Supabase SQL Editor.
- [x] All five migration 013 verification results returned true.
- [x] Added shop-owner proof visibility to the shop dashboard (committed; live deployment still to verify).
- [x] Added migration 014 database trigger to block MYDIGI delivery completion without a proof row (applied; both verification values correct).
- [x] Added migration 015 to bind partner status transitions and proof completion to the active MYDIGI-controlled dispatched order (applied; all three verification fields returned true).
- [x] Security review found that the proof upload helper did not independently verify MYDIGI delivery control and delivery fulfilment; migration 016 closed this gap and both verification fields returned true.
- [x] COD visibility audit found inactive delivery partners could still read historical COD records; migration 017 applied and `cod_visibility_policy_ready=true`.
- [x] Checkout security audit: migration 018 applied; both direct INSERT grants are false, both permissive insert policies are removed, and the secure checkout RPC remains executable.
- [x] Order mutation security audit: migration 019 applied; direct UPDATE grants on orders/order_items are false and all five order/COD RPC checks are true.
- [x] Shop-role audit confirmed the profile trigger prevents self-promotion to Super Admin. Migration 020 shop-field guard applied; both verification values correct.
- [x] Migration 021 applied: direct browser order deletion is disabled for anon and authenticated roles.
- [x] Migration 022 applied: non-admin shop registration is restricted to own unpublished draft shops.
- [x] Migration 023 applied: direct browser DELETE on shops and global categories is disabled; all four checks returned false.
- [x] Migration 022 applied: secure initial shop registration; both verification values correct.
- [x] Migration 023 applied: revoke unused direct browser deletion privileges on shops and global categories; all four checks returned false.
- [x] Static storage configuration review: both proof buckets are private, 5 MB limit, JPEG/PNG/WebP only; upload policies require assigned partner/job authorization and read policies scope files to order/job participants. Shop dashboard and customer order page create short-lived signed URLs. [ ] Real upload/read and signed-link expiry tests with four separate role accounts remain pending.
- [ ] Add provider-based SMS/WhatsApp OTP delivery before production. Current OTP is displayed to the signed-in customer in-app.
- [ ] Review OTP expiry, retry/lockout, replacement OTP and failure handling during controlled testing.

## Remaining core development before formal testing

### Customer and shop workflows
- [ ] Review customer sign-up/login, session persistence, logout and role-aware routing.
- [ ] Review showroom discovery, category/search, shop/product availability and product detail.
- [ ] Review cart isolation (one shop per checkout), stock reservation expiry, checkout errors and order history.
- [ ] Review shop onboarding, draft/pending/active/suspended visibility and owner permissions.
- [ ] Review product CRUD, multiple images, stock, availability and publication controls.
- [ ] Review shop order accept/reject, preparation, ready and shop-managed delivery/pickup transitions.

### MYDIGI Super Admin CRM
- [ ] Audit shop approval/suspension and tenant visibility; migrations 020 and 022 must be applied and verified first.
- [ ] Audit user and role administration; ensure no user can self-promote to Super Admin.
- [ ] Audit order visibility and delivery dispatch/partner assignment.
- [ ] Audit Local Logistics requests and partner assignment.
- [ ] Audit COD ledger and subscription visibility.
- [x] Super Admin WhatsApp Campaign screen and server-side Meta Edge Function source committed; Edge Function is ACTIVE at v34 and campaign/inbox/auto-reply database tables are present. Meta template approval, credential/webhook validation and live delivery testing remain separate gates. No WhatsApp CRM code was changed during this audit.

### Delivery partner and Local Logistics
- [ ] Verify standard delivery assignment, accept/decline, pickup and mandatory proof.
- [ ] Verify COD collection is available only after delivery and correct settlement role.
- [ ] Verify Local Logistics remains a separate job workflow and cannot be confused with customer-order delivery.
- [ ] Replace Local Logistics proof URL/reference-only behavior with secure file upload/verification if this workflow is to be production-enabled.
- [ ] Verify shop-level Local Logistics opt-in and base fee behavior.

### Security and operational hardening
- [x] Inventory all table grants, RLS policies, SECURITY DEFINER functions and Storage policies; documented intentional advisor warnings and protected trigger-only functions (29 Dec 2026). Role-by-role isolation and RPC abuse tests remain pending.
- [x] Follow-up role-isolation code audit (30 Dec 2026): every public table has RLS enabled; authenticated users have no direct UPDATE on `orders` or `order_items`; delivery assignment RPCs verify the assigned partner's `user_id`, active status, order delivery-control mode and allowed state transitions; shop delivery RPCs verify `can_manage_shop` and same-shop delivery-person ownership. `public` schema CREATE is revoked from authenticated, anon and PUBLIC, so existing `SECURITY DEFINER SET search_path=public` functions cannot be shadowed by those roles. Separate-account isolation tests remain pending because there are currently no orders or delivery assignments to exercise.
- [x] Migration 019 applied: direct UPDATE privileges on orders/order_items are false; shop status, accept, reject, COD collection and settlement RPCs remain executable.
- [x] Profile self-escalation privilege closed (30 Dec 2026): authenticated users can update only `profiles.full_name` and `profiles.phone`; they cannot update `platform_role`. Live privilege checks verified the role column is not updateable. Migration `43_restrict_profile_self_update.sql` recorded. Separate-account attempt to promote a normal user remains pending.
- [x] Migration 020 applied: shop ownership, slug and approval/publication fields are protected; `shop_platform_fields_guard_ready=true`, authenticated execute=false.
- [x] Migration 021 applied: `authenticated_can_delete_orders=false`, `anon_can_delete_orders=false`.
- [x] Migration 022 applied: non-admin shop INSERT is restricted to own unpublished draft shops; both verification checks correct.
- [x] Migration 018 applied: direct INSERT privileges are false, both permissive insert policies are removed, and secure checkout RPC remains executable.
- [x] Migration 019 applied: direct UPDATE privileges on `orders` and `order_items` are revoked; protected order changes use validated RPCs.
- [ ] Confirm customer A cannot read or modify customer B's orders.
- [ ] Confirm shop A cannot read or modify shop B's catalogue/orders.
- [ ] Confirm an unassigned delivery partner cannot access or update another partner's jobs/orders.
- [ ] Confirm inactive partners lose access.
- [ ] Check input validation, duplicate requests, concurrent stock reservations and status transition integrity.
- [ ] Check private media access, file size/type validation and orphan upload cleanup.
- [ ] Review privacy/retention, failed delivery and cancellation handling.

### Commercial integrations and external dependencies
- [ ] Cashfree marketplace/split-settlement architecture, provider approval, merchant onboarding and credentials.
- [ ] SMS/WhatsApp OTP and transactional notification provider, templates, approval and credentials.
- [ ] WhatsApp live operations gate: confirm approved template, token/webhook configuration and one-recipient delivery test. Campaign code is deployed (Edge Function v34) and schema is present; no campaign message was sent in this audit.
- [ ] Email provider and sender-domain setup.
- [ ] Subscription pricing, payment collection, grace period and automatic expiry/suspension logic.
- [ ] GST invoices, returns/refunds and industry-specific workflows (later release unless explicitly included in the first launch scope).

## Database migration record

| Migration | Scope | Current record |
|---|---|---|
| 001 | Base schema and RLS | User reported applied |
| 002 | Auth and shop setup | User reported applied |
| 003 | Shop media storage | User reported applied |
| 004 | Secure checkout | User reported applied |
| 005 | Stock reservation and acceptance | User reported applied |
| 006 | Shop order progress | User reported applied |
| 007 | Delivery partner assignments | User reported applied |
| 008 | Delivery partner read access | User reported applied |
| 009 | COD collection and settlement ledger | User reported applied |
| 010 | Subscription entitlements | User reported applied |
| 011 | Table grants and RLS recursion fix | Applied; verification shared |
| 012 | Local Logistics | Applied; all four verification fields true |
| 013 | Standard customer-order proof of delivery | Applied; all five verification fields true |
| 014 | Database-level MYDIGI delivery proof guard | Applied; guard ready=true, authenticated execute=false |
| 015 | Partner action and proof bound to MYDIGI order state | Applied; all three verification fields true |
| 016 | Restrict proof uploads to active MYDIGI deliveries | Applied; both verification fields true |
| 017 | Restrict COD history to active assigned partners | Applied; `cod_visibility_policy_ready=true` |
| 018 | Force customer orders through secure checkout RPC | Applied; all five verification checks correct |
| 019 | Force order changes through validated RPCs | Applied; direct UPDATE privileges false and all five RPC checks true |
| 020 | Protect shop ownership and platform review fields | Applied; guard ready=true, authenticated execute=false |
| 021 | Revoke direct browser deletion of orders | Applied; authenticated and anon delete privileges false |
| 022 | Secure initial shop registration | Applied; guard ready=true, authenticated execute=false |
| 023 | Revoke direct browser deletion of shops and global categories | Applied; all four privilege checks false |
| 024 | Multi-destination delivery and transporter receipt proof | User confirmed all three database verification checks true |
| 025 | Reservation expiry, customer cancellation and Local Logistics cancellation | User confirmed all six database verification checks true |
| 026 | Private Local Logistics proof storage and job-bound evidence validation | Applied; all six live verification checks true (29 Dec 2026) |
| 027 | WhatsApp consent, campaign and recipient history schema | Applied; all six live verification checks true (29 Dec 2026) |
| 028 | WhatsApp inbound leads, conversations and follow-up tracking | Tables present; RLS enabled; browser reads blocked (live DB check, 29 Dec 2026) |
| 029 | Shop-configured delivery fees at checkout | Fee columns and secure checkout RPC present (live DB check, 29 Dec 2026); fee scenarios need E2E testing |
| 030 | Shop-managed delivery planning | Delivery people/assignment tables and three shop delivery RPCs present (live DB check, 29 Dec 2026); E2E testing pending |
| 031 | Marketplace business categories | `shops.business_category` present (live DB check, 29 Dec 2026) |
| 032 | Custom shop category | `shops.custom_category` present (live DB check, 29 Dec 2026) |
| 033 | Shop contact details | WhatsApp, alternate phone, email and PIN code columns present (live DB check, 29 Dec 2026) |
| 034 | Permanent shop-owner KYC register | KYC table and shop-capture trigger present (live DB check, 29 Dec 2026) |
| 035 | Super Admin KYC read access | Authenticated SELECT grant and Super Admin-only RLS policy present (live DB check, 29 Dec 2026) |
| 036 | Public showroom read access | Applied; exact anonymous shop/showroom/product queries passed with column-limited grants; private contact/stock fields remain blocked (live DB check, 29 Dec 2026) |
| 037 | Restrict direct RPC execution of trigger-only SECURITY DEFINER functions | Applied and live-verified; anon/authenticated EXECUTE blocked while all three triggers remain attached (29 Dec 2026) |
| 038 | Restrict delivery-proof reads to active assigned partners | Applied and live-verified; policy requires matching assignment and active partner (29 Dec 2026) |

## WhatsApp bulk messaging — current build

- [x] Added Super Admin CRM WhatsApp Campaign tab with a separate prospect contact list, CSV import, category tagging, consent state, recipient selection and a hard 100-recipient batch limit.
- [x] Added approved-template lookup from Meta; template must still be APPROVED at campaign creation and send time.
- [x] Added recipient-specific preview, campaign creation without auto-send, separate send confirmation and campaign history/detail view.
- [x] Added server-side Meta Cloud API sender; access token is never placed in browser code.
- [x] Added per-recipient send results, message IDs, delivery/read/failure webhook handling and STOP/refusal suppression.
- [x] Added consent evidence requirement for opt-in; unknown consent is excluded and consent is rechecked before sending.
- [x] Added migration 027 for WhatsApp contact categories, consent preferences and campaign/recipient records; browser roles have no direct access.
- [x] Migration 026 applied: all six migration-provided checks returned true on 29 December 2026.
- [x] Migration 027 applied: all six migration-provided checks returned true on 29 December 2026.
- [x] `whatsapp-campaigns` Edge Function deployed and ACTIVE at version 34 (live Supabase check, 29 December 2026).
- [ ] Configure permanent System User token, Phone Number ID, WABA ID, Meta App Secret, webhook verify token and Graph API version as Supabase secrets.
- [ ] Configure Meta webhook callback and subscribe to inbound messages/status events.
- [ ] Import/tag the selected 41 business contacts (14 Kirana plus other categories) and record valid marketing consent evidence for eligible recipients.
- [ ] Confirm Meta template status is APPROVED and appears in the Super Admin screen.
- [ ] Test one message to a consented internal/test recipient; verify send and webhook status.
- [ ] Launch the first controlled campaign to up to 100 eligible recipients, while respecting the rolling 250-unique-recipient/24-hour guard (14 Kirana plus 11 selected from other categories, subject to consent).

## External dependencies — not represented as completed

- Cashfree approval, account configuration and live credentials.
- WhatsApp Business Platform/API access, approved templates and credentials.
- SMS gateway credentials and sender/template approvals.
- Email sender/domain configuration.
- Any legal, tax, logistics-partner or marketplace agreements required for the chosen operating model.

## Deployment and test gates

- [x] Latest main commit `622939f500276212ceab65e6faa7e504fe12322c` Pages workflow #267 completed successfully (29 December 2026).
- [ ] Confirm live routes load after deployment, including customer orders and delivery partner.
- [ ] Reconcile the full numbered migration history against the database. Migrations 026 and 027 have live verification checks returning true; do not infer end-to-end completion from object presence.
- [ ] Complete a permission/security review.
- [ ] Freeze feature scope for the first test release.
- [ ] Run the formal role-by-role test plan: customer → shop owner → Super Admin → delivery partner → customer proof visibility → Local Logistics.
- [ ] Record defects and fix them in a controlled sequence; avoid unrelated UI changes during testing.

## Release policy

MYDIGI Dukan is a software platform for independent businesses. Do not describe it as a managed marketplace or claim that MYDIGI automatically handles shop fulfilment, customer funds, or delivery operations unless a separately approved operating model and integration actually provide those services.

Never mark an item complete solely because code was committed. Require the relevant database verification, deployment evidence or end-to-end test evidence.


### Multi-destination delivery — implementation status

- [x] Checkout UI now offers home, office/business, bus stand, railway station, transporter, logistics-agency/drop point and other destinations.
- [x] Destination name, full address and optional receiver details are shown to the shop owner, assigned delivery partner and customer order history.
- [x] MYDIGI delivery partner can submit a transporter/station receipt photo with a required receipt or handover reference.
- [x] Run migration 024 in Supabase; user confirmed all three returned checks true.
- [ ] Test direct-recipient OTP and transporter-receipt handover separately during the formal end-to-end test.
- [x] Migration 025 applied; user confirmed all six verification fields true.
- [x] Migration 026 applied; all six verification fields returned true in live Supabase check (29 December 2026).
- [ ] Confirm the latest GitHub Pages deployment before testing the live checkout.


### Reservation expiry and cancellation — implementation status

- [x] Customer can cancel an order only before shop acceptance; reserved stock is released.
- [x] Expired or incomplete stock reservations prevent acceptance and cancel the stale order.
- [x] Customer order history and shop dashboard trigger a permission-scoped expiry sweep.
- [x] Local Logistics requester/admin cancellation is limited to before pickup.
- [x] Migration 025 applied; user previously confirmed all six verification fields true.
- [ ] Test expiry, customer cancellation, shop acceptance race and Local Logistics cancellation during the formal test phase.


### Local Logistics proof security — migration 026

- [x] Found and documented that the previous Local Logistics UI accepted arbitrary proof URLs and the database did not verify uploaded evidence.
- [x] Added private `local-logistics-proofs` bucket and job-bound partner upload/read policies.
- [x] Updated partner RPC to verify evidence belongs to the job and exists in private storage.
- [x] Updated Local Logistics UI to upload evidence and open it using short-lived signed URLs.
- [x] Migration 026 applied; all six verification fields returned true in live Supabase check (29 December 2026).
- [ ] Test assigned partner upload, unauthorized upload denial, requester/shop/admin read access, and signed-link expiry.


### Shop Owner, delivery-partner and Local Logistics workflow audit — 29 December 2026

- [x] Shop Owner Portal source reviewed: shop list is derived from the signed-in user's ownership and owner/manager membership; Super Admin is redirected to the separate CRM.
- [x] Shop product create/update/delete and publish/hide actions are scoped to the selected shop in the UI; live RLS and RPC authorization remain the enforcement boundary.
- [x] Shop order actions use server RPCs for accept/reject/status transitions. Live function definitions check shop-management authorization and enforce valid order-state/fulfilment transitions; acceptance checks active stock reservations before deducting stock.
- [x] Shop-managed delivery scheduling is restricted by the RPC to orders for a shop the caller can manage, delivery-control='shop', eligible order states, and an active delivery person belonging to that same shop.
- [x] Shop delivery-person creation checks shop-management authorization. Shop delivery people and assignments have authenticated read policies scoped to shop managers or Super Admin.
- [x] COD collection/settlement source and RPC review: delivery-partner collection is tied to an active assigned partner and delivered order; MYDIGI-controlled delivery cannot be settled as a shop-collected event; shop settlement RPC requires shop-management authorization and pending settlement state.
- [x] Delivery Partner page requires login and an active delivery-partner account before showing assignments. Live RPC definitions check the assigned active partner, MYDIGI delivery-control mode and order state; OTP completion verifies customer-bound, unexpired OTP and limits attempts.
- [x] Local Logistics page and live RPC review: job creation requires authentication and validates an enabled shop when a shop is supplied; assignment is Super Admin-only and requires an active partner; partner transitions are bound to the assigned job; cancellation is limited to requester/shop manager/Super Admin and pre-pickup states.
- [x] Live Local Logistics RLS read policy limits job rows to requester, Super Admin, manager of the associated shop, or the active assigned delivery partner. COD, order assignment and shop delivery read policies were also checked.
- [ ] Browser tests with separate customer, shop-owner, Super Admin and delivery-partner accounts remain pending. No live order, COD record or Local Logistics job currently exists, so real workflow execution and cross-tenant denial cannot be demonstrated from current data.
- [ ] Private proof upload/read and signed-link expiry tests remain pending. This review is source + live policy/RPC-definition evidence, not an end-to-end sign-off.


### Authentication, workspace routing and shop-manager access audit — 29 December 2026

- [x] Reviewed signup/login source: email/password auth is handled by Supabase Auth; signup does not expose a role selector or Super Admin self-promotion path. Profile role is read after login; session-based workspace routing performs the role check.
- [x] Reviewed workspace routing: unauthenticated users return to login; Super Admin goes to CRM; shop accounts go to Shop Owner Portal; active delivery partners go to Delivery Partner Portal.
- [x] Found and fixed a routing gap: workspace previously detected shop access only through `shops.owner_id`, so a legitimate shop manager with a `shop_members` row could be routed as a customer. Workspace now also checks the signed-in user's owner/manager membership before falling through to delivery/customer routing.
- [x] Found and fixed the matching Local Logistics deep-link gap: shop dashboard passes `shop_id` to Local Logistics, but that page previously accepted only `owner_id`. It now permits an authenticated owner/manager membership for that exact shop; the database RPC and RLS remain the authorization boundary.
- [x] Live `shop_members` SELECT policy was checked: a member can read their own membership row; admin and shop-manager visibility remains separately guarded.
- [x] Current live data has two owner memberships and zero manager memberships. The new manager route is source-reviewed but cannot be exercised with an existing manager account in the current dataset.
- [ ] Browser test manager login → workspace → Shop Owner Portal → shop-specific Local Logistics, using a separate manager identity, remains pending.
- [ ] Signup email-confirmation/session-persistence, logout and role-aware redirects still require browser testing across separate account types.
- [ ] GitHub Pages deployment #271 for the two routing fixes completed successfully (29 December 2026). Deployment #270 was superseded/cancelled by the subsequent commit; #271 contains both fixes.


### Super Admin CRM access and administration audit — 29 December 2026

- [x] Reviewed Super Admin CRM authentication: active Supabase user required; profile lookup must return `platform_role='super_admin'` before CRM controls are shown.
- [x] Reviewed CRM data loading for businesses, profiles, orders, COD collections, subscriptions and permanent shop-owner KYC records. Load errors are surfaced instead of silently treating failed queries as empty data.
- [x] Live RLS inspection: `shops`, `profiles`, `orders`, `cod_collections`, `shop_subscriptions` and `shop_kyc_records` all have RLS enabled.
- [x] Live policy review: KYC SELECT is Super Admin-only; COD reads are limited to Super Admin, the customer/shop manager involved in the order, or the active assigned delivery partner; subscription reads are limited to Super Admin or the relevant shop manager; order reads are customer/shop/assigned-partner scoped; shop reads and updates are role/ownership scoped.
- [x] Effective browser privileges checked: anonymous SELECT is false for all six CRM tables. Authenticated direct INSERT/UPDATE/DELETE on COD and subscription records is false; direct order INSERT/UPDATE/DELETE is false. Shops and profiles retain scoped operations guarded by RLS and database triggers.
- [x] Found and corrected a misleading Users tab column heading: it said “Email ID” while rendering the profile UUID. The label now correctly reads “User ID”; no additional account data is exposed.
- [ ] Real browser test that a non-admin cannot open CRM or read CRM records remains pending; source role gate and live RLS definitions were reviewed, not separate-account browser tested.
- [ ] Verify shop approval/suspension, user/profile visibility, order visibility, COD ledger and subscription visibility in a live Super Admin browser session.
- [ ] Subscription billing, plan enforcement, renewal, grace period and automatic expiry are not implemented/sign-off items in this read-only visibility audit.


### Super Admin delivery dispatch audit — 29 December 2026

- [x] Reviewed Delivery Dispatch page: login and Super Admin profile-role check precede display of partner registration and order-assignment controls.
- [x] UI lists only orders with `delivery_control='mydigi'`, `fulfilment_type='delivery'` and `order_status='ready'`; only active partners appear in the assignment selector.
- [x] Live RPC definition review: `admin_assign_delivery_partner` independently checks Super Admin, order existence, MYDIGI delivery control, delivery fulfilment, ready status and active partner; it locks the order row before creating/updating the assignment.
- [x] Live RPC definition review: `admin_create_delivery_partner` independently checks Super Admin, non-empty name/phone and an existing profile; registering an existing partner reactivates that partner.
- [x] Both dispatch RPCs are executable by authenticated role only (not anon); both are SECURITY DEFINER with fixed `search_path=public` and explicit Super Admin checks in the function body.
- [ ] Real browser assignment/registration tests remain pending. There are currently no ready orders, and no partner registration was created or changed during this audit.
- [ ] Test non-admin RPC denial, reassignment behavior, inactive partner exclusion and delivery-partner acceptance/pickup/proof flow with separate live accounts.


### Local Logistics and subscription workflow audit — 29 December 2026

- [x] Local Logistics UI review: authenticated users can submit pickup/handover requests; shop association is optional; shop-specific requests are limited to the owner or an owner/manager membership; Super Admin sees the dispatch view rather than the booking form.
- [x] Live Local Logistics RLS review: RLS is enabled. Job SELECT is limited to requester, Super Admin, manager of the associated shop, or the active assigned delivery partner. Delivery partner rows are readable by the partner themself or Super Admin; management writes are Super Admin-only.
- [x] Live RPC review: create-job requires an authenticated requester, validates required sender/pickup/destination/parcel fields, destination type and quantity, and verifies enabled/published shop or manager access when shop_id is supplied.
- [x] Live RPC review: assignment requires Super Admin and an active partner; cancellation requires requester/shop manager/Super Admin and is blocked after pickup; partner transitions require the currently assigned active partner and enforce assigned → partner_accepted → picked_up → handed_over with required pickup/handover evidence.
- [x] Four Local Logistics RPCs are executable by authenticated role but not anon; authorization is enforced inside the SECURITY DEFINER functions, each with fixed `search_path=public`.
- [ ] No live logistics jobs currently exist; no job was created, assigned, cancelled or advanced during this audit. Separate-account browser workflow, proof upload and signed-link expiry tests remain pending.
- [x] Subscription data model and RLS reviewed: active plans are readable; plan management is Super Admin-only; subscription rows are readable by Super Admin or the relevant shop manager and managed only by Super Admin.
- [x] Subscription administration RPC `admin_set_shop_subscription` exists; it checks Super Admin, validates monthly/yearly cycle and allowed status, requires an active plan and existing shop, then upserts one subscription per shop. Anonymous execution is blocked.
- [x] Current live subscription readiness: three active plan records exist (Starter, Growth, Business), each currently priced at ₹0 monthly and yearly; there are currently zero shop subscription records.
- [ ] The CRM Subscriptions tab is a read-only listing; no UI action currently invokes `admin_set_shop_subscription`. No plan pricing or subscription was changed.
- [ ] Payment collection/gateway integration, paid activation, renewal, automated expiry/grace transitions, reminders and shop feature enforcement have not been demonstrated; do not describe subscriptions as production billing.


### Customer checkout, order creation and customer order-history audit — 29 December 2026

- [x] Source review: public showroom loads only active/published shops and available/published products; cart is single-shop; owner preview remains read-only and disables cart/checkout.
- [x] Checkout requires a signed-in customer, name/phone, fulfilment choice and delivery destination where applicable. It supports shop pickup or delivery, COD or shop UPI selection.
- [x] Live `place_customer_order` RPC review: authenticated customer required; validates fulfilment, delivery control, payment method, destination fields and cart; locks shop/product rows; rejects duplicate products, invalid quantities, unpublished/unavailable products and insufficient unreserved stock; recalculates prices and delivery fee from database values; creates order, item snapshots and stock reservations atomically.
- [x] Customer order-history source review: reads only the signed-in customer's orders and related item/proof rows; cancellation is offered only while order is placed; OTP is offered only for dispatched MYDIGI delivery and the RPC checks customer ownership and partner pickup state.
- [x] Live RPC privileges: place-order, customer-cancel, order-expiry and delivery-OTP functions are executable by authenticated role, not anon; ownership/state checks are inside the functions.
- [ ] No published/available products or live orders currently exist; no real checkout, stock race, cancellation or delivery OTP browser test could be completed. Separate customer/shop browser tests remain pending.
- [ ] Payment options currently accepted by the order RPC are `cod` and `shop_upi`; payment status is initialized as `pending`. No payment gateway/automated UPI verification was demonstrated.
- [x] MYDIGI delivery enablement is shop-scoped: `shops.mydigi_delivery_enabled` defaults false; Shop Owner can opt in; `place_customer_order` rejects MYDIGI delivery unless enabled. Customer showroom hides the MYDIGI option when the selected shop has not enabled it. The owner setting, customer-showroom source and backend guard are deployed; real customer checkout and delivery-choice browser tests remain pending.



### Shop settings, product inventory and order-control audit — 29 December 2026

- [x] Shop Owner Portal source review: owner/manager membership is used to load authorized shops; shop settings include business category, phone, address, description, delivery-fee mode/amount/free-delivery threshold and Local Logistics enablement/base fee.
- [x] Live schema review: shop delivery-fee fields and Local Logistics fee fields exist. Database CHECK constraints enforce supported fee modes and non-negative delivery, free-delivery-threshold and Local Logistics amounts.
- [x] Delivery-fee consistency review: customer showroom preview uses the same fixed/free/free-over calculation as live `place_customer_order`; the RPC independently recalculates delivery fee from the locked shop row and database subtotal. Pickup is charged no delivery fee. No client-supplied fee is trusted.
- [x] Product management source review: shop owner/manager can create, edit, publish/hide and delete products; photo uploads validate JPG/PNG/WebP and 5 MB per image. Product INSERT/UPDATE/DELETE RLS policies call `can_manage_shop(shop_id)`; public product SELECT is limited to published/available products of active/published shops, with authorized shop-manager visibility.
- [x] Live database constraints: product price, compare-at price and stock quantity are non-negative; order reservation quantity must be positive; reservation status is limited to reserved/committed/released.
- [x] Stock lifecycle source/RPC review: checkout locks products, calculates active unexpired reservations, rejects insufficient unreserved stock, snapshots DB prices and creates order items/reservations atomically. Shop acceptance locks the order, verifies all reservations remain valid, deducts stock and commits reservations. Rejection releases reserved stock. The shop order-status RPC enforces allowed transitions and shop authorization.
- [x] RPC privileges checked: customer order creation and shop accept/reject/status RPCs are executable by authenticated users, not anon; shop authorization/state checks are enforced inside the RPCs.
- [x] Stock-edit safety guard deployed: database trigger prevents reducing stock below active, unexpired order reservations. Transaction-only negative test confirmed rejection and rolled back all test data; live browser workflow remains pending.
- [ ] Shop UPI is partly implemented: shops can configure UPI ID/payee name; customer checkout offers it only when configured and opens a UPI intent for the exact order total. A database trigger blocks Shop UPI orders without a valid UPI ID. Shop Owner now has a `Confirm UPI received` action backed by `shop_confirm_upi_payment`: it checks shop-management permission, Shop UPI method, pending status and non-cancelled order, then records `payment_confirmed_at` and `payment_confirmed_by`. This is a manual confirmation after the shop checks its own bank/UPI account; the customer redirect is not proof. Direct authenticated-client UPDATE permission on `orders` has been revoked so payment/order changes go through permission-checked RPCs (including COD collection). Database function/privilege checks passed; browser/E2E tests remain pending; no automated UPI verification or gateway is integrated.
- [ ] Product availability control implemented in Shop Owner code: save preserves `is_available` and a separate Available/Unavailable action was added without changing publication. Deployment completed; real browser test remains pending.
- [ ] Duplicate delivery-control status: shop-scoped enablement and backend enforcement are implemented (see activity above); customer showroom UI deployment and end-to-end checkout test remain pending.
- [ ] Manager showroom preview authorization updated to call `can_manage_shop(shop_id)` rather than requiring `owner_id=user.id`, so authorized managers can preview the shop. GitHub Pages deployment and separate-manager browser test pending.
- [ ] Live data currently contains two shops, zero products, zero published/available products, zero reservations and zero orders. Therefore product CRUD, reservation contention, stock deduction/release, delivery-fee checkout and order-state UI still require browser testing with separate customer and shop accounts.


### Migration 046 — customer checkout Shop UPI guard

- [x] Added `supabase/46_customer_checkout_shop_upi_guard.sql` to record the complete live `place_customer_order` definition and authenticated-only execute grants.
- [x] Live database function now rejects `shop_upi` when the selected shop has no configured UPI ID; verified the guard is present, authenticated execution is allowed and anonymous execution is blocked.
- [ ] Real customer checkout browser test remains pending. Current live data has zero published/available products, so no real order could be placed.
- [ ] This SQL file records the direct live SQL change; it was not applied through the Supabase migration runner, and must not be represented as a migration-ledger entry.
