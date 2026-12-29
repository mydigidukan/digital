-- Prevent users from changing their own platform authorization role.
-- Keep ordinary profile editing limited to name and phone.
revoke update on table public.profiles from authenticated;
grant update (full_name, phone) on table public.profiles to authenticated;
