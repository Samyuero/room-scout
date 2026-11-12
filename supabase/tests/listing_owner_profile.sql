begin;
do $$
declare owner_uid uuid:=gen_random_uuid(); renter_uid uuid:=gen_random_uuid(); dorm_uid uuid:=gen_random_uuid(); info jsonb;
begin
 insert into auth.users(id,aud,role,email,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 (owner_uid,'authenticated','authenticated','public-owner-'||owner_uid||'@roomscout.invalid',now(),'{"provider":"email"}',jsonb_build_object('role','owner','full_name','Public owner','username','po_'||left(replace(owner_uid::text,'-',''),16)),now(),now()),
 (renter_uid,'authenticated','authenticated','public-renter-'||renter_uid||'@roomscout.invalid',now(),'{"provider":"email"}',jsonb_build_object('role','renter','full_name','Public renter','username','pr_'||left(replace(renter_uid::text,'-',''),16)),now(),now());
 update public.owners set phone_number='09171234567',avatar_url='https://example.invalid/owner.png' where owner_id=owner_uid;
 insert into public.dorms(dorm_id,name,address,price,latitude,longitude,gender_policy,owner_id,max_tenants,approval_status,status,contact_phone)
 values(dorm_uid,'ROLLED BACK profile fixture','Opao test',6000,10.3291,123.9558,'co-ed',owner_uid,2,'approved','active','09170000000');
 perform set_config('request.jwt.claim.sub',renter_uid::text,true);
 execute 'set local role authenticated';
 info:=public.get_listing_owner_profile(dorm_uid);
 execute 'reset role';
 if info->>'contact_phone'<>'09171234567' or info->>'owner_avatar_url'<>'https://example.invalid/owner.png' then raise exception 'Owner identity not loaded'; end if;
 if (select count(*) from jsonb_object_keys(info))<>4 then raise exception 'Unexpected private profile fields'; end if;
 update public.owners set phone_number='09179876543',avatar_url='https://example.invalid/updated.png' where owner_id=owner_uid;
 info:=public.get_listing_owner_profile(dorm_uid);
 if info->>'contact_phone'<>'09179876543' or info->>'owner_avatar_url'<>'https://example.invalid/updated.png' then raise exception 'Stale owner profile'; end if;
 update public.dorms set status='inactive' where dorm_id=dorm_uid;
 if public.get_listing_owner_profile(dorm_uid) is not null then raise exception 'Hidden listing owner exposed'; end if;
 if has_function_privilege('anon','public.get_listing_owner_profile(uuid)','execute') then raise exception 'Anonymous owner access allowed'; end if;
end $$;
rollback;
