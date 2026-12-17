// Checks who can see and change what, against a real Postgres running in Node.
// Run with: cd Server && npm install --no-save @electric-sql/pglite && node test.mjs
import { PGlite } from '@electric-sql/pglite'
import { readFile } from 'node:fs/promises'

const db = new PGlite()
// The parts of a Supabase project the schema relies on, including its broad default grants.
await db.exec(`
  create role anon; create role authenticated;
  create schema auth; grant usage on schema auth, public to anon, authenticated;
  create table auth.users (id uuid primary key);
  create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('test.uid', true), '')::uuid $$;
  alter default privileges in schema public grant all on tables to anon, authenticated;
  alter default privileges in schema public grant all on functions to anon, authenticated;
`)
for (const f of ['schema.sql', 'visibility.sql', 'profiles.sql']) await db.exec(await readFile(new URL(f, import.meta.url), 'utf8'))

const id = n => `00000000-0000-0000-0000-00000000000${n}`
const [ana, ben, cy] = [1, 2, 3].map(id)
for (const u of [ana, ben, cy]) await db.query('insert into auth.users values ($1)', [u])

async function as(uid, sql, args = [], role = 'authenticated') {
  return db.transaction(async tx => {
    await tx.query(`select set_config('test.uid', $1, true)`, [uid ?? ''])
    await tx.exec(`set local role ${role}`)
    return (await tx.query(sql, args)).rows
  })
}
let failed = 0
const ok = (name, pass) => { console.log(pass ? 'ok  ' : 'FAIL', name); if (!pass) failed++ }
const refused = async (name, ...call) => { try { await as(...call); ok(name, false) } catch (e) { ok(`${name} (${e.message.slice(0, 60)})`, true) } }
const none = async (name, ...call) => ok(name, (await as(...call)).length === 0)
const feed = async u => (await as(u, `select public.friends_feed('2026-01-01') f`))[0].f
const add = 'insert into public.profiles (id, handle, name) values ($1, $2, $3)'

await as(ana, add, [ana, 'ana', 'Ana']); await as(ben, add, [ben, 'ben', 'Ben']); await as(cy, add, [cy, 'cyrus', 'Cy'])
for (const u of [ana, ben]) {
  await as(u, `insert into public.study_days (day, seconds) values ('2026-03-01', 3600)`)
  await as(u, `insert into public.presence (studying_until) values (now() + interval '10 minutes')`)
}

await refused('a second person cannot take a handle', cy, 'update public.profiles set handle = $1', ['ana'])
await refused('handles must be simple', cy, 'update public.profiles set handle = $1', ['No Spaces'])
await refused('you cannot create a profile for someone else', cy, add, [id(4), 'fake', 'Fake'])
await none('strangers cannot see a profile', ana, 'select * from public.profiles where id = $1', [ben])
await none('strangers cannot see study time', ana, 'select * from public.study_days where user_id = $1', [ben])
for (const t of ['profiles', 'friendships', 'study_days', 'presence', 'full_access', 'study_details', 'about']) await refused(`signed out: no access to ${t}`, null, `select * from public.${t}`, [], 'anon')
await refused('signed out: no feed', null, `select public.friends_feed('2026-01-01')`, [], 'anon')
await refused('signed out: no presence', null, 'select public.friends_studying()', [], 'anon')
await refused('signed out: no photos', null, 'select public.friend_photos($1)', [[ana]], 'anon')
await refused('signed out: cannot save a profile', null, `select public.save_profile('x_x', 'X', '', null)`, [], 'anon')
await refused('signed out: cannot delete accounts', null, 'select public.delete_account()', [], 'anon')

// Photos and bios
const save = 'select public.save_profile($1, $2, $3, $4)', jpeg = '/9j/' + 'A'.repeat(400), photos = async (u, of) => (await as(u, 'select public.friend_photos($1) p', [of]))[0].p
await as(ana, save, ['ana', 'Ana', 'Hello', jpeg])
await refused('a taken handle changes nothing', ana, save, ['ben', 'Other', 'Other', ''])
let mine = (await feed(ana)).me
ok('your photo and bio are saved', mine.name === 'Ana' && mine.bio === 'Hello' && (await photos(ana, [ana]))[ana].photo === jpeg && (await photos(ana, [ana]))[ana].id === mine.photo_id)
await as(ana, save, ['ana', 'Ana R', 'Hi', null])
ok('a name can change without the photo', (await feed(ana)).me.photo_id === mine.photo_id && (await feed(ana)).me.name === 'Ana R')
await refused('photos must be JPEGs', ana, save, ['ana', 'Ana', '', btoa('<svg onload=x>')])
await refused('photos must be small', ana, save, ['ana', 'Ana', '', '/9j/' + 'A'.repeat(60000)])
await refused('bios must be short', ana, save, ['ana', 'Ana', 'x'.repeat(161), null])
await refused('saving needs a profile', id(5), save, ['nobody_', 'N', '', null])
await refused('you cannot write about someone else', ben, `insert into public.about (user_id, bio) values ($1, 'x')`, [ana])
ok('strangers see no photo', Object.keys(await photos(ben, [ana])).length === 0)
await none('or bio', ben, 'select * from public.about')

