// A stand-in for Supabase, for trying and testing friends on one Mac.
// It runs the real database scripts, and imitates only the calls Tallow makes. Nothing is saved.
// Run with: cd Server && npm install --no-save @electric-sql/pglite && node local.mjs
// Sign-in needs no password: each new sign-in is the next made-up person.
import { PGlite } from '@electric-sql/pglite'
import { createHash, randomUUID } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import { createServer } from 'node:http'

const db = new PGlite()
await db.exec(`
  create role anon; create role authenticated;
  create schema auth; grant usage on schema auth, public to anon, authenticated;
  create table auth.users (id uuid primary key);
  create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('test.uid', true), '')::uuid $$;
`)
for (const f of ['schema.sql', 'visibility.sql', 'profiles.sql']) await db.exec(await readFile(new URL(f, import.meta.url), 'utf8'))

const names = ['Ana Ruiz', 'Ben Okafor', 'Chloe Park', 'Dev Shah']
const codes = new Map(), access = new Map(), refresh = new Map()
let signIns = 0
const lifetime = Number(process.env.TOKEN_SECONDS ?? 3600)

function grant(user) {
  const a = randomUUID(), r = randomUUID()
  access.set(a, { user, until: Date.now() + lifetime * 1000 }); refresh.set(r, user)
  return { access_token: a, refresh_token: r, expires_in: lifetime, token_type: 'bearer', user: { id: user.id, user_metadata: { full_name: user.name } } }
}

const as = (uid, sql, args = []) => db.transaction(async tx => {
  await tx.query(`select set_config('test.uid', $1, true)`, [uid ?? ''])
  await tx.exec(`set local role ${uid ? 'authenticated' : 'anon'}`)
  return (await tx.query(sql, args)).rows
})

const keys = { profiles: [], study_days: ['user_id', 'day'], presence: ['user_id'], full_access: ['owner', 'friend'], study_details: ['user_id', 'day'] }
const args = { request_friend: ['friend_handle'], accept_friend: ['friend'], friends_feed: ['since'], friends_studying: [], delete_account: [], friend_photos: ['wanted'], save_profile: ['new_handle', 'new_name', 'new_bio', 'new_photo'] }

async function rest(uid, method, path, url, body, prefer = '') {
  if (path.startsWith('rpc/')) {
    const name = path.slice(4), list = args[name]
    if (!list || method !== 'POST') return [404, {}]
    const rows = await as(uid, `select public.${name}(${list.map((a, i) => `${a} => $${i + 1}`)}) r`, list.map(a => body[a] ?? null))
    return [200, rows[0].r]
  }
  if (path === 'friendships' && method === 'DELETE') {
    const m = /^\(requester\.eq\.([0-9a-f-]{36}),addressee\.eq\.\1\)$/i.exec(url.searchParams.get('or') ?? '')
    if (!m) return [400, {}]
    await as(uid, 'delete from public.friendships where requester = $1 or addressee = $1', [m[1]])
    return [204]
  }
  if (path === 'full_access' && method === 'DELETE') {
    const m = /^eq\.([0-9a-f-]{36})$/i.exec(url.searchParams.get('friend') ?? '')
    if (!m) return [400, {}]
    await as(uid, 'delete from public.full_access where friend = $1', [m[1]])
    return [204]
  }
  if (keys[path] && method === 'POST') {
    for (const row of [body].flat()) {
      const cols = Object.keys(row)
      if (!cols.every(c => /^[a-z_]+$/.test(c))) return [400, {}]
      const merge = prefer.includes('ignore-duplicates') ? ' on conflict do nothing' : prefer.includes('merge-duplicates') ? ` on conflict (${keys[path]}) do update set ${cols.map(c => `${c} = excluded.${c}`)}` : ''
      await as(uid, `insert into public.${path} (${cols}) values (${cols.map((_, i) => `$${i + 1}`)})${merge}`, Object.values(row))
    }
    return [201]
  }
  return [404, {}]
}

createServer(async (req, res) => {
  const url = new URL(req.url, 'http://localhost')
  const reply = (status, body, headers = {}) => { res.writeHead(status, { 'content-type': 'application/json', ...headers }); res.end(body === undefined ? '' : JSON.stringify(body)) }
  try {
    let text = ''
    for await (const chunk of req) text += chunk
    const body = text ? JSON.parse(text) : {}
    if (url.pathname === '/auth/v1/authorize') {
      const q = url.searchParams
      if (q.get('redirect_to') !== 'tallow://signed-in' || q.get('provider') !== 'google' || q.get('code_challenge_method') !== 's256') return reply(400, {})
      const user = { id: randomUUID(), name: names[signIns++ % names.length] }
      await db.query('insert into auth.users values ($1)', [user.id])
      const code = randomUUID()
      codes.set(code, { user, challenge: q.get('code_challenge') })
      return reply(302, undefined, { location: `tallow://signed-in?code=${code}` })
    }
    if (!req.headers.apikey) return reply(401, {})
    if (url.pathname === '/auth/v1/token') {
      if (url.searchParams.get('grant_type') === 'pkce') {
        const c = codes.get(body.auth_code)
        codes.delete(body.auth_code)
        if (!c || createHash('sha256').update(body.code_verifier).digest('base64url') !== c.challenge) return reply(400, {})
        return reply(200, grant(c.user))
      }
      const user = refresh.get(body.refresh_token)
      refresh.delete(body.refresh_token)
      return user ? reply(200, grant(user)) : reply(400, {})
    }
    const token = access.get((req.headers.authorization ?? '').replace('Bearer ', ''))
    if (!token || token.until < Date.now()) return reply(401, {})
    if (url.pathname === '/auth/v1/logout') return reply(204)
    if (url.pathname.startsWith('/rest/v1/')) return reply(...await rest(token.user.id, req.method, url.pathname.slice(9), url, body, req.headers.prefer))
    reply(404, {})
  } catch (e) {
    reply(e.code ? 400 : 500, { code: e.code, message: e.message })
  }
}).listen(Number(process.env.PORT ?? 54321), '127.0.0.1', () => console.log('Ready on http://127.0.0.1:' + (process.env.PORT ?? 54321)))
