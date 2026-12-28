-- MYDIGI Dukan migration 026: private Local Logistics evidence
-- Run after migration 025. Safe to re-run.

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('local-logistics-proofs','local-logistics-proofs',false,5242880,
       array['image/jpeg','image/png','image/webp'])
on conflict(id) do update set public=false,file_size_limit=5242880,
  allowed_mime_types=array['image/jpeg','image/png','image/webp'];

create or replace function public.can_upload_local_logistics_proof(target_job uuid)
returns boolean
language sql stable security definer set search_path=public
as $$
 select exists(
   select 1 from public.local_logistics_jobs j
   join public.delivery_partners dp on dp.id=j.partner_id
   where j.id=target_job
     and j.status in ('partner_accepted','picked_up')
     and dp.user_id=auth.uid()
     and dp.is_active=true
 );
$$;
revoke all on function public.can_upload_local_logistics_proof(uuid) from public,anon;
grant execute on function public.can_upload_local_logistics_proof(uuid) to authenticated;

drop policy if exists "assigned partner uploads local logistics proof" on storage.objects;
create policy "assigned partner uploads local logistics proof"
on storage.objects for insert to authenticated
with check(
 bucket_id='local-logistics-proofs'
 and (storage.foldername(name))[1] ~* '^[0-9a-f-]{36}$'
 and public.can_upload_local_logistics_proof(((storage.foldername(name))[1])::uuid)
);

drop policy if exists "local logistics participants read proof" on storage.objects;
create policy "local logistics participants read proof"
on storage.objects for select to authenticated
using(
 bucket_id='local-logistics-proofs'
 and (storage.foldername(name))[1] ~* '^[0-9a-f-]{36}$'
 and exists(
   select 1 from public.local_logistics_jobs j
   where j.id=((storage.foldername(name))[1])::uuid
     and (
       j.requester_user_id=auth.uid()
       or public.is_super_admin()
       or (j.shop_id is not null and public.can_manage_shop(j.shop_id))
       or exists(select 1 from public.delivery_partners dp
         where dp.id=j.partner_id and dp.user_id=auth.uid())
     )
 )
);

create or replace function public.delivery_partner_update_logistics_job(
  p_job_id uuid,p_new_status text,p_pickup_proof_note text default null,
  p_pickup_proof_url text default null,p_handover_method text default null,
  p_handover_reference text default null,p_handover_proof_url text default null,
  p_handover_notes text default null
) returns boolean language plpgsql security definer set search_path=public
as $$
declare v_job public.local_logistics_jobs%rowtype; v_path text;
begin
 select * into v_job from public.local_logistics_jobs
 where id=p_job_id and status<>'cancelled' for update;
 if not found then raise exception 'Logistics job not found'; end if;
 if not exists(select 1 from public.delivery_partners dp
   where dp.id=v_job.partner_id and dp.user_id=auth.uid() and dp.is_active) then
   raise exception 'Only the assigned active delivery partner can update this job';
 end if;

 if p_new_status='partner_accepted' and v_job.status='assigned' then
   update public.local_logistics_jobs set status='partner_accepted',updated_at=now() where id=p_job_id;

 elsif p_new_status='picked_up' and v_job.status='partner_accepted' then
   v_path:=nullif(trim(coalesce(p_pickup_proof_url,'')),'');
   if nullif(trim(coalesce(p_pickup_proof_note,'')),'') is null and v_path is null then
     raise exception 'Pickup proof note or private photo is required';
   end if;
   if v_path is not null and (
     split_part(v_path,'/',1)<>p_job_id::text or
     not exists(select 1 from storage.objects where bucket_id='local-logistics-proofs' and name=v_path)
   ) then raise exception 'Pickup evidence must be an uploaded private file for this job'; end if;
   update public.local_logistics_jobs set status='picked_up',
     pickup_proof_note=nullif(trim(coalesce(p_pickup_proof_note,'')),''),
     pickup_proof_url=v_path,picked_up_at=now(),updated_at=now()
   where id=p_job_id;

 elsif p_new_status='handed_over' and v_job.status='picked_up' then
   if p_handover_method not in ('otp','photo','signature','receipt') then
     raise exception 'Select a valid handover proof method';
   end if;
   if p_handover_method in ('otp','receipt') and nullif(trim(coalesce(p_handover_reference,'')),'') is null then
     raise exception 'OTP confirmation or transport receipt reference is required';
   end if;
   v_path:=nullif(trim(coalesce(p_handover_proof_url,'')),'');
   if p_handover_method in ('photo','signature') and (
     v_path is null or split_part(v_path,'/',1)<>p_job_id::text or
     not exists(select 1 from storage.objects where bucket_id='local-logistics-proofs' and name=v_path)
   ) then raise exception 'Upload a private proof file for this job'; end if;
   update public.local_logistics_jobs set status='handed_over',
     handover_method=p_handover_method,
     handover_reference=nullif(trim(coalesce(p_handover_reference,'')),''),
     handover_proof_url=v_path,
     handover_notes=nullif(trim(coalesce(p_handover_notes,'')),''),
     handed_over_at=now(),updated_at=now()
   where id=p_job_id;

 elsif p_new_status='failed' and v_job.status in ('assigned','partner_accepted','picked_up') then
   update public.local_logistics_jobs set status='failed',
     handover_notes=nullif(trim(coalesce(p_handover_notes,'')),''),
     updated_at=now() where id=p_job_id;
 else raise exception 'Invalid logistics job status transition'; end if;
 return true;
end;
$$;
revoke all on function public.delivery_partner_update_logistics_job(uuid,text,text,text,text,text,text,text) from public,anon;
grant execute on function public.delivery_partner_update_logistics_job(uuid,text,text,text,text,text,text,text) to authenticated;

select
 to_regclass('storage.buckets') is not null as storage_bucket_catalog_ready,
 exists(select 1 from storage.buckets where id='local-logistics-proofs' and public=false and file_size_limit=5242880) as local_logistics_private_bucket_ready,
 has_function_privilege('authenticated','public.can_upload_local_logistics_proof(uuid)','execute') as local_logistics_upload_guard_ready,
 has_function_privilege('authenticated','public.delivery_partner_update_logistics_job(uuid,text,text,text,text,text,text,text)','execute') as local_logistics_partner_rpc_ready,
 exists(select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='assigned partner uploads local logistics proof') as local_logistics_upload_policy_ready,
 exists(select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='local logistics participants read proof') as local_logistics_read_policy_ready;
