-- MYDIGI Dukan migration 031: marketplace business categories
-- Apply this migration in the Supabase SQL Editor before using the new homepage.
alter table public.shops
  add column if not exists business_category text not null default 'Other services';

create index if not exists shops_marketplace_category_idx
  on public.shops(business_category, status, is_published);

-- Existing shops can be recategorised by their owners in the Shop Owner Portal.
select column_name, data_type, column_default
from information_schema.columns
where table_schema='public' and table_name='shops'
  and column_name='business_category';
