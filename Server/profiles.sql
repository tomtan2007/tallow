-- Photos and bios. Run this once, after visibility.sql.
-- Only accepted friends see them. A pending request shows a name and a handle, as before.

create table public.about (
  user_id uuid primary key default auth.uid() references public.profiles (id) on delete cascade,
  bio text not null default '' check (char_length(bio) <= 160),
  -- A small JPEG, in base64.
  photo text check (photo ~ '^/9j/[A-Za-z0-9+/]+=*$' and octet_length(photo) <= 60000),
  -- Changes with the photo, so that the app fetches each one once.
  photo_id text generated always as (md5(photo)) stored
);
alter table public.about enable row level security;

create policy "own or friends" on public.about for select to authenticated using (user_id = (select auth.uid()) or private.linked(user_id, true));
create policy "add own" on public.about for insert to authenticated with check (user_id = (select auth.uid()));
create policy "change own" on public.about for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- Saves everything or nothing. A null photo keeps the current one, and an empty one removes it.
create function public.save_profile(new_handle text, new_name text, new_bio text, new_photo text) returns void
language plpgsql security invoker set search_path = '' as $$
begin
  update public.profiles set handle = new_handle, name = new_name where id = auth.uid();
  if not found then raise exception 'no_profile'; end if;
  insert into public.about (user_id, bio, photo) values (auth.uid(), new_bio, nullif(new_photo, ''))
  on conflict (user_id) do update set bio = excluded.bio, photo = case when new_photo is null then public.about.photo else excluded.photo end;
end
$$;

create function public.friend_photos(wanted uuid[]) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_object_agg(user_id, jsonb_build_object('id', photo_id, 'photo', photo)), '{}'::jsonb)
  from public.about where user_id = any (wanted[1:20]) and photo is not null
$$;

create or replace function public.friends_feed(since date) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'me', (select jsonb_build_object('id', p.id, 'handle', p.handle, 'name', p.name, 'bio', b.bio, 'photo_id', b.photo_id)
           from public.profiles p left join public.about b on b.user_id = p.id where p.id = auth.uid()),
    'people', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p.id, 'handle', p.handle, 'name', p.name, 'bio', b.bio, 'photo_id', b.photo_id,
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
      left join public.about b on b.user_id = p.id
      where auth.uid() in (f.requester, f.addressee)
    ), '[]'::jsonb)
  )
$$;

revoke all on public.about from anon, authenticated;
revoke all on function public.save_profile(text, text, text, text), public.friend_photos(uuid[]) from public, anon, authenticated;
grant select, insert (user_id, bio, photo), update (bio, photo) on public.about to authenticated;
grant execute on function public.save_profile(text, text, text, text), public.friend_photos(uuid[]) to authenticated;
