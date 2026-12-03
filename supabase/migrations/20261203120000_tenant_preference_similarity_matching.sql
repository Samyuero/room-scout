-- Store the strictly limited, consented preference snapshot used for anonymized dorm-level matching.
create table if not exists public.tenant_match_preferences (
  renter_id uuid primary key references auth.users(id) on delete cascade,
  preferences jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

alter table public.tenant_match_preferences enable row level security;
revoke all on public.tenant_match_preferences from public, anon, authenticated;

create or replace function public.get_tenant_preference_sharing()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.tenant_match_preferences p
    where p.renter_id = (select auth.uid())
  );
$$;

create or replace function public.set_tenant_preference_sharing(p_enabled boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  own_preferences jsonb;
begin
  if actor is null then raise exception 'Authentication required'; end if;

  if coalesce(p_enabled, false) then
    select r.behavior_preferences into own_preferences
    from public.renters r where r.renter_id = actor;
    if own_preferences is null then raise exception 'Save dorm preferences before opting in'; end if;

    insert into public.tenant_match_preferences (renter_id, preferences, updated_at)
    values (
      actor,
      jsonb_build_object(
        'amenities', case when jsonb_typeof(own_preferences->'amenities') = 'array' then own_preferences->'amenities' else '[]'::jsonb end,
        'utilities', case when jsonb_typeof(own_preferences->'utilities') = 'array' then own_preferences->'utilities' else '[]'::jsonb end,
        'house_rules', case when jsonb_typeof(own_preferences->'house_rules') = 'array' then own_preferences->'house_rules' else '[]'::jsonb end,
        'gender_policy', coalesce(own_preferences->'gender_policy', '""'::jsonb),
        'curfew', coalesce(own_preferences->'curfew', '""'::jsonb),
        'room_type', coalesce(own_preferences->'room_type', '""'::jsonb)
      ),
      now()
    )
    on conflict (renter_id) do update
      set preferences = excluded.preferences, updated_at = now();
  else
    delete from public.tenant_match_preferences where renter_id = actor;
  end if;
end;
$$;

-- Scores compare only explicitly selected, overlapping categorical preferences. No IDs, values, or peer counts are returned.
create or replace function public.get_similar_tenant_preference_scores(p_dorm_ids uuid[])
returns table (dorm_id uuid, similarity numeric)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
begin
  if actor is null then raise exception 'Authentication required'; end if;
  if coalesce(cardinality(p_dorm_ids), 0) > 200 then raise exception 'Too many dormitories requested'; end if;

  return query
  with own_preferences as (
    select r.behavior_preferences as value
    from public.renters r where r.renter_id = actor
  ), peers as (
    select distinct r.dorm_id, r.user_id as peer_id, tm.preferences as value
    from public.rentals r
    join public.dorms d on d.dorm_id = r.dorm_id
    join public.tenant_match_preferences tm on tm.renter_id = r.user_id
    where r.status = 'active'
      and d.status = 'active'
      and d.approval_status = 'approved'
      and r.user_id is not null
      and r.user_id <> actor
      and r.dorm_id = any(coalesce(p_dorm_ids, '{}'::uuid[]))
  ), field_scores as (
    select p.dorm_id, p.peer_id, s.score
    from peers p
    cross join own_preferences own
    cross join lateral (
      select avg(case
        when f.is_array then
          (select count(*)::numeric from (
            select lower(btrim(a.value)) as value
            from jsonb_array_elements_text(own.value->f.field) a(value)
            intersect
            select lower(btrim(b.value)) as value
            from jsonb_array_elements_text(p.value->f.field) b(value)
          ) intersection) /
          nullif((select count(*)::numeric from (
            select lower(btrim(a.value)) as value
            from jsonb_array_elements_text(own.value->f.field) a(value)
            union
            select lower(btrim(b.value)) as value
            from jsonb_array_elements_text(p.value->f.field) b(value)
          ) preference_union), 0)
        else case when lower(btrim(own.value->>f.field)) = lower(btrim(p.value->>f.field)) then 1.0 else 0.0 end
      end) as score
      from (values
        ('amenities', true), ('utilities', true), ('house_rules', true),
        ('gender_policy', false), ('curfew', false), ('room_type', false)
      ) f(field, is_array)
      where (
        f.is_array
        and jsonb_typeof(own.value->f.field) = 'array'
        and jsonb_array_length(own.value->f.field) > 0
        and jsonb_typeof(p.value->f.field) = 'array'
        and jsonb_array_length(p.value->f.field) > 0
      ) or (
        not f.is_array
        and nullif(btrim(own.value->>f.field), '') is not null
        and nullif(btrim(p.value->>f.field), '') is not null
      )
    ) s
    where s.score is not null
  ), dorm_scores as (
    select fs.dorm_id, avg(fs.score) as score, count(*) as sample_size
    from field_scores fs
    group by fs.dorm_id
  )
  select ds.dorm_id, round(ds.score, 4)
  from dorm_scores ds
  where ds.sample_size >= 3;
end;
$$;

revoke all on function public.get_tenant_preference_sharing() from public, anon;
revoke all on function public.set_tenant_preference_sharing(boolean) from public, anon;
revoke all on function public.get_similar_tenant_preference_scores(uuid[]) from public, anon;
grant execute on function public.get_tenant_preference_sharing() to authenticated;
grant execute on function public.set_tenant_preference_sharing(boolean) to authenticated;
grant execute on function public.get_similar_tenant_preference_scores(uuid[]) to authenticated;
