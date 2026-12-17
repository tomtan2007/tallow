-- Full visibility for chosen friends, and breaks. Run this once, after schema.sql.
-- Session and subject names are stored only while someone has been chosen to see them.

alter table public.presence add column away_until timestamptz;

create table public.full_access (
  owner uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  friend uuid not null references public.profiles (id) on delete cascade,
  primary key (owner, friend),
  check (owner <> friend)
);
create index full_access_friend on public.full_access (friend);

create table public.study_details (
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  day date not null,
  sessions jsonb not null check (jsonb_typeof(sessions) = 'array' and octet_length(sessions::text) < 300000),
  primary key (user_id, day)
);

create function private.has_viewers() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.full_access where owner = auth.uid())
$$;

create function private.shows_me(other uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.linked(other, true) and exists (select 1 from public.full_access where owner = other and friend = auth.uid())
$$;

-- Ending a friendship ends full visibility both ways, so adding each other again starts fresh.
create function private.after_unfriend() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.full_access
  where (owner = old.requester and friend = old.addressee) or (owner = old.addressee and friend = old.requester);
  return null;
end
$$;
create trigger after_unfriend after delete on public.friendships for each row execute function private.after_unfriend();

-- With no one left to see them, the details are deleted.
create function private.after_hide() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.full_access where owner = old.owner) then
    delete from public.study_details where user_id = old.owner;
  end if;
  return null;
end
$$;
create trigger after_hide after delete on public.full_access for each row execute function private.after_hide();

alter table public.full_access enable row level security;
alter table public.study_details enable row level security;

create policy "either side sees" on public.full_access for select to authenticated using ((select auth.uid()) in (owner, friend));
create policy "choose a friend" on public.full_access for insert to authenticated with check (owner = (select auth.uid()) and private.linked(friend, true));
create policy "take back" on public.full_access for delete to authenticated using (owner = (select auth.uid()));

create policy "own or shown" on public.study_details for select to authenticated using (user_id = (select auth.uid()) or private.shows_me(user_id));
create policy "add own" on public.study_details for insert to authenticated with check (user_id = (select auth.uid()) and private.has_viewers());
create policy "change own" on public.study_details for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()) and private.has_viewers());

create or replace function public.friends_feed(since date) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'me', (select jsonb_build_object('id', p.id, 'handle', p.handle, 'name', p.name) from public.profiles p where p.id = auth.uid()),
    'people', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p.id, 'handle', p.handle, 'name', p.name,
        'status', case when f.accepted then 'friend' when f.addressee = auth.uid() then 'incoming' else 'outgoing' end,
        'studying_until', (select extract(epoch from s.studying_until) from public.presence s where s.user_id = p.id and s.studying_until > now()),
        'away_until', (select extract(epoch from s.away_until) from public.presence s where s.user_id = p.id and s.away_until > now()),
        'sees_mine', exists (select 1 from public.full_access a where a.owner = auth.uid() and a.friend = p.id),
        'shows_me', exists (select 1 from public.full_access a where a.owner = p.id and a.friend = auth.uid()),
        'days', coalesce((select jsonb_object_agg(d.day, d.seconds) from public.study_days d where d.user_id = p.id and d.day >= since), '{}'::jsonb),
        'details', coalesce((select jsonb_object_agg(d.day, d.sessions) from public.study_details d where d.user_id = p.id and d.day >= since), '{}'::jsonb)
      ) order by lower(p.name), p.id)
      from public.friendships f
      join public.profiles p on p.id = case when f.requester = auth.uid() then f.addressee else f.requester end
      where auth.uid() in (f.requester, f.addressee)
    ), '[]'::jsonb)
  )
$$;

-- A small answer, for checking often who is studying.
create function public.friends_studying() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', user_id, 'studying', coalesce(studying_until > now(), false), 'away', coalesce(away_until > now(), false))), '[]'::jsonb)
  from public.presence where user_id <> auth.uid()
$$;

revoke all on public.full_access, public.study_details from anon, authenticated;
revoke all on function public.friends_studying() from public, anon, authenticated;
revoke all on function private.has_viewers(), private.shows_me(uuid), private.after_unfriend(), private.after_hide() from public;
grant execute on function private.has_viewers(), private.shows_me(uuid) to authenticated;
grant select, insert, delete on public.full_access to authenticated;
grant select, insert, update on public.study_details to authenticated;
grant execute on function public.friends_studying() to authenticated;
