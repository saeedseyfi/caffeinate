# Caffeinate   (header: logo, one-liner "A macOS menu bar app that keeps your Mac awake for as long as you choose. Drag a dial, and it sleeps as usual when time is up.", macOS 13+ and v1.1.0 badges, commented-out demo GIF)

## Why Caffeinate?

- **One gesture.** Drag the ring to set a time, click the centre to turn it on or off. Return toggles it too.
- **Ends on its own.** Pick 5 minutes up to 8 hours, or the end of the ring for "until turned off". You get a heads-up 2 minutes before the end, with **+15 min** and **+1 hour** buttons right in the notification.
- **Nothing left running behind your back.** If the app quits or crashes, macOS lets your Mac sleep again on its own.
- **Shows who else is keeping your Mac awake.** Apps (Zoom, a video player), audio playback and stray `caffeinate` processes are listed in the panel. You can stop a `caffeinate` you started yourself from there.
- **Small and quiet.** Menu bar only, no Dock icon, no windows. The menu bar cup shows time left and breathes gently while on.

## Quick start

Requires macOS 13 or later and the Swift toolchain (Xcode or Command Line Tools).

```sh
git clone https://github.com/saeedseyfi/caffeinate.git && cd caffeinate
./build.sh --install
```

This runs the tests, builds a universal (Apple Silicon + Intel) app, moves it to `/Applications/Caffeinate.app` and launches it. Look for the cup in your menu bar.

The build is signed ad hoc. It runs on the Mac that built it; to share it with others, sign it with a Developer ID and notarize it.

## Usage

| To… | Do this |
| --- | --- |
| Keep awake for a set time | Drag the ring. It snaps to 5 min steps under 1 h, 15 min under 3 h, then 30 min. |
| Keep awake until you say so | Drag to the very end of the ring (∞). |
| Turn on with your last time | Click the centre of the dial, or press Return. |
| Turn off | Click the centre again. |
| Let the screen sleep but keep the Mac running | Choose **Screen can sleep**. The default is **Screen stays on**. |
| Add time near the end | Click **+15 min** or **+1 hour** on the "ends in 2 minutes" notification. |
| Start at login | **⋯** menu → **Open at Login**. |

The Mac itself always stays awake while Caffeinate is on: idle sleep is blocked, and full system sleep is blocked when on the power adapter. Screen on or off is the only choice.

Quitting ends the session. If the app crashes or is updated, the session picks up again on next launch.

## Configuration

Turn off the breathing menu bar animation (it is also off under Reduce Motion):

```sh
defaults write local.caffeinate.menubar disablePulse -bool YES
```

## Building from source

```sh
./build.sh            # run the tests and build build.noindex/Caffeinate.app
./build.sh --install  # same, then install into /Applications and launch
```

## Status

Version 1.1.0, a personal project. It does one job and is meant to stay small, so feature requests that add buttons or settings are likely to be declined. macOS 13+ on Apple Silicon and Intel.

## Contributing

Bug reports and small fixes are welcome. (TODO: link Issues / CONTRIBUTING.md)
Please run `./build.sh` before sending a change, so the tests pass.

## License

MIT. See [LICENSE](LICENSE).
