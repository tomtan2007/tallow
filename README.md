<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Tallow app icon: a black pill outline, two thirds filled with pale blue">
</p>

<h1 align="center">Tallow</h1>

<p align="center">
  <strong>A quiet study timer for your Mac's menu bar.</strong><br>
  Time a session, see where your week went, and study alongside friends.
</p>

<p align="center">
  <a href="https://github.com/tomtan2007/tallow/releases/latest"><img src="https://img.shields.io/github/v/release/tomtan2007/tallow?style=flat-square&label=download&color=000000" alt="Download the latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-000000?style=flat-square" alt="Requires macOS 14 or later">
  <img src="https://img.shields.io/badge/Swift-6-000000?style=flat-square" alt="Written in Swift 6">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-000000?style=flat-square" alt="MIT license"></a>
</p>

<p align="center">
  <a href="#install">Install</a> &nbsp;&nbsp;
  <a href="#features">Features</a> &nbsp;&nbsp;
  <a href="#shortcuts">Shortcuts</a> &nbsp;&nbsp;
  <a href="#privacy">Privacy</a> &nbsp;&nbsp;
  <a href="#questions">Questions</a>
</p>

<p align="center">
  <img src="docs/images/hero.png" alt="Tallow's dashboard showing three hours of study on a timeline, with the menu bar timer counting down in front">
</p>

Tallow is free and open source, with no ads, tracking or limits. You sign in with
Google the first time, and after that the timer works offline too.

## Install

