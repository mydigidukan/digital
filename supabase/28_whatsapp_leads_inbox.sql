-- MYDIGI Dukan migration 028: WhatsApp inbound leads, conversations and follow-up tracking
-- Run after migrations 001-027. All access remains server-side through the Super Admin Edge Function.

create table if not exists public.whatsapp_leads (
  id uuid primary key default gen_random_uuid(),
  contact_id uuid references public.whatsapp_contacts(id) on delete set null,
  phone_e164 text not null unique,
  customer_name text,
  source text not null default 'whatsapp',
  lead_status text not null default 'new'
    check (lead_status in ('new','contacted','interested','follow_up','converted','not_interested')),
  assigned_to uuid references public.profiles(id) on delete set null,
  follow_up_at timestamptz,
  notes text,
  last_message_preview text,
  last_message_at timestamptz,
  last_inbound_at timestamptz,
  unread_count integer not null default 0 check (unread_count >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint whatsapp_lead_phone_e164_check
    check (phone_e164 ~ '^[+][1-9][0-9]{7,14}$')
);

create index if not exists whatsapp_leads_status_updated_idx
  on public.whatsapp_leads(lead_status, updated_at desc);
create index if not exists whatsapp_leads_follow_up_idx
  on public.whatsapp_leads(follow_up_at)
  where follow_up_at is not null;
create index if not exists whatsapp_leads_last_message_idx
  on public.whatsapp_leads(last_message_at desc);

create table if not exists public.whatsapp_messages (
  id uuid primary key default gen_random_uuid(),
  lead_id uuid not null references public.whatsapp_leads(id) on delete cascade,
  meta_message_id text unique,
  direction text not null check (direction in ('inbound','outbound')),
  message_type text not null default 'text',
  message_text text,
  delivery_status text not null default 'received'
    check (delivery_status in ('received','queued','sent','delivered','read','failed')),
  error_message text,
  sent_by uuid references public.profiles(id) on delete set null,
  message_timestamp timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create index if not exists whatsapp_messages_lead_time_idx
  on public.whatsapp_messages(lead_id, message_timestamp asc);

alter table public.whatsapp_leads enable row level security;
alter table public.whatsapp_messages enable row level security;

revoke all on public.whatsapp_leads from public, anon, authenticated;
revoke all on public.whatsapp_messages from public, anon, authenticated;
grant all on public.whatsapp_leads, public.whatsapp_messages to service_role;

comment on table public.whatsapp_leads is
  'Inbound WhatsApp prospects and follow-up pipeline for MYDIGI Super Admin CRM.';
comment on table public.whatsapp_messages is
  'Inbound and outbound WhatsApp conversation history linked to CRM leads.';

select
  to_regclass('public.whatsapp_leads') is not null as whatsapp_leads_table_ready,
  to_regclass('public.whatsapp_messages') is not null as whatsapp_messages_table_ready,
  not has_table_privilege('authenticated','public.whatsapp_leads','select') as whatsapp_leads_browser_read_blocked,
  not has_table_privilege('authenticated','public.whatsapp_messages','select') as whatsapp_messages_browser_read_blocked;
