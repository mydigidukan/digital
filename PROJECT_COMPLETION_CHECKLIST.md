# MYDIGI Dukan — Testing-Ready Release Checklist

Last updated: 29 December 2026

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
- [ ] Verify latest GitHub Pages deployment includes the shop-dashboard proof update and database guard migration docs.
- [x] User ran migration 013 in Supabase SQL Editor.
- [x] All five migration 013 verification results returned true.
- [x] Added shop-owner proof visibility to the shop dashboard (committed; live deployment still to verify).
- [x] Added migration 014 database trigger to block MYDIGI delivery completion without a proof row (applied; both verification values correct).
- [x] Added migration 015 to bind partner status transitions and proof completion to the active MYDIGI-controlled dispatched order (applied; all three verification fields returned true).
- [x] Security review found that the proof upload helper did not independently verify MYDIGI delivery control and delivery fulfilment; migration 016 closed this gap and both verification fields returned true.
- [x] COD visibility audit found inactive delivery partners could still read historical COD records; migration 017 applied and `cod_visibility_policy_ready=true`.
- [x] Checkout security audit: migration 018 applied; both direct INSERT grants are false, both permissive insert policies are removed, and the secure checkout RPC remains executable.
- [x] Order mutation security audit: migration 019 applied; direct UPDATE grants on orders/order_items are false and all five order/COD RPC checks are true.
- [x] Migration 020 protects shop identity and approval fields only; it does not protect the profiles.platform_role column. The separate profile-role gap was identified and addressed in migration 038 (application and verification pending).
- [x] Migration 021 applied: direct browser order deletion is disabled for anon and authenticated roles.
- [x] Migration 022 applied: non-admin shop registration is restricted to own unpublished draft shops.
- [x] Migration 023 applied: direct browser DELETE on shops and global categories is disabled; all four checks returned false.
- [x] Migration 022 applied: secure initial shop registration; both verification values correct.
- [x] Migration 023 applied: revoke unused direct browser deletion privileges on shops and global categories; all four checks returned false.
- [ ] Review storage policy behavior and signed proof access with customer, shop manager, assigned partner and Super Admin test accounts.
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
- [x] Code audit found the profile self-update policy was not sufficient to protect the platform_role column; migration 038 revokes direct role-column updates and adds a Super Admin-only role-management RPC.\n- [ ] Apply migration 038 and verify direct platform_role updates are denied.\n- [ ] Test role escalation denial with a normal user and authorised role changes with the Super Admin account.
- [ ] Audit order visibility and delivery dispatch/partner assignment.
- [ ] Audit Local Logistics requests and partner assignment.
- [ ] Audit COD ledger and subscription visibility.
- [x] Committed Super Admin WhatsApp Campaign screen and server-side Meta Edge Function source; live deployment, SQL and credentials remain pending.

### Delivery partner and Local Logistics
- [ ] Verify standard delivery assignment, accept/decline, pickup and mandatory proof.
- [ ] Verify COD collection is available only after delivery and correct settlement role.
- [ ] Verify Local Logistics remains a separate job workflow and cannot be confused with customer-order delivery.
- [ ] Replace Local Logistics proof URL/reference-only behavior with secure file upload/verification if this workflow is to be production-enabled.
- [ ] Verify shop-level Local Logistics opt-in and base fee behavior.

### Security and operational hardening
- [ ] Review every table grant, RLS policy, SECURITY DEFINER function and Storage policy.
- [x] Migration 019 applied: direct UPDATE privileges on orders/order_items are false; shop status, accept, reject, COD collection and settlement RPCs remain executable.
- [x] Migration 020 applied: shop ownership, slug and approval/publication fields are protected; `shop_platform_fields_guard_ready=true`, authenticated execute=false.
- [x] Migration 021 applied: `authenticated_can_delete_orders=false`, `anon_can_delete_orders=false`.
- [x] Migration 022 applied: non-admin shop INSERT is restricted to own unpublished draft shops; both verification checks correct.
- [x] Migration 018 applied: direct INSERT privileges are false, both permissive insert policies are removed, and secure checkout RPC remains executable.
- [x] Identified broad direct UPDATE privileges on `orders` and `order_items`; migration 019 revokes them so protected order fields are changed only through validated RPCs (SQL application pending).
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
- [ ] WhatsApp Business API setup and approved bulk messaging controls; campaign source is committed but deployment, SQL, secrets, webhook and testing remain pending.
- [ ] Email provider and sender-domain setup.
- [ ] Subscription pricing, payment collection, grace period and automatic expiry/suspension logic.
- [ ] GST invoices, returns/refunds and industry-specific workflows (later release unless explicitly included in the first launch scope).

