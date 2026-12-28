-- MYDIGI Dukan migration 023: preserve shop and category records
-- Browser clients have no shop-deletion or category-deletion workflow.
-- Keep these records available for audit/history and prevent accidental destructive calls.

revoke delete on table public.shops from anon, authenticated;
revoke delete on table public.categories from anon, authenticated;

-- Verify browser roles cannot directly delete either record type.
select
  has_table_privilege('authenticated','public.shops','delete') as authenticated_can_delete_shops,
  has_table_privilege('anon','public.shops','delete') as anon_can_delete_shops,
  has_table_privilege('authenticated','public.categories','delete') as authenticated_can_delete_categories,
  has_table_privilege('anon','public.categories','delete') as anon_can_delete_categories;
