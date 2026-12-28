# MYDIGI Dukan app setup

## Current app files
- `/app/` — secure email/password login and signup screen.
- `/app/workspace/` — authenticated role-aware workspace landing page.
- `/app/config.js` — public Supabase URL + publishable/anon key configuration.
- `/supabase/schema.sql` — initial multi-tenant tables and RLS policies.
- `/supabase/02_auth_and_shop_setup.sql` — auth profile and shop-owner triggers.

## Connect the Supabase project
1. In Supabase Dashboard → Project Settings → API, copy the Project URL and the **publishable key** (or legacy anon key).
2. Edit `app/config.js` in GitHub and replace the two `YOUR_...` values.
3. Never put a secret key or service_role key in this file or any browser code.
4. Run `supabase/schema.sql`, then `supabase/02_auth_and_shop_setup.sql`, then `supabase/03_shop_media_storage.sql` in the Supabase SQL Editor, in that order.
5. Enable email/password sign-in in Supabase Authentication. Set the site URL and redirect URL to `https://mydigidukan.github.io` and `https://mydigidukan.github.io/digital/**` as appropriate for the project.

## First Super Admin
After the first account has been created and its email confirmed, promote it only from the Supabase SQL Editor. The profile-role protection trigger is intentionally designed to reject self-promotion through the app. For the one-time bootstrap, use this SQL, replacing the email exactly:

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

Verify exactly one row was updated. Do not disable this trigger for ordinary user management.

## Current limitations
The login page, workspace shell and shop onboarding form are committed, but they cannot connect until the public Supabase values are configured and all three SQL files have been executed. Shop registration creates a private draft; logo/banner uploads use the tenant-scoped `shop-media` bucket. The workspace currently verifies the signed-in identity and role; shop onboarding, customer ordering, product media upload, payment integrations, delivery workflows, and full Super Admin CRM are subsequent implementation stages. The demo at `/demo/` still uses sample data and is not a live commerce system.


## Shop owner dashboard
After the database connection is configured and migrations 001–003 have run, signed-in shop owners can open `/app/shop/` to edit shop details, create/update/delete products, upload up to five product photos per save, toggle product publication, and review recent shop orders. Shop ownership and product access are enforced by database row-level security. The current dashboard is an initial owner workspace; order status actions, stock reservation workflows and payment settlement are not yet implemented.