### Multi-business onboarding — migration 036 (branch work)

### Seller / manufacturer wholesale enquiries — migrations 036–037 (branch work)

### Super Admin business controls — branch work

- [x] Existing Super Admin approval and all-business records display shop / seller / manufacturer identity.
- [x] Added business-type filtering to approvals, all-business management and delete-list views.
- [x] Renamed the management list to All Businesses; business type and owner ID remain visible.
- [x] Added a restore-and-publish action for suspended businesses, with confirmation before suspend/restore.
- [x] Kept business deletion separate and explicitly irreversible; suspension remains the safer way to remove public access.
- [x] WhatsApp Campaign CRM UI and sender workflow were not intentionally changed in this admin update.
- [ ] Apply migration 036 and verify Super Admin queries against the live schema.
- [ ] Test approve, pending/unpublish, suspend, restore, delete protection and role restrictions using Super Admin and non-admin accounts.\n- [x] Added migration 038 to restrict profile updates to ordinary profile fields and route platform-role changes through an admin-checked RPC.\n- [ ] Apply migration 038; confirm broad profile UPDATE is false, full_name/phone updates are allowed, platform_role UPDATE is false, and role RPC is available.
- [ ] Regression-test the full WhatsApp Campaign workflow after deployment; this branch update is not a live test.

### Common business discovery — public homepage (branch work)

- [x] Homepage business directory now loads the existing published-business records with `business_type`.
- [x] Added All Businesses, Shops / Retail, Sellers / Suppliers and Manufacturers filters alongside existing business-category filters.
- [x] Business cards display their type and open that business's own showroom.
- [ ] Apply migration 036 before using the new business-type filter on the live database.
- [ ] Test all three business types, category/search combinations, and showroom routing after deployment.
- [ ] Confirm pan-India listings and search behavior with businesses registered in multiple states; no location restriction is added to the directory query.


- [x] Added customer bulk-enquiry form to seller/manufacturer showrooms, with optional product-specific enquiry.
- [x] Added seller/manufacturer dashboard inbox with enquiry details, quote price, response message and status controls.
- [x] Enquiry submission and owner response use validated database RPCs; enquiry records are tenant-scoped by shop.
- [ ] Apply migrations 036 and 037 in sequence in Supabase and verify every returned check.
- [ ] Test signed-in customer enquiry submission, seller quote/decline, manufacturer quote/accept, and cross-tenant read/write denial.
- [ ] Confirm showroom and dashboard behavior on the deployed site after database migration and Pages deployment.


- [x] Added business identity to the existing tenant record: shop, seller or manufacturer.
- [x] Updated business registration to submit the selected identity.
- [x] Updated existing Super Admin approval records to display business identity.
- [x] Updated the main website role description to include shops, sellers and manufacturers.
- [ ] Apply migration 036 in Supabase and verify its result row.
- [ ] Test all three business types through registration, approval, login, catalogue and public showroom.
- [x] Committed migration 037: tenant-scoped wholesale enquiry table, customer submission RPC and business-owner response RPC.
- [ ] Build the customer enquiry form and seller/manufacturer inbox UI; test quote, acceptance, decline and tenant isolation.
- [ ] Build and test seller/manufacturer-specific fulfilment workflows before treating those roles as complete.
- [ ] Deploy only after database migration and regression checks pass. WhatsApp Campaigns CRM remains protected and unchanged.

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
| 026 | Private Local Logistics proof storage and job-bound evidence validation | Committed; SQL application pending |
| 027 | WhatsApp consent, campaign and recipient history schema | Committed; SQL application pending |
| 036 | Shop / seller / manufacturer business identity | Committed on isolated work branch; Supabase application pending |
| 037 | Seller / manufacturer wholesale enquiry security and RPCs | Committed on isolated work branch; Supabase application pending |\n| 038 | Protect platform roles from self-promotion | Committed on isolated work branch; Supabase application pending |