await refused('unknown handle', ana, `select public.request_friend('nobody')`)
await refused('cannot befriend yourself', ana, `select public.request_friend('ana')`)
await as(ana, `select public.request_friend(' BEN ')`)
let a = await feed(ana), b = await feed(ben)
ok('a request shows on both sides', a.people[0].status === 'outgoing' && b.people[0].status === 'incoming')
ok('a pending request reveals no study time to either side', [a, b].every(f => f.people[0].studying_until === null && Object.keys(f.people[0].days).length === 0))
ok('a pending request reveals no photo or bio', b.people[0].bio === null && b.people[0].photo_id === null && Object.keys(await photos(ben, [ana])).length === 0)
await refused('you cannot add a friendship directly', ana, 'insert into public.friendships values ($1, $2, true)', [ana, cy])
await refused('you cannot accept by editing the table', ana, 'update public.friendships set accepted = true')
await as(ana, 'select public.accept_friend($1)', [ben])
ok('you cannot accept your own request', (await feed(ana)).people[0].status === 'outgoing')

await as(ben, 'select public.accept_friend($1)', [ana])
a = await feed(ana)
ok('friends see totals and presence', a.people[0].status === 'friend' && a.people[0].days['2026-03-01'] === 3600 && a.people[0].studying_until > Date.now() / 1000)
ok('the feed says who you are', a.me.handle === 'ana')
ok('others still see nothing', (await feed(cy)).people.length === 0)
await as(ana, 'update public.study_days set seconds = 1 where user_id = $1', [ben])
ok('friends cannot change your time', (await feed(ana)).people[0].days['2026-03-01'] === 3600)
await refused('you cannot add time for someone else', ana, `insert into public.study_days values ($1, '2026-03-02', 5)`, [ben])
await as(cy, 'delete from public.friendships')
ok('outsiders cannot end a friendship', (await feed(ana)).people.length === 1)

ok('friends see the photo and bio', (await feed(ben)).people[0].bio === 'Hi' && (await photos(ben, [ana]))[ana].photo === jpeg)
await none('but cannot change them', ben, `update public.about set bio = 'x' where user_id = $1 returning 1`, [ana])
await as(ana, save, ['ana_new', 'Ana', '', ''])
ok('a new handle keeps friends, and a photo can be removed', (await feed(ben)).people[0].handle === 'ana_new' && (await feed(ben)).people[0].photo_id === null)
await as(ana, save, ['ana', 'Ana', 'Hi', jpeg])

// Full visibility
const show = 'insert into public.full_access (friend) values ($1)'
const tell = `insert into public.study_details (day, sessions) values ('2026-03-01', '[{"name":"Essay"}]') on conflict (user_id, day) do update set sessions = excluded.sessions`
const hide = 'delete from public.full_access where friend = $1'
await refused('details are not stored while no one may see them', ana, tell)
await refused('you cannot show yourself to a stranger', ana, show, [cy])
await refused('you cannot give yourself access to a friend', ben, 'insert into public.full_access (owner, friend) values ($1, $2)', [ana, ben])
await as(ana, show, [ben]); await as(ana, tell); await as(ana, tell)
let seen = (await feed(ben)).people[0]
ok('a chosen friend sees the details', seen.shows_me && !seen.sees_mine && seen.details['2026-03-01'][0].name === 'Essay')
ok('and it is not mutual', (await feed(ana)).people[0].sees_mine && !(await feed(ana)).people[0].shows_me)
await none('a friend cannot change who sees you', ben, 'delete from public.full_access returning *')
ok('a friend can check who is studying', (await as(ben, 'select public.friends_studying() r'))[0].r[0].studying === true)
ok('a stranger cannot', (await as(cy, 'select public.friends_studying() r'))[0].r.length === 0)

await as(cy, `select public.request_friend('ana')`); await as(ana, `select public.request_friend('cyrus')`)
ok('asking someone who asked you accepts', (await feed(cy)).people[0].status === 'friend')
const third = (await feed(cy)).people[0]
ok('a friend who was not chosen sees totals only', third.days['2026-03-01'] === 3600 && Object.keys(third.details).length === 0 && !third.shows_me)
await none('and cannot read the details directly', cy, 'select * from public.study_details')
await as(ana, show, [cy]); await as(ana, hide, [cy])
ok('taking it back leaves the others', Object.keys((await feed(cy)).people[0].details).length === 0 && Object.keys((await feed(ben)).people[0].details).length === 1)
await as(ana, hide, [ben])
await none('hiding from everyone deletes the details', ana, 'select * from public.study_details')
await as(ana, show, [ben]); await as(ana, tell)
await as(ana, 'delete from public.friendships where $1 in (requester, addressee)', [ben])
await none('ending a friendship hides study time again', ana, 'select * from public.study_days where user_id = $1', [ben])

await as(ana, `select public.request_friend('ben')`); await as(ben, 'select public.accept_friend($1)', [ana])
ok('becoming friends again does not bring full visibility back', !(await feed(ben)).people[0].shows_me)
await as(ana, show, [ben]); await as(ana, tell)

await as(ana, 'select public.delete_account()')
const left = (await db.query(`select (select count(*) from auth.users)::int u, (select count(*) from public.profiles where id = $1)::int p,
  (select count(*) from public.study_days where user_id = $1)::int d, (select count(*) from public.friendships)::int f, (select count(*) from public.study_details)::int + (select count(*) from public.full_access)::int + (select count(*) from public.about)::int x`, [ana])).rows[0]
ok('deleting an account removes all of it, and nobody else', left.u === 2 && left.p === 0 && left.d === 0 && left.f === 0 && left.x === 0)
console.log(failed ? `${failed} FAILED` : 'ALL PASSED')
process.exit(failed ? 1 : 0)
