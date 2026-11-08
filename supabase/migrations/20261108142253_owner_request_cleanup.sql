-- Owner-only dashboard removal. Preserve booking/payment history and audit evidence.
alter table public.rental_requests
  add column if not exists owner_removed_at timestamptz,
  add column if not exists cash_accepted_at timestamptz;

-- updated_at is the latest known transition for legacy accepted cash requests.
update public.rental_requests set cash_accepted_at=updated_at
where status='awaiting_cash' and payment_method='cash' and cash_accepted_at is null;

create or replace function private.protect_owner_request_cleanup() returns trigger
language plpgsql set search_path='' as $$
begin
  if current_user in ('authenticated','anon') then
    if (tg_op='INSERT' and (new.owner_removed_at is not null or new.cash_accepted_at is not null)) then
      raise exception 'Request removal and acceptance dates are server managed';
    elsif tg_op='UPDATE' and (new.owner_removed_at is distinct from old.owner_removed_at or new.cash_accepted_at is distinct from old.cash_accepted_at) then
      raise exception 'Request removal and acceptance dates are server managed';
    end if;
  end if;
  if tg_op='UPDATE' and old.status='pending' and new.status='awaiting_cash' and new.payment_method='cash' then
    new.cash_accepted_at:=now();
  end if;
  return new;
end $$;
revoke all on function private.protect_owner_request_cleanup() from public,anon,authenticated;
create trigger protect_owner_request_cleanup before insert or update on public.rental_requests
for each row execute function private.protect_owner_request_cleanup();

create or replace function private.owner_request_removable(r public.rental_requests) returns boolean
language sql stable set search_path='' as $$
 select coalesce(r.owner_removed_at is null
   and r.payment_method in ('qr','cash') and r.payment_status in ('unpaid','rejected')
   and r.payment_verified_at is null and r.payment_verified_by is null
   and nullif(trim(r.payment_proof_url),'') is null and not r.slot_allocated
   and r.refund_requested_at is null and r.refund_sent_at is null and r.refund_confirmed_at is null
   and r.refund_amount is null and r.refund_deduction is null and nullif(trim(r.refund_proof_url),'') is null
   and not exists(select 1 from public.rentals t where t.request_id=r.request_id)
   and (r.status='cancelled' or (r.status='awaiting_cash' and r.payment_method='cash'
     and r.cash_accepted_at is not null and r.cash_accepted_at<=now()-interval '30 days')),false);
$$;
revoke all on function private.owner_request_removable(public.rental_requests) from public,anon,authenticated;

create or replace function private.remove_owner_unpaid_request(p_request_id uuid) returns void
language plpgsql security definer set search_path='' as $$
declare r public.rental_requests%rowtype; actor uuid:=(select auth.uid());
begin
  if actor is null or not private.account_is_active(actor) then raise exception 'Account access is suspended'; end if;
  select q.* into r from public.rental_requests q join public.dorms d using(dorm_id)
  where q.request_id=p_request_id and q.owner_id=actor and d.owner_id=actor for update of q;
  if r.request_id is null then raise exception 'Request not found or access denied'; end if;
  if not private.owner_request_removable(r) then
    raise exception 'Only cancelled unpaid requests, or accepted cash requests unpaid for 30 days, can be removed. Payment reviews and refunds must be completed first.';
  end if;
  update public.rental_requests set status='cancelled',owner_removed_at=now(),updated_at=now(),
    cancel_reason=case when r.status='awaiting_cash' then 'Owner removed cash request after 30 days without confirmed payment' else cancel_reason end
  where request_id=r.request_id;
  insert into public.system_logs(action,actor_id,entity_type,entity_id,metadata)
  values('owner_removed_unpaid_request',actor,'rental_request',r.request_id,
    jsonb_build_object('previous_status',r.status,'payment_method',r.payment_method,'cash_accepted_at',r.cash_accepted_at));
end $$;
revoke all on function private.remove_owner_unpaid_request(uuid) from public,anon,authenticated;
create or replace function public.owner_remove_unpaid_request(p_request_id uuid) returns void
language sql security invoker set search_path='' as $$ select private.remove_owner_unpaid_request(p_request_id); $$;
-- The public invoker wrapper needs execute on its private, ownership-checked implementation.
grant execute on function private.remove_owner_unpaid_request(uuid) to authenticated;
revoke all on function public.owner_remove_unpaid_request(uuid) from public,anon;
grant execute on function public.owner_remove_unpaid_request(uuid) to authenticated;

create or replace function public.get_owner_rental_dashboard(p_dorm_id uuid default null) returns jsonb
language sql stable security definer set search_path='' as $$
select jsonb_build_object(
 'requests',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from(
   select r.*,private.owner_request_removable(r) owner_can_remove,
     jsonb_build_object('name',d.name,'price',d.price,'reservation_fee',d.reservation_fee) dorms,
     jsonb_build_object('full_name',p.full_name,'username',p.username,'avatar_url',p.avatar_url) profiles
   from public.rental_requests r join public.dorms d using(dorm_id) left join public.renters p on p.renter_id=r.user_id
   where d.owner_id=(select auth.uid()) and r.owner_id=(select auth.uid()) and r.owner_removed_at is null
     and(p_dorm_id is null or r.dorm_id=p_dorm_id) and private.account_is_active((select auth.uid()))
 )q),'[]'::jsonb),
 'tenants',coalesce((select jsonb_agg(to_jsonb(q) order by q.start_date desc) from(
   select t.*,jsonb_build_object('name',d.name) dorms,jsonb_build_object('full_name',p.full_name,'username',p.username,'avatar_url',p.avatar_url) renters
   from public.rentals t join public.dorms d using(dorm_id) left join public.renters p on p.renter_id=t.user_id
   where d.owner_id=(select auth.uid()) and t.status='active' and(p_dorm_id is null or t.dorm_id=p_dorm_id) and private.account_is_active((select auth.uid()))
 )q),'[]'::jsonb));
$$;
revoke all on function public.get_owner_rental_dashboard(uuid) from public,anon;
grant execute on function public.get_owner_rental_dashboard(uuid) to authenticated;
notify pgrst,'reload schema';
