-- Safe on the linked test project: all fixtures and side effects are rolled back.
begin;
do $$
declare
  owner_uid uuid:=gen_random_uuid(); renter_uid uuid:=gen_random_uuid(); dorm_uid uuid:=gen_random_uuid();
  req uuid; blocked boolean; dashboard jsonb;
begin
  insert into auth.users(id,aud,role,email,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
  values
   (owner_uid,'authenticated','authenticated','cleanup-owner-'||owner_uid||'@roomscout.invalid',now(),'{"provider":"email"}',jsonb_build_object('role','owner','full_name','Cleanup owner','username','co_'||left(replace(owner_uid::text,'-',''),16)),now(),now()),
   (renter_uid,'authenticated','authenticated','cleanup-renter-'||renter_uid||'@roomscout.invalid',now(),'{"provider":"email"}',jsonb_build_object('role','renter','full_name','Cleanup renter','username','cr_'||left(replace(renter_uid::text,'-',''),16)),now(),now());
  insert into public.dorms(dorm_id,name,address,price,latitude,longitude,gender_policy,owner_id,max_tenants,reservation_fee,approval_status,status)
  values(dorm_uid,'ROLLED BACK cleanup fixture','Opao test',6000,10.3291,123.9558,'co-ed',owner_uid,2,1000,'approved','active');
  perform set_config('request.jwt.claim.sub',owner_uid::text,true);
  insert into public.rental_requests(dorm_id,user_id,owner_id,request_type,payment_method) values(dorm_uid,renter_uid,owner_uid,'rental','cash') returning request_id into req;
  perform public.owner_accept_cash_request(req);
  if (select cash_accepted_at is null from public.rental_requests where request_id=req) then raise exception 'Cash acceptance date missing'; end if;
  blocked:=false;
  begin perform public.owner_remove_unpaid_request(req); exception when others then blocked:=true; end;
  if not blocked then raise exception 'Cash request removed before 30 days'; end if;
  update public.rental_requests set cash_accepted_at=now()-interval '30 days'+interval '1 second' where request_id=req;
  if (select private.owner_request_removable(r) from public.rental_requests r where request_id=req) then raise exception '30 day boundary failed'; end if;
  update public.rental_requests set cash_accepted_at=now()-interval '30 days' where request_id=req;
  perform set_config('request.jwt.claim.sub',renter_uid::text,true);
  blocked:=false;
  begin perform public.owner_remove_unpaid_request(req); exception when others then blocked:=true; end;
  if not blocked then raise exception 'Renter removed owner request'; end if;
  perform set_config('request.jwt.claim.sub',owner_uid::text,true);
  execute 'set local role authenticated';
  perform public.owner_remove_unpaid_request(req);
  execute 'reset role';
  if not exists(select 1 from public.rental_requests where request_id=req and status='cancelled' and owner_removed_at is not null) then raise exception 'Cash request removal failed'; end if;
  dashboard:=public.get_owner_rental_dashboard(dorm_uid);
  if jsonb_array_length(dashboard->'requests')<>0 then raise exception 'Removed request still in owner dashboard'; end if;
  if not exists(select 1 from public.notifications where user_id=renter_uid and related_request_id=req and type='cancelled') then raise exception 'Renter not notified'; end if;
  if not exists(select 1 from public.system_logs where entity_id=req and action='owner_removed_unpaid_request') then raise exception 'Missing audit record'; end if;
  perform set_config('request.jwt.claim.sub',renter_uid::text,true);
  if not exists(select 1 from jsonb_array_elements(public.get_renter_booking_history()) item where item->>'request_id'=req::text) then raise exception 'Renter history deleted'; end if;
  perform set_config('request.jwt.claim.sub',owner_uid::text,true);
  -- Both cancelled payment methods may be removed while genuinely unpaid.
  foreach dashboard in array array[jsonb_build_object('method','cash'),jsonb_build_object('method','qr')] loop
    insert into public.rental_requests(dorm_id,user_id,owner_id,request_type,payment_method) values(dorm_uid,renter_uid,owner_uid,'rental',dashboard->>'method') returning request_id into req;
    update public.rental_requests set status='cancelled' where request_id=req;
    perform public.owner_remove_unpaid_request(req);
  end loop;
  -- Keep financial evidence and refund cases out of the remove action.
  insert into public.rental_requests(dorm_id,user_id,owner_id,request_type,payment_method) values(dorm_uid,renter_uid,owner_uid,'rental','qr') returning request_id into req;
  update public.rental_requests set status='cancelled',payment_status='pending_verification',payment_proof_url=renter_uid||'/payment-proof/test.png' where request_id=req;
  blocked:=false;
  begin perform public.owner_remove_unpaid_request(req); exception when others then blocked:=true; end;
  if not blocked then raise exception 'Pending receipt was removed'; end if;
  update public.rental_requests set payment_status='paid',payment_verified_at=now() where request_id=req;
  blocked:=false;
  begin perform public.owner_remove_unpaid_request(req); exception when others then blocked:=true; end;
  if not blocked then raise exception 'Paid request was removed'; end if;
  -- A forged direct client update cannot alter archive/acceptance fields.
  execute 'set local role authenticated';
  blocked:=false;
  begin update public.rental_requests set owner_removed_at=now() where request_id=req; exception when others then blocked:=true; end;
  execute 'reset role';
  if not blocked then raise exception 'Client forged owner removal'; end if;
end $$;
rollback;