## WhatsApp bulk messaging — current build

- [x] Added Super Admin CRM WhatsApp Campaign tab with a separate prospect contact list, CSV import, category tagging, consent state, recipient selection and a hard 25-recipient limit.
- [x] Added approved-template lookup from Meta; template must still be APPROVED at campaign creation and send time.
- [x] Added recipient-specific preview, campaign creation without auto-send, separate send confirmation and campaign history/detail view.
- [x] Added server-side Meta Cloud API sender; access token is never placed in browser code.
- [x] Added per-recipient send results, message IDs, delivery/read/failure webhook handling and STOP/refusal suppression.
- [x] Added consent evidence requirement for opt-in; unknown consent is excluded and consent is rechecked before sending.
- [x] Added migration 027 for shop category, consent preferences and campaign/recipient records; browser roles have no direct access.
- [ ] Apply migration 026 and verify all six checks.
- [ ] Apply migration 027 and verify all six checks.
- [ ] Deploy `whatsapp-campaigns` Edge Function to the MYDIGI Supabase project.
- [ ] Configure permanent System User token, Phone Number ID, WABA ID, Meta App Secret, webhook verify token and Graph API version as Supabase secrets.
- [ ] Configure Meta webhook callback and subscribe to inbound messages/status events.
- [ ] Import/tag the selected 41 business contacts (14 Kirana plus other categories) and record valid marketing consent evidence for eligible recipients.
- [ ] Confirm Meta template status is APPROVED and appears in the Super Admin screen.
- [ ] Test one message to a consented internal/test recipient; verify send and webhook status.
- [ ] Launch the first controlled campaign to 25 eligible shops (14 Kirana plus 11 selected from other categories, subject to consent).

## External dependencies — not represented as completed

- Cashfree approval, account configuration and live credentials.
- WhatsApp Business Platform/API access, approved templates and credentials.
- SMS gateway credentials and sender/template approvals.
- Email sender/domain configuration.
- Any legal, tax, logistics-partner or marketplace agreements required for the chosen operating model.

## Deployment and test gates

- [ ] Verify latest GitHub Actions Pages workflow succeeds for the latest main commit.
- [ ] Confirm live routes load after deployment, including customer orders and delivery partner.
- [ ] Confirm Supabase migrations 001–027 are applied in sequence; 026 and 027 are currently pending manual SQL execution.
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
- [ ] Run migration 026 in Supabase and confirm all six verification fields.
- [ ] Confirm the latest GitHub Pages deployment before testing the live checkout.


### Reservation expiry and cancellation — implementation status

- [x] Customer can cancel an order only before shop acceptance; reserved stock is released.
- [x] Expired or incomplete stock reservations prevent acceptance and cancel the stale order.
- [x] Customer order history and shop dashboard trigger a permission-scoped expiry sweep.
- [x] Local Logistics requester/admin cancellation is limited to before pickup.
- [ ] Run migration 025 and verify all six returned checks.
- [ ] Test expiry, customer cancellation, shop acceptance race and Local Logistics cancellation during the formal test phase.


### Local Logistics proof security — migration 026

- [x] Found and documented that the previous Local Logistics UI accepted arbitrary proof URLs and the database did not verify uploaded evidence.
- [x] Added private `local-logistics-proofs` bucket and job-bound partner upload/read policies.
- [x] Updated partner RPC to verify evidence belongs to the job and exists in private storage.
- [x] Updated Local Logistics UI to upload evidence and open it using short-lived signed URLs.
- [ ] Apply migration 026 and confirm all six verification fields.
- [ ] Test assigned partner upload, unauthorized upload denial, requester/shop/admin read access, and signed-link expiry.
