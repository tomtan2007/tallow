# Friends

Friends need a server to hold accounts. Tallow uses a [Supabase](https://supabase.com)
project with Google sign-in. A build without one hides the friends page
and has no sign-in: leave `TallowServerURL` empty in `Info.plist`.

## Set up a server

1. **Create a Supabase project.** Keep its database password somewhere safe. Tallow doesn't need it.
2. **Create the tables.** Open the SQL editor, paste in [`Server/schema.sql`](../Server/schema.sql) and run it once.
   Then do the same with [`Server/visibility.sql`](../Server/visibility.sql), and after it
   [`Server/profiles.sql`](../Server/profiles.sql).
3. **Create a Google client.** In a [Google Cloud](https://console.cloud.google.com) project, set up the
   consent screen, then create an OAuth client of type **Web application**. Add this redirect URI:
   `https://YOUR-PROJECT.supabase.co/auth/v1/callback`
4. **Turn on Google sign-in.** In Supabase, open Authentication, then the Google provider. Paste in the
   client ID and secret. The secret belongs only there, never in the app.
   Turn off the Email provider, so Google is the only way in.
5. **Allow the way back.** In Supabase's URL configuration for authentication, add the redirect URL `tallow://signed-in`.
6. **Point the app at it.** In `Sources/Tallow/Resources/Info.plist`, set `TallowServerURL` to the project's
   URL and `TallowServerKey` to its **publishable** key. That key is meant to be public: the rules in
   those scripts decide who can see what. Tallow refuses to use a secret key.
7. Run `./build.sh`.

Tallow asks Google only for a name and email address. By
[Google's rules](https://support.google.com/cloud/answer/15549945?hl=en), anyone can sign in to
an app like that, even while its project is in testing.

## What is shared

See [PRIVACY.md](../PRIVACY.md). Totals for the last two weeks are sent when they
change, at most a few times an hour while a timer runs.

With notifications on for a friend, Tallow asks the server about once a minute
whether anyone started or stopped. A pause or a Pomodoro break counts as "on a
break" for up to half an hour, not as stopping. Nothing arrives while Tallow is
closed or the Mac is asleep.

If you use Tallow on two Macs with one account, each sends its own total for a
day, and the last one to change wins.

## Try it without a server

`Server/local.mjs` runs the real database scripts on your Mac and imitates the few
Supabase calls Tallow makes:

```bash
cd Server && npm install --no-save @electric-sql/pglite && node local.mjs
```

`Server/test.mjs` checks who can see and change what. With the local server
running, this also tests the app's side:

```bash
TALLOW_SERVER=http://127.0.0.1:54321 swift test
```
