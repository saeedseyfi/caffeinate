# Caffeinate

A macOS menu bar app that keeps the Mac awake for a chosen time. One job, done well. Resist adding features.

## Layout
- `Sources/CaffeinateCore` — pure logic (duration parsing, formatting, reading other apps' power assertions). Unit-tested.
- `Sources/Caffeinate` — the app. Holds IOKit power assertions directly (no `caffeinate` subprocess).
  The menu bar item + panel are our own `NSStatusItem` + borderless `FloatingPanel` (StatusController.swift), not `MenuBarExtra`: MenuBarExtra's window doesn't shrink with its content and goes see-through on macOS 27 glass.
- Never run `.build/debug/Caffeinate` directly or ad-hoc helper binaries: endpoint security (CrowdStrike) kills unsigned binaries that inspect processes. Run the signed bundle from `build.sh`.
- After building, run `Tools/relaunch.sh`: installs into /Applications and restarts, keeping the user's session. The user only sees fixes once this has run. Builds go to `build.noindex/`; relaunch.sh *moves* the bundle into /Applications so only one Caffeinate.app exists on disk (Spotlight lists any second copy it has ever seen).
- `./build.sh` runs tests and builds `build.noindex/Caffeinate.app`. `--install` puts it in /Applications.
- `Tools/selftest.sh --snapshot [dir]` renders the panel in each state (light/dark) to PNGs. Look at these after any UI change.
- **Verify before handing back:** `Tools/selftest.sh [dir]` (background, never steals focus, and unregisters the dev copy from Launch Services afterwards — never `open` the build.noindex copy directly, or Spotlight lists a second Caffeinate) opens the real panel through the click path in every state (incl. growing/shrinking while open) and checks window size == content size, top pinned under the menu item, on screen. Writes `report.txt` (must say `RESULT: PASS`) and a PNG of the actual window per state — look at them. Test runs use a separate defaults suite, so they never touch the user's session.

## Design rules
Tokens live in `Theme` in `Panel.swift`. Use them; don't add new values.
- Spacing: 4 / 8 / 12 / 16 / 20 only.
- Type: three sizes — hero 40 light, body 13, small 11. Hierarchy comes from weight and colour.
- Colour: one accent (coffee orange) meaning "awake / selected / action". Everything else uses system hierarchical styles (`.secondary`, `.tertiary`, `.quaternary`), not hand-picked opacities.
- The dial is the hero: drag the ring to set the time (square-root scale, snaps 5/15/30 min, end of ring = until turned off), click the centre to turn on/off. Don't add buttons that duplicate it.
- One control style (`Pill`), one radius scale (card 16, controls 8), at most two boxes deep.
- Fixed heights for things that come and go, so the panel never jumps under the cursor.
- Icon-only buttons still get a text label (`Label` + `.labelStyle(.iconOnly)`).

## Brand
- One mark everywhere: a front-facing cup whose coffee level is time left (`Glyph.swift`). The app icon (`Tools/make_icon.swift`, variant `mug`) is the same drawing on the same 18-unit grid. No circles/dots (reads as a "record" button).
- Palette: accent `#C75C00` (= `Theme.accent`, 0.78/0.36/0.0; white text on it passes 4.5:1), espresso `#4A2C1A`→`#2A170C`, cream `#FFF3E4`. Icon and app use these exact values.
- The menu bar item breathes while on (Core Animation opacity, capped at ~12 fps; app 0% CPU, WindowServer within noise). Off under Reduce Motion or `defaults write local.caffeinate.menubar disablePulse -bool YES`.

## Voice
Calm, brief, plain. Says what will happen, not how it works.
- Short labels: "Keep Mac awake", "Until 21:40", "Your Mac sleeps as usual".
- No jargon in the UI (no flag names, PIDs only in tooltips).
- Errors say what happened and what to do, without drama.

Word list: **Keep awake** (not caffeinate/prevent sleep) · **Turn off** (not stop/disable) for the main switch · **Stop** only for ending another process · **Screen stays on / Screen can sleep** — the only mode choice. The Mac itself always stays awake (idle + system sleep assertions); don't reintroduce per-assertion switches.
