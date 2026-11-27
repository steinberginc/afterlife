<p align="center"><img src="Resources/AppIcon-1024.png" width="160" alt="Afterlife icon"></p>

<h1 align="center">Afterlife</h1>

<p align="center">A second life for pen displays your tablet vendor stopped supporting.<br>
Open-source macOS driver for the Wacom Cintiq 27QHD, with pressure, tilt, eraser and programmable pen buttons.</p>

---

Afterlife is a small menu-bar app that reads the pen directly over USB and turns it into native
macOS tablet events, so drawing apps get real pressure, tilt and eraser input again, with no
Wacom driver needed.

## Why I built this

My Cintiq 27QHD still has a perfectly good screen and pen. Then Wacom's macOS driver started
flagging it as *"no longer supported"*, and the last driver that did support it (6.4.10) no
longer works with the pen on current macOS. Wacom's suggestion was to buy a newer model.

Pen displays like this cost thousands of dollars and last for years. A vendor ending driver
support shouldn't be what turns working hardware into e-waste, so I wrote the driver myself.

## Why it's open source (MIT License)

Afterlife is released under the [MIT License](LICENSE), the most common permissive open-source
license for software:

- **Free for everyone:** anyone with an orphaned tablet can use it at no cost.
- **Nothing locked away:** the code is all here. It can't be discontinued the way the official
  driver was, because anyone can keep building and fixing it.
- **Open to contributions:** other owners can add support for their own models (see
  [Adding a tablet](#adding-a-tablet)), so it can grow past the one display I own.
- **Few strings attached:** you can use, modify and redistribute it, including in other
  projects, as long as the copyright notice stays with it. It comes with no warranty.

## Features

- **Pressure** from the pen's 2048 levels, shaped by an adjustable *tip feel* curve like Wacom's.
- **Tilt** for apps that use it.
- **Eraser**: flip the pen and Photoshop and other tablet-aware apps switch to erasing.
- **Programmable side buttons and eraser**: click, right/middle click, double click, back/forward,
  pan/scroll, any keyboard shortcut, or held modifier keys.
- **Click threshold** so hovering never clicks by accident.
- **Display mapping**: finds the pen display automatically, or map to any screen.
- **Test area** that shows exactly what apps receive (pressure, tilt, tool) next to what the
  tablet sends, so you can see where a problem is.
- Runs from the menu bar and starts at login.

## Supported tablets

| Tablet | Pen | Eraser | Side buttons | Touch | ExpressKey Remote |
|---|---|---|---|---|---|
| Cintiq 27QHD / 27QHD Touch (DTK-2700, DTH-2700) | ✓ | ✓ | ✓ | – | – |

Many Wacom tablets of the same era use the same report format, so adding one is usually a
single table entry. See [Adding a tablet](#adding-a-tablet).

Requires macOS 13 or later on Apple silicon.

## Install

Build from source (Xcode or the Xcode Command Line Tools required):

```bash
git clone https://github.com/steinberginc/afterlife.git
cd afterlife
scripts/build.sh --install
```

This builds `Afterlife.app`, copies it to `~/Applications` and launches it. On first launch,
allow both permissions when asked (also listed under **Status** in the app):

- **Input Monitoring**: lets Afterlife read the pen.
- **Accessibility**: lets Afterlife move the pointer, click and send shortcuts.

If macOS asks to *Quit & Reopen* after you switch one on, choose it.

> **Tip for developers:** run `scripts/create-signing-cert.sh` once. It creates a local
> self-signed code-signing identity so macOS keeps Afterlife's permissions across rebuilds.
> Without it, builds are ad-hoc signed and you re-allow both permissions after each build.

### Photoshop tips

- Pressure needs a brush that uses it: turn on **Always use pressure for size** (the pen-and-circle
  icon at the right of the Brush options bar), or pressure for opacity, or pick a *Pressure* brush.
- Flipping the pen switches Photoshop to erasing. On a locked **Background** layer Photoshop's eraser
  paints the background color instead of erasing; use a normal layer. The Eraser tool has its own
  pressure toggles.

### Coexisting with Wacom's driver

Afterlife only handles the pen. If Wacom's driver is installed it can stay installed (on some
systems it still provides touch), but Afterlife does not need it.

## How it works

1. Afterlife opens the tablet's pen interface with IOKit HID and sends the feature report that
   switches it from generic-mouse mode into Wacom report mode.
2. It decodes the reports: tool-in-range (pen or eraser), position, pressure, tilt and buttons
   (`Sources/AfterlifeCore/WacomReportParser.swift`, unit-tested).
3. It posts macOS tablet events through Quartz: a tablet-proximity event with a capability mask
   and device ID, then mouse events carrying the tablet-point subtype, pressure and tilt. That is
   what AppKit apps and Adobe's tablet code look for.

### Diagnostics

These simulate the pen by feeding tablet-format reports through the real driver path, so no one
needs to be at the tablet. Launch them as a separate instance with `open -n`:

```bash
open -n ~/Applications/Afterlife.app --args --selftest            # pen + eraser strokes into its own window
open -g -n ~/Applications/Afterlife.app --args --stroke 600 500 pen # pressure-ramp stroke at a screen point
open -g -n ~/Applications/Afterlife.app --args --tap 1031 305       # a realistic pen tap at a screen point
```

`--selftest` writes what AppKit received (pressure, tilt, tool type) to
`~/Library/Logs/Afterlife/selftest.json`. `--stroke` and `--tap` act on whatever is at that point, in
global top-left coordinates, and refuse points outside the display the pen is mapped to. Driver
events (tool in range, proximity) are logged under the subsystem `com.steinberginc.afterlife`:

```bash
/usr/bin/log show --last 5m --predicate 'subsystem == "com.steinberginc.afterlife"'
```

## Adding a tablet

1. Find the pen interface's USB vendor and product ID (System Information → USB).
2. Edit `tools/probe.swift` to match that ID, run `swiftc tools/probe.swift -o probe && ./probe 30 --init`,
   and use the pen. If it prints `PEN x=… pressure=…` lines that track the pen, the format matches.
3. Add a `TabletModel` entry in `Sources/AfterlifeCore/TabletModel.swift` with the coordinate and
   pressure ranges ([OpenTabletDriver's configurations](https://github.com/OpenTabletDriver/OpenTabletDriver/tree/0.6.x/OpenTabletDriver.Configurations/Configurations/Wacom)
   list them for most Wacom models).
4. Open a pull request, ideally with a captured report for the tests.

## Development

```bash
swift test                    # parser, pressure curve and settings tests
scripts/build.sh              # build/Afterlife.app
scripts/build.sh --install    # build, install to ~/Applications and relaunch
```

## Roadmap

- ExpressKey Remote (EKR-100)
- Touch for the 27QHD Touch
- More Wacom models (Cintiq 22HD, 24HD, 13HD; Intuos Pro)
- Per-app button settings
- Finer pressure steps in apps (AppKit currently delivers pressure in 1/255 increments)
- Pen-to-screen calibration
- Signed, notarized release builds

## Credits

The report formats were worked out by the Linux `wacom` kernel driver and
[OpenTabletDriver](https://github.com/OpenTabletDriver/OpenTabletDriver) developers; Afterlife's
macOS tablet-event recipe follows OpenTabletDriver's macOS backend.

## License

MIT. Afterlife is an independent project and is not affiliated with or endorsed by Wacom.
"Wacom" and "Cintiq" are trademarks of Wacom Co., Ltd., used here only to name the hardware
Afterlife works with.
