-- Prevent future duplicate dormitory names across every owner while keeping
-- existing listings intact. Names compare case-insensitively with collapsed
-- whitespace; unchanged names on legacy duplicate rows remain editable.
create or replace function public.prevent_duplicate_dorm_names()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  normalized_name text;
  normalized_old_name text;
begin
  normalized_name := lower(regexp_replace(btrim(new.name), '\s+', ' ', 'g'));

  if normalized_name = '' then
    return new;
  end if;

  if tg_op = 'UPDATE' then
    normalized_old_name := lower(regexp_replace(btrim(old.name), '\s+', ' ', 'g'));
    if normalized_old_name = normalized_name then
      return new;
    end if;
  end if;

  -- Serialize concurrent creates/renames with the same normalized name.
  perform pg_advisory_xact_lock(hashtextextended(normalized_name, 0));

  if exists (
    select 1
    from public.dorms as existing
    where lower(regexp_replace(btrim(existing.name), '\s+', ' ', 'g')) = normalized_name
      and existing.dorm_id is distinct from new.dorm_id
  ) then
    raise exception using
      errcode = '23505',
      message = 'A dormitory with this name already exists. Please choose a unique listing name.';
  end if;

  return new;
end;
$$;

revoke all on function public.prevent_duplicate_dorm_names() from public, anon, authenticated;

drop trigger if exists dorm_name_unique_before_insert on public.dorms;
create trigger dorm_name_unique_before_insert
before insert on public.dorms
for each row execute function public.prevent_duplicate_dorm_names();

drop trigger if exists dorm_name_unique_before_name_update on public.dorms;
create trigger dorm_name_unique_before_name_update
before update of name on public.dorms
for each row execute function public.prevent_duplicate_dorm_names();
