-- MYDIGI Dukan migration 036: public showroom read access
-- Apply after migration 035 in the MYDIGI Dukan Supabase SQL Editor.
-- Public access is deliberately column-limited. Existing RLS policies continue to
-- restrict visible rows to active/published shops and published/available products.
-- Do not grant anon access to shop owner/contact fields, stock quantities or private data.

grant select (
  id, name, slug, business_category, custom_category, description, address,
  logo_url, banner_url, delivery_fee_mode, delivery_fee, free_delivery_minimum,
  status, is_published
) on public.shops to anon;

grant select (
  id, shop_id, name, description, price, unit, images,
  is_published, is_available, created_at
) on public.products to anon;

-- Verification: public catalogue columns are readable, while private fields stay blocked.
select
  has_column_privilege('anon','public.shops','id','select')
    as anon_can_read_shop_id,
  has_column_privilege('anon','public.shops','status','select')
    as anon_can_filter_published_shops,
  not has_column_privilege('anon','public.shops','phone','select')
    as anon_shop_phone_remains_private,
  not has_column_privilege('anon','public.shops','email','select')
    as anon_shop_email_remains_private,
  has_column_privilege('anon','public.products','id','select')
    as anon_can_read_product_id,
  has_column_privilege('anon','public.products','created_at','select')
    as anon_can_sort_products,
  not has_column_privilege('anon','public.products','stock_quantity','select')
    as anon_stock_quantity_remains_private;