Tallow needs macOS 14 or later, and runs on Apple silicon and Intel. Paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/tomtan2007/tallow/main/install.sh | sh
```

The [install script](install.sh) puts the latest Tallow in your Applications folder and
opens it. After that, Tallow updates itself: when a new version is out, click **Update**.

**Or download it yourself:**

1. [Download Tallow](https://github.com/tomtan2007/tallow/releases/latest/download/Tallow.zip), open the zip, and drag Tallow to your Applications folder.
2. Open Tallow. The first time, macOS says it can't check the app. Click **Done**, go to **System Settings > Privacy & Security**, and click **Open Anyway** next to Tallow.

> [!NOTE]
> Tallow isn't notarized, a check by Apple that needs a paid developer account. macOS
> warns you about that for apps downloaded in a browser, but not for ones installed from
> Terminal. If you'd rather not rely on either, [build Tallow yourself](#development).

The first time you open Tallow, sign in with Google and pick a name and handle. After
that, opening Tallow shows your dashboard. Close it and Tallow stays in your menu bar, as a
small pill.

## Features

### Start a timer in seconds

<p align="center">
  <img src="docs/images/timer.png" alt="Three timer panels: a named session in blue, a focus round in pink and a break in green">
</p>

- **Set it your way.** Drag the bar, pick a preset, or type `25`, `1:30:00` or `1h 20m`.
- **Work in rounds.** Pomodoro mode has focus and break lengths you can change, and can start the next round for you.
- **Finish without being interrupted.** A sound plays and the timer appears, but your typing stays in the app you're using.
- **Keep it in sight.** A small floating countdown can stay above your other windows.
- **Quit without losing your place.** A running timer picks up where it should be when you reopen Tallow.
- **Stay up to date.** Tallow checks for a new version once a day and installs it with one click. A running timer keeps going.

### See where your time went

<p align="center">
  <img src="docs/images/week.png" alt="The week view: a lane for each day, with blocks where you studied and a total of 11 hours 42 minutes">
</p>

- **Plan your day.** Name your sessions, sort them by subject and tick them off. Press play on one to time it.
- **See when you studied.** Each day gets a lane with a block for every stretch. Pauses and Pomodoro breaks aren't counted.
- **Follow your month.** Each day is a pill that fills as you approach your daily goal.

### Study with friends

<p align="center">
  <img src="docs/images/friends.png" alt="The friends page: who is studying right now, a friend request to accept, and how long each friend has studied today and this week">
</p>

- **See who's studying.** Friends appear with their time for today and for the week, and what they're studying if they share it.
- **Add friends by handle.** Yours is shown right where you type theirs, so it's easy to pass on.
- **Know when they start.** Get a silent notification when a friend you choose starts or stops. Breaks don't count as stopping.
- **Choose who sees more.** Friends see only your totals, unless you turn on full visibility for them.

### Make it yours

<p align="center">
  <img src="docs/images/profiles.png" alt="A friend's page with their photo, bio and sessions, next to the page for editing your own profile">
</p>

- **Set up your profile.** Add a photo and a short bio, and change your name or handle whenever you like.
- **Keep it among friends.** Only people you've accepted can see your photo and bio.

## Shortcuts

| To do this | Do this |
|---|---|
| Start a time you typed | Press <kbd>Return</kbd> |
| Pause or resume | Press <kbd>Space</kbd> |
| Open the dashboard | Open Tallow again, or click the calendar button |
| Move between days or weeks | Press <kbd>⌘</kbd> <kbd>[</kbd> or <kbd>⌘</kbd> <kbd>]</kbd> |
| Add a session to a subject | Click the **+** beside the subject |
| Rename a session | Click its name in the dashboard |
| Move or delete a session | Right-click it in the dashboard |
| Show the floating countdown | Click the button beside the gear |
| Edit your profile | Click your row on the Friends page |
| Change presets, sounds or your daily goal | Click the gear |
| Check for updates | Choose **Tallow > Check for Updates** |
| Quit | Click the gear, then **Quit Tallow** |

## Privacy

- **Your history** stays in a file on your Mac.
- **Tallow's server** gets your profile, your daily totals and whether you're studying, and shows them only to friends you've accepted. Session names, subjects and study times are sent only while you've given at least one friend full visibility.
- **Updates** are checked once a day by asking GitHub for the latest release. That request carries no account or study data. You can turn it off in Settings.
- **Deleting your account** removes your data from the server's database right away.

[PRIVACY.md](PRIVACY.md) lists everything that is stored, and who can see it.

## Questions

<details>
<summary><strong>Why do I need to sign in?</strong></summary>
<br>

Your account holds your profile and friends. Tallow asks Google only for your email address,
name and picture link. If you'd rather not have an account, [build Tallow yourself](#development)
with `TallowServerURL` left empty in `Info.plist`. The timer and dashboard work without one.
</details>

<details>
<summary><strong>Where is my study history kept?</strong></summary>
<br>

In `~/Library/Application Support/Tallow/study.json`. Copy that file to back it up.
</details>

<details>
<summary><strong>How do I update?</strong></summary>
<br>

When a new version is out, the dashboard says so, and the gear in the timer shows a dot. Click
**Update**, and Tallow reopens a few seconds later. Versions before 1.2 can't do this; run the
install line once more. To check yourself, choose **Tallow > Check for Updates**. Tallow checks
the download against GitHub's record of it, and installs nothing that doesn't match.
</details>

<details>
<summary><strong>Why does macOS ask for my password after an update?</strong></summary>
<br>

Your sign-in is kept in your Mac's keychain. macOS treats each
version as a new app, so it asks before letting the new one read it. Choose **Always Allow**.
</details>

<details>
<summary><strong>Why didn't I hear about a friend starting?</strong></summary>
<br>

Tallow has to be open and your Mac awake. News can take about a minute to arrive. Also
check that notifications are on for Tallow in System Settings.
</details>

<details>
<summary><strong>Can I use it on two Macs?</strong></summary>
<br>

Yes, but your history isn't synced between them. If both use the same account, friends
see the total from whichever Mac changed last.
</details>

Something else? [Open an issue](https://github.com/tomtan2007/tallow/issues).

## Development

Tallow is a Swift package with no third-party dependencies. To build and install it,
you need Xcode 16 or later:

```bash
git clone https://github.com/tomtan2007/tallow.git
cd tallow
./build.sh
cp -R build/Tallow.app /Applications/
open /Applications/Tallow.app
```

| Folder | What's in it |
|---|---|
| `Sources/TallowCore` | Timer, time parsing, Pomodoro rounds, study history and accounts |
| `Sources/Tallow` | Menu bar item, dashboard, friends, floating countdown and sounds |
| `Server` | The friends database, its privacy tests and a local stand-in |
| `Tests` | Unit tests |
| `Tools` | Scripts that make the icon, the sounds and this page's pictures |

```bash
swift test                               # Run the unit tests
swift run Tallow --snapshots snapshots   # Draw every screen to PNG files
```

Read more about [the design](docs/design.md) and [how friends works](docs/friends.md).

## License

Tallow is available under the [MIT License](LICENSE).
