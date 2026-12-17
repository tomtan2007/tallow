<p align="center">
  <img src="docs/images/icon.png" width="112" alt="Tallow app icon: a black pill outline, two thirds filled with pale blue">
</p>

<h1 align="center">Tallow</h1>

<p align="center">A quiet, minimal timer for the macOS menu bar.</p>

<p align="center">
  <img src="docs/images/panels.png" alt="Three Tallow panels: a 45-minute timer in blue, a focus round in pink and a short break in green">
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
- **Read it by color.** Blue is a timer, pink is focus and green is a break.
- **Close it safely.** A running timer picks up where it should be when you reopen the app.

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
| Start a typed time | Press Return |
| Pause or resume | Press Space, or click the round button |
| Nudge the bar by a minute | Focus it, then use the arrow keys |
| Switch to Pomodoro | Click **Pomodoro** while no timer is running |
| Show the floating countdown | Click the button beside the gear |
| Change presets, sounds or rounds | Click the gear |
| Quit | Click the gear, then **Quit Tallow** |

<p align="center">
  <img src="docs/images/settings.png" width="620" alt="Tallow's settings, with presets and Pomodoro lengths, next to the floating countdown">
</p>

## Development

Tallow is a Swift package with no third-party dependencies.

| Path | Contents |
|---|---|
| `Sources/TallowCore` | Timer engine, time parsing, Pomodoro rounds and saved settings |
| `Sources/Tallow` | Menu bar item, panel, floating countdown and sound |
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
