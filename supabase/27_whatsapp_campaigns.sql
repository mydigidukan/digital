-- MYDIGI Dukan migration 027: secure WhatsApp campaign foundation
-- Run only after migrations 001-026. Migration 026 remains a separate prerequisite.
-- This migration stores campaign records and consent/preferences only. Meta credentials
-- are stored as Supabase Edge Function secrets, never in browser tables or source.

alter table public.shops
  add column if not exists industry_category text;

create table if not exists public.whatsapp_shop_preferences (
  shop_id uuid primary key references public.shops(id) on delete cascade,
  phone_e164 text not null,
  consent_status text not null default 'unknown'
    check (consent_status in ('unknown','opted_in','opted_out')),
  consent_source text,
  consent_evidence text,
  consent_recorded_at timestamptz,
  opted_out_at timestamptz,
  updated_by uuid references public.profiles(id),
  updated_at timestamptz not null default now(),
  constraint whatsapp_shop_phone_e164_check
    check (phone_e164 ~ '^[+][1-9][0-9]{7,14}$'),
  constraint whatsapp_opt_in_evidence_check
    check (consent_status <> 'opted_in' or
      (consent_recorded_at is not null and
       nullif(trim(coalesce(consent_source,'')),'') is not null))
);

create index if not exists whatsapp_shop_preferences_status_idx
  on public.whatsapp_shop_preferences(consent_status,updated_at desc);
create index if not exists whatsapp_shop_preferences_phone_idx
  on public.whatsapp_shop_preferences(phone_e164);

create table if not exists public.whatsapp_campaigns (
  id uuid primary key default gen_random_uuid(),
  campaign_name text not null,
  template_name text not null,
  template_language text not null,
  template_category text not null default 'MARKETING',
  template_body text,
  status text not null default 'draft'
    check (status in ('draft','queued','sending','completed','completed_with_errors','failed')),
  recipient_count integer not null default 0 check (recipient_count between 0 and 25),
  sent_count integer not null default 0,
  delivered_count integer not null default 0,
  read_count integer not null default 0,
  failed_count integer not null default 0,
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  started_at timestamptz,
  completed_at timestamptz
);

create table if not exists public.whatsapp_campaign_recipients (
  id uuid primary key default gen_random_uuid(),
  campaign_id uuid not null references public.whatsapp_campaigns(id) on delete cascade,
  shop_id uuid not null references public.shops(id),
  shop_name text not null,
  industry_category text,
  phone_e164 text not null,
  template_parameters jsonb not null default '[]'::jsonb,
  status text not null default 'pending'
    check (status in ('pending','sending','sent','delivered','read','failed','opted_out')),
  meta_message_id text,
  error_code text,
  error_message text,
  sent_at timestamptz,
  delivered_at timestamptz,
  read_at timestamptz,
  updated_at timestamptz not null default now(),
  unique(campaign_id,shop_id)
);

create index if not exists whatsapp_campaigns_created_idx
  on public.whatsapp_campaigns(created_at desc);
create index if not exists whatsapp_campaign_recipients_campaign_idx
  on public.whatsapp_campaign_recipients(campaign_id,status);
create unique index if not exists whatsapp_campaign_meta_message_id_uidx
  on public.whatsapp_campaign_recipients(meta_message_id)
  where meta_message_id is not null;

alter table public.whatsapp_shop_preferences enable row level security;
alter table public.whatsapp_campaigns enable row level security;
alter table public.whatsapp_campaign_recipients enable row level security;

-- All reads/writes go through the authenticated Super Admin Edge Function.
-- No browser role gets direct access to consent evidence or campaign records.
revoke all on public.whatsapp_shop_preferences from public, anon, authenticated;
revoke all on public.whatsapp_campaigns from public, anon, authenticated;
revoke all on public.whatsapp_campaign_recipients from public, anon, authenticated;
grant all on public.whatsapp_shop_preferences, public.whatsapp_campaigns, public.whatsapp_campaign_recipients to service_role;

comment on column public.shops.industry_category is
  'Super Admin-maintained business category used for campaign filtering; not inferred from phone number.';
comment on table public.whatsapp_shop_preferences is
  'Per-shop WhatsApp marketing consent. Unknown is not sendable; opt-out is a hard suppression.';
comment on table public.whatsapp_campaigns is
  'Super Admin WhatsApp template campaign history. Sends are performed server-side through Meta Cloud API.';
comment on table public.whatsapp_campaign_recipients is
  'Recipient-level campaign snapshot and Meta delivery status callbacks.';

select
  exists(select 1 from information_schema.columns
    where table_schema='public' and table_name='shops' and column_name='industry_category')
    as whatsapp_shop_category_ready,
  to_regclass('public.whatsapp_shop_preferences') is not null
    as whatsapp_preferences_table_ready,
  to_regclass('public.whatsapp_campaigns') is not null
    as whatsapp_campaigns_table_ready,
  to_regclass('public.whatsapp_campaign_recipients') is not null
    as whatsapp_campaign_recipients_table_ready,
  not has_table_privilege('authenticated','public.whatsapp_shop_preferences','select')
    as whatsapp_preferences_browser_read_blocked,
  not has_table_privilege('authenticated','public.whatsapp_campaigns','insert')
    as whatsapp_campaign_browser_insert_blocked;
