<p align="center">
  <img src="docs/images/icon.png" width="112" alt="Tallow app icon: a black pill outline, two thirds filled with pale blue">
</p>

<h1 align="center">Tallow</h1>

<p align="center">A quiet, minimal study timer for the macOS menu bar.</p>

<p align="center">
  <img src="docs/images/panels.png" alt="Three Tallow panels: a named study session in blue, a focus round in pink and a short break in green">
</p>

Set a time, start it and get back to work. The countdown sits in your menu bar,
and Tallow opens itself when time is up. It is free, with no account, tracking,
network access or limit on timers.

## Features

- **Set a time your way.** Drag the bar, type `25`, `1:30:00` or `1h 20m`, or click a preset.
- **Stay in control.** Pause, add five minutes or cancel while it runs.
- **Notice the end without being interrupted.** A sound plays and the panel opens, but keyboard focus stays in the app you are using.
- **Work in rounds.** Pomodoro mode has adjustable focus and break lengths, and can start the next round for you.
- **Keep it in sight.** An optional floating countdown stays above other windows.
- **Read it by color.** Blue is a timer, pink is focus and green is a break. Subjects bring their own color.
- **Close it safely.** A running timer picks up where it should be when you reopen the app.

## Dashboard

Name a session before you start it, and Tallow keeps track of the time you put in.

<p align="center">
  <img src="docs/images/dashboard-day.png" alt="The dashboard for one day: a month of pills, a timeline of study times, and sessions grouped by subject">
</p>

- **Plan a day.** Add sessions, sort them by subject, press play to time one and tick it off when it is done.
- **See when you studied.** The timeline shows each stretch of study, and pointing at one tells you what it was. Pauses and Pomodoro breaks are not counted.
- **See the month at a glance.** Each day is a pill that fills toward your daily goal.
- **Compare a week.** Week view lines up seven days, with your total and daily average.

Your history stays on your Mac, in `~/Library/Application Support/Tallow/study.json`.

<p align="center">
  <img src="docs/images/dashboard-week.png" alt="The dashboard for one week, with a timeline for each day">
</p>

## Install

You need macOS 14 or later, Xcode 16 or later, and Python 3 only if you want to
regenerate the sounds. There is no prebuilt download, so build it from source:

```bash
git clone https://github.com/tomtan2007/tallow.git
cd tallow
./build.sh
```

Then copy it to Applications and open it:

```bash
cp -R build/Tallow.app /Applications/
open /Applications/Tallow.app
```

Tallow has no Dock icon. Look for the small pill in the menu bar.

## Use

| To do this | Do this |
|---|---|
| Open the dashboard | Click the calendar button |
| Move between days or weeks | Click the arrows, or press Command-[ and Command-] |
| Rename a session | Click its name in the dashboard |
| Delete or re-sort a session | Right-click it in the dashboard |
| Start a typed time | Press Return |
| Pause or resume | Press Space, or click the round button |
| Nudge the bar by a minute | Focus it, then use the arrow keys |
| Switch to Pomodoro | Click **Pomodoro** while no timer is running |
| Show the floating countdown | Click the button beside the gear |
| Change presets, sounds, rounds or the daily goal | Click the gear |
| Quit | Click the gear, then **Quit Tallow** |

<p align="center">
  <img src="docs/images/settings.png" width="620" alt="Tallow's settings, with presets and Pomodoro lengths, next to the floating countdown">
</p>

## Development

Tallow is a Swift package with no third-party dependencies.

| Path | Contents |
|---|---|
| `Sources/TallowCore` | Timer engine, time parsing, Pomodoro rounds, study history and saved settings |
| `Sources/Tallow` | Menu bar item, panel, dashboard, floating countdown and sound |
| `Tests` | Unit tests for `TallowCore` |
| `Tools` | Scripts that draw the icon and synthesize the sounds |

Run the unit tests:

```bash
swift test
```

Render every screen to PNG files:

```bash
swift run Tallow --snapshots snapshots
```

`--self-check <folder>` drives a debug build with mouse and key events and prints
the result of each check. Its sound checks need the binary to be inside an app bundle.

The reasoning behind the design is in [docs/design.md](docs/design.md).

## License

Tallow is available under the [MIT License](LICENSE).
