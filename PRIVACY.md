# Privacy

Tallow asks you to sign in with Google before you use it. Until you do, it contacts
no server. Your full study history is kept on your Mac.

## What signing in stores

Signing in happens on Google's page in your browser, so Tallow never sees your
Google password. Tallow's server stores:

| What | Who can see it |
|---|---|
| Your Google account's email address, name and picture link, kept by the sign-in service | You, and the person who runs the server |
| The name and handle you choose | You, and anyone you have a friendship or a pending request with |
| The photo and bio you add, if any | You and friends you accepted |
| Seconds studied per day, from two weeks before you sign in | You and friends you accepted |
| Whether a study timer is running or paused, and when it ends | You and friends you accepted |
| Which friends you chose for full visibility | You, and each friend you chose |
| If you chose anyone: the names, subjects, times and done marks of your sessions, starting with the past week | You and the friends you chose |

The person who runs the server can technically read everything in this table.
The names of your sessions and subjects, and the times of day you studied, are
sent only while at least one friend has full visibility. Turn it off for everyone
and they are deleted from the server. Removing a friend also ends it for them.

Tallow shrinks your photo to a small square before sending it, which leaves out
details such as where it was taken. Your Google picture is never used as your photo.

Notifications about friends are made on your Mac. Who you are notified about is
not sent anywhere.

The data is stored with [Supabase](https://supabase.com/privacy). It is used only
to show you and your friends the friends page. It is not sold, shared with advertisers or used for
tracking.

## Updates

Once a day, Tallow asks GitHub for the latest release, and downloads it from GitHub if you
click **Update**. Those requests carry no account or study data, though GitHub sees your IP
address, as any website does. Turn off **Check for updates daily** in Settings to stop them.

## Removing your data

On the friends page, click your handle and choose **Delete Account**. This removes
your profile, photo, friendships and everything you shared from the server's database right away.
Backups kept by Supabase may hold a copy until they expire. Your history on your
Mac stays where it is, and you can sign in again to get back to it.

## Questions

Open an issue at <https://github.com/tomtan2007/tallow/issues>.
