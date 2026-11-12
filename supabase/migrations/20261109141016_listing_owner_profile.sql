-- Only the public owner identity/contact attached to a visible listing, never a full profile.
create or replace function private.listing_owner_profile(p_dorm_id uuid) returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
   'owner_display_name',coalesce(nullif(o.full_name,''),nullif(a.full_name,''),d.owner_display_name),
   'owner_avatar_url',coalesce(nullif(o.avatar_url,''),nullif(a.avatar_url,'')),
   'contact_phone',coalesce(nullif(o.phone_number,''),nullif(a.phone_number,''),d.contact_phone),
   'contact_email',d.contact_email)
 from public.dorms d left join public.owners o on o.owner_id=d.owner_id left join public.admins a on a.admin_id=d.owner_id
 where d.dorm_id=p_dorm_id and (select auth.uid()) is not null and private.account_is_active((select auth.uid()))
   and ((d.status='active' and d.approval_status='approved') or d.owner_id=(select auth.uid()) or private.is_admin());
$$;
revoke all on function private.listing_owner_profile(uuid) from public,anon,authenticated;
grant execute on function private.listing_owner_profile(uuid) to authenticated;
create or replace function public.get_listing_owner_profile(p_dorm_id uuid) returns jsonb
language sql stable security invoker set search_path='' as $$ select private.listing_owner_profile(p_dorm_id); $$;
revoke all on function public.get_listing_owner_profile(uuid) from public,anon;
grant execute on function public.get_listing_owner_profile(uuid) to authenticated;
notify pgrst,'reload schema';
