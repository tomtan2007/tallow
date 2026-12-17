-- Tallow friends. Paste this into the SQL editor of a new Supabase project.
-- Friends can see a name, a handle, seconds studied per day, and whether someone
-- is studying now. Session and subject names are never sent here.

create schema if not exists private;

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  handle text not null unique check (handle ~ '^[a-z0-9_]{3,20}$'),
  name text not null check (char_length(btrim(name)) between 1 and 40),
  created_at timestamptz not null default now()
);

create table public.friendships (
  requester uuid not null references public.profiles (id) on delete cascade,
  addressee uuid not null references public.profiles (id) on delete cascade,
  accepted boolean not null default false,
  created_at timestamptz not null default now(),
  primary key (requester, addressee),
  check (requester <> addressee)
);
-- One row for a pair, whoever asked first.
create unique index friendships_pair on public.friendships (least(requester, addressee), greatest(requester, addressee));
create index friendships_addressee on public.friendships (addressee);

create table public.study_days (
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  day date not null,
  seconds integer not null check (seconds between 0 and 90000),
  primary key (user_id, day)
);

create table public.presence (
  user_id uuid primary key default auth.uid() references public.profiles (id) on delete cascade,
  studying_until timestamptz
);

-- Runs with the owner's rights so that policies can use it without recursing.
create function private.linked(other uuid, must_be_accepted boolean) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.friendships f
    where (f.accepted or not must_be_accepted)
      and ((f.requester = auth.uid() and f.addressee = other) or (f.addressee = auth.uid() and f.requester = other))
  )
$$;

alter table public.profiles enable row level security;
alter table public.friendships enable row level security;
alter table public.study_days enable row level security;
alter table public.presence enable row level security;

create policy "own or linked" on public.profiles for select to authenticated using (id = (select auth.uid()) or private.linked(id, false));
create policy "create own" on public.profiles for insert to authenticated with check (id = (select auth.uid()));
create policy "change own" on public.profiles for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));

create policy "either side sees" on public.friendships for select to authenticated using ((select auth.uid()) in (requester, addressee));
create policy "either side ends" on public.friendships for delete to authenticated using ((select auth.uid()) in (requester, addressee));

create policy "own or friends" on public.study_days for select to authenticated using (user_id = (select auth.uid()) or private.linked(user_id, true));
create policy "add own" on public.study_days for insert to authenticated with check (user_id = (select auth.uid()));
create policy "change own" on public.study_days for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

create policy "own or friends" on public.presence for select to authenticated using (user_id = (select auth.uid()) or private.linked(user_id, true));
create policy "add own" on public.presence for insert to authenticated with check (user_id = (select auth.uid()));
create policy "change own" on public.presence for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- Asks by exact handle. If they already asked you, this accepts.
create function public.request_friend(friend_handle text) returns text
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  them uuid;
begin
  if me is null or not exists (select 1 from public.profiles where id = me) then raise exception 'no_profile'; end if;
  if (select count(*) from public.friendships where requester = me and not accepted) >= 30 then raise exception 'too_many_requests'; end if;
  select id into them from public.profiles where handle = lower(btrim(friend_handle));
  if them is null then raise exception 'not_found'; end if;
  if them = me then raise exception 'own_handle'; end if;
  update public.friendships set accepted = true where requester = them and addressee = me;
  if found then return 'accepted'; end if;
  insert into public.friendships (requester, addressee) values (me, them) on conflict do nothing;
  return 'requested';
end
$$;

create function public.accept_friend(friend uuid) returns void
language sql security definer set search_path = '' as $$
  update public.friendships set accepted = true where requester = friend and addressee = auth.uid()
$$;

-- Everything the friends page shows. Runs as the caller, so the policies above apply.
create function public.friends_feed(since date) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'me', (select jsonb_build_object('id', p.id, 'handle', p.handle, 'name', p.name) from public.profiles p where p.id = auth.uid()),
    'people', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p.id, 'handle', p.handle, 'name', p.name,
        'status', case when f.accepted then 'friend' when f.addressee = auth.uid() then 'incoming' else 'outgoing' end,
        'studying_until', (select extract(epoch from s.studying_until) from public.presence s where s.user_id = p.id and s.studying_until > now()),
        'days', coalesce((select jsonb_object_agg(d.day, d.seconds) from public.study_days d where d.user_id = p.id and d.day >= since), '{}'::jsonb)
      ) order by lower(p.name), p.id)
      from public.friendships f
      join public.profiles p on p.id = case when f.requester = auth.uid() then f.addressee else f.requester end
      where auth.uid() in (f.requester, f.addressee)
    ), '[]'::jsonb)
  )
$$;

-- Deleting the sign-in deletes everything above through the cascades.
create function public.delete_account() returns void
language sql security definer set search_path = '' as $$
  delete from auth.users where id = auth.uid()
$$;

-- Supabase grants broad access by default. Take it away, then give back only what the app uses.
revoke all on public.profiles, public.friendships, public.study_days, public.presence from anon, authenticated;
revoke all on function public.request_friend(text), public.accept_friend(uuid), public.friends_feed(date), public.delete_account() from public, anon, authenticated;
revoke all on function private.linked(uuid, boolean) from public;
grant usage on schema private to authenticated;
grant execute on function private.linked(uuid, boolean) to authenticated;
grant select, insert (id, handle, name), update (handle, name) on public.profiles to authenticated;
grant select, delete on public.friendships to authenticated;
grant select, insert, update on public.study_days, public.presence to authenticated;
grant execute on function public.request_friend(text), public.accept_friend(uuid), public.friends_feed(date), public.delete_account() to authenticated;
