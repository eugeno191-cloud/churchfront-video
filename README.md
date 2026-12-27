# Cue Live

A simple ATEM control surface for church booths, with PTZ camera control and live
camera previews. Native macOS 14+, SwiftUI.

Cue Live is a modified version of [Churchfront Video](https://github.com/Churchfront/churchfront-video),
Copyright 2026 Churchfront LLC, under the Apache License 2.0. It isn't affiliated with, supported
by or endorsed by Churchfront LLC. What's different here: the name and icon, Stream Deck support,
the audio mixer, bumper videos (in FreeShow or on a second screen), the Preaching button and pictures on saved shots.

- `Sources/CueATEM`: the shared engine. `ATEM.swift` speaks the ATEM network
  protocol (UDP 9910) with two-way state; `PTZ.swift` drives Canon cameras over
  Canon's HTTP control and VISCA cameras (VISCA over IP UDP 52381, or VISCA over
  TCP 5678); `CameraLogin.swift` keeps the cameras' admin login in the Keychain.
  Meant to be used by Churchfront Screens (slide actions) and Churchfront Cues too.
- `Sources/NDIBridge`: copied from Churchfront Screens; loads the NDI runtime at run time.
- `Sources/CueVideo`: the app.
  - One window with two views, switched in the top bar or the View menu:
    - **Operator** (⌘1, where it always opens), for the booth volunteer: Next and
      Live monitors, the source row, then exposure, saved shots, the joystick and
      Fade / Cut / Black / key buttons. Camera controls always act on the camera on Next.
    - **Engineer** (⌘2), for whoever sets the system up, with a page each for Stage
      scan (⇧⌘S), Routing (⇧⌘R), the Full switcher (⇧⌘K: keys, DSKs, styles, T-bar,
      macros, aux), Setup (⌘,: switcher, source row, key buttons, cameras and their
      shots, the camera admin login) and Status (a log of every command sent). A strip
      across the top shows what's Live and Next. Space, Return, the number keys and
      the arrows do nothing here.
  - Menu bar: **View** (Operator, Engineer), **Switcher** (Cut, Fade, Fade to Black,
    key buttons), **Camera** (Track ⌘T, Stop All Tracking ⌘., Follow by Name, Focus
    ⇧⌘F) and **Engineer** (its pages). Switcher and Camera only act from the Operator view.
- `Sources/CueVideoMCP`: the MCP server Claude uses (see below).

Build: `./build.sh` (or `./build.sh debug`) makes `Cue Live.app`. Inside it, the
executable is still `CueVideo`, and the Swift package, targets and the setup folder keep their
CueVideo names, so a setup made in Churchfront Video carries over. `./build.sh share` makes a zip
for other people, for Intel and Apple silicon Macs. `MACOS12=1 ./build.sh share` makes one that also
opens on macOS 12 and 13, for Macs that can't go newer, such as the 2014 Mac mini. There, tracking
goes by position alone and Follow by name isn't offered, and NDI pictures need an older NDI Tools
(the current one needs macOS 13).

## Setup file

Everything set up in the app is saved as plain JSON in
`~/Library/Application Support/CueVideo/config.json`: the switcher address, the
M/E volunteers run, the source row, key buttons, cameras and each camera's saved
shots. The app picks up edits to the file within a second, so a person or Claude
can set Cue Live up by editing it. The camera admin login is never in this file.

## Bumper videos

The Stream videos buttons play a video, fade the switcher to it, and fade back at the end. In
Setup > Key buttons, choose what plays them:

- **FreeShow**, over its API, on the FreeShow computer.
- **Second screen on this Mac**, with no FreeShow: a display output plugged into a switcher input
  (extended, not mirrored, 1080p for choice). Cue Live keeps that screen black and plays MP4 and
  MOV files on it. Turn the input's sound on in the switcher. "Video sound only" doesn't
  work on switchers with Fairlight audio, such as the ATEM Mini.

What each bumper did is in `~/Library/Logs/CueVideo/bumpers.log`.

## Stream Deck

Plug an Elgato Stream Deck into the Mac and its keys appear by themselves: sources (they go to
Next), Fade, Cut, Black, the key buttons, Preaching and the bumpers, red for Live and green for
Next. No Elgato software is needed, and it has to be closed, because only one app can use a
Stream Deck. In Setup > Stream Deck, click a key to change what it does. It can also recall the
camera on Next's saved shots, mute an audio input or run a macro.

Works with the Stream Deck (15 keys), Mini, XL, Neo and + (its keys, not its dials). Stream and
Record aren't offered, because the app asks before stopping them.

## Updates

Cue Live asks GitHub for the newest version when it opens and every six hours, and shows
**Update ready** in the top bar when there's one. It never installs anything by itself. Cue Live >
Check for Updates asks right away. To publish one: raise the version in `build.sh`, run
`./build.sh share`, upload the zip to the `cue-live` release in cueline-downloads, and only then
change the release's name to the new version (the app reads the version from that name). Macs on
macOS 12 and 13 look at the `cue-live-macos12` release instead, and its `Cue-Live-mac-macOS12.zip`.

## Claude (MCP)

`Cue Live.app/Contents/MacOS/cuevideo-mcp` is an MCP server with a tool for every
action in the app (status, Next/Live/Cut/Fade/Black, keys, record and stream,
camera moves, exposure, shots and presets, the full switcher, setup). It passes
calls to the running app over 127.0.0.1:9911, using the key in
`~/Library/Application Support/CueVideo/control-token`. Calling a tool opens
Cue Live if it isn't running; listing the tools (which every Claude session does
when it starts) does not. `.mcp.json` registers it for Claude Code sessions in this folder.

**Connecting Claude on a church's Mac:** Setup > AI assistant > **Connect Claude** adds a
`cue-live` entry to the Claude desktop app's `claude_desktop_config.json` (everything
else in that file is kept, and a copy of it is saved first). After Claude restarts, asking it
to "help me set up Cue Live" works: `find_devices` finds the ATEM (UDP 9910 hello to
the local /24), Canon cameras (their HTTP page) and anything on Bonjour (NDI sources,
Blackmagic devices, web pages), and `update_config` saves what the person confirms.
ChatGPT's desktop app can't use local MCP servers, so this is Claude only for now.
Camera tools refuse a camera that's on Live unless the call says `allow_live: true`.

## Safeguards

- **A camera is never left moving.** If Next is cut to Live while the joystick or an arrow key is held, the camera that was moving is stopped. Quitting Cue Live stops every camera it is moving, tracking included. Arrow keys let go when another window or app comes to the front. A stop that is waiting for a Canon camera is kept and re-sent if the request before it fails.
- **Keys only work in the main window.** Space, Return, the number keys and the arrows do nothing in Setup, Video Routing, the Full Switcher, or while a dialog or popover is open.
- **The setup file is protected.** Every setup that loads or saves cleanly is copied to `config.last-good.json`. If `config.json` has a mistake when Cue Live opens, it runs on that copy and says so on the main screen. Before Cue Live saves over a file it couldn't read, it keeps that file as `config.unreadable-<date>.json`.
- **Claude's tools don't guess.** `set_recording` and `set_streaming` need a clear `on: true` or `on: false`. A part of a name is accepted only when it fits exactly one source, screen or routing button.

`swift test` runs the camera code against pretend cameras on this Mac and checks the stops go out.

## Camera speed, exposure and color matching

- **Manual speed:** a tortoise-to-hare dial under the joystick (0.25× to 2×) sets how fast the joystick, zoom and arrow keys move every camera (config `ptzSpeed`).
- **Tracking speed:** auto tracking works in real angles. It reads each camera's angle of view and position about four times a second. It drives the camera at the person's own speed plus a correction toward the framing mark, and speeds up sharply near the frame edge. It also learns how fast the camera really turns for the speed it was asked for, so zoomed-in shots, or camera modes that slow panning at tele, still keep up.
- **White balance:** a row under gain, shutter and iris. Cooler and warmer step the color temperature, and the middle picks auto, daylight, tungsten, 3200, 4300 or 5600 K, or matches another camera. Exposure shots save white balance too.
- **For Claude:**
  - `set_exposure` takes `white_balance`.
  - `match_exposure` copies gain, shutter, iris and white balance from one camera to the others, snapped to each model's values.
  - `camera_snapshots` returns a picture from each camera with color measurements (average RGB, red÷green and blue÷green cast, brightness, clipping), so cameras can be compared and matched.

## Video routing

**Engineer → Routing** (⇧⌘R) shows how pictures reach the screens:

- **Mixes:** what each M/E is for (M/E 1 the live stream, M/E 2 the side screens), what's on it, and quick buttons to switch the mix the volunteer doesn't run.
- **Screens and outputs:** every aux output, as picture → aux → the screen it feeds and how it's wired. Pick a new picture from the menu and it changes right away. Linked auxes (such as a pair of lobby TVs) switch together. Outputs that feed encoders, recorders or the patch bay can be hidden from volunteers.
- **Volunteer routing buttons:** route the screens the way you want, then save that as a button. The buttons sit in the bottom right of the main window, work like macros (one press can change several screens), and light up while the screens match them. Below them, a short summary says what each volunteer-facing screen is showing.

In the config file, this is `mixNames`, `screens` and `routes`. Claude can use `get_routing`, `route_screen` and `run_route_button`. `route_screen` refuses hidden outputs, such as the stream encoder, unless the call says `allow_hidden: true`.

## Graphics and lower thirds previews (NDI)

Tiles and the Next and Live monitors can show any NDI source, typically a Churchfront Screens screen with an NDI output added. In Setup, under Volunteer source row, pick the NDI picture for a non-camera source such as Graphics. Under Key buttons, pick an NDI source with alpha (such as Churchfront Screens' lower thirds sent with alpha). It is laid over the Next and Live pictures when the key is on them: on Live when it's on air, and on Next when it will be on air after the next Cut or Fade (a tied DSK or a key selected in the next transition).

Previews use NDI's low-bandwidth preview stream, so they cost little network or processor time. They need the NDI runtime on this Mac. Without it, **Get NDI** shows in the top bar and downloads NDI's installer for this version of macOS (macOS 12 needs an older one, 6.1.1). In the config file, it's the `ndi` field on a source or key, with the exact name from Setup or Claude's `list_ndi_sources`. The preview shows what Churchfront Screens is drawing, not the switcher's actual output.

## Auto tracking

**Track** (under the joystick) makes the Canon camera on Next follow the person nearest the middle of its shot. Click a person on the Next picture to follow them instead. Cue Live finds people and their body landmarks (eyes, shoulders, hips, ankles) in the camera's preview picture with Apple's Vision framework. It works out whether the shot is **shoulders up**, **waist up** or **full length**, and frames it the way a broadcast operator would:

- Eyes near the upper third line, with headroom to suit the shot size.
- Frame edges between joints: mid-chest, just below the waist, or a little room under the feet.
- Lead room on the side the person faces or walks toward.
- A dead zone, so the camera doesn't chase small moves, with eased starts and stops.
- Slow zooms that hold the shot size as the person comes nearer or moves away.

The Close / Waist / Full buttons under Track reframe the shot. Zooming by hand keeps tracking going and holds the new size. Moving the joystick, recalling a shot or preset, or clicking the badge on a monitor stops tracking. The person being followed is outlined on every picture of that camera, and tracking carries on when the camera goes Live.

The preview runs slightly behind real time, so tracking suits someone walking the stage, not running. Follow speed (0.5 to 2), tilt on/off and zoom-to-hold-size are in Setup and the config file (`trackSpeed`, `trackTilt`, `trackZoom`). The framing numbers live in `ShotSize` in `Tracker.swift`. Claude can use `start_tracking`, `set_tracking_shot` and `stop_tracking`.

### The camera's own tracking

A camera with tracking built in can do the following itself. In Setup, under Cameras, change **Cue Live tracks** to the camera's make. Track then turns the camera's tracking on and off over VISCA, and this Mac doesn't analyze the picture. Any other camera can stay on Cue Live's tracking, which only needs the camera's picture (a Canon's own, or NDI) and control.

| Choice in Setup | `make` | Commands from |
|---|---|---|
| FoMaKo | `fomako` | K20NS/K30NS manual, section 5.2; the K20UH and others share it |
| FoMaKo 4K (tracking modes) | `fomakoModes` | The 4K 12X/20X manual that lists Stage and Intelligent Framing modes |
| PTZOptics | `ptzOptics` | PTZOptics G3 VISCA commands; Zowietek's 4K cameras share it |
| Sony SRG-A | `sony` | SRG-A40/A12 command list (PTZ Auto Framing) |
| BirdDog X4, X5 | `birdDog` | BirdDog's VISCA over IP pages |
| Other camera | `other` | You type the on and off commands from the camera's manual |

In the config file it's `"ownTracking": { "make": "fomako" }` on the camera, or `{ "make": "other", "on": "81 0A 11 54 02 FF", "off": "81 0A 11 54 03 FF" }`. The makes don't share a standard: the two FoMaKo choices use the same bytes to mean opposite things, so match the manual and try it before a service.

- The camera picks who to follow and how to frame them. Follow by name and Cue Live's own Close / Waist / Full, speed and headroom don't apply. What it does after losing someone is set on the camera's own web page.
- The camera ignores pan and tilt while it tracks, so the joystick, a shot, a preset or Home turns its tracking off first and the move follows 0.3 seconds later.
- **FoMaKo cameras with an AI Tracking web page** (checked against a K30NS) also show that page's settings under Track: Body, Speed, Head space, and behind **More tracking settings** Sensitivity, Placement, Auto zoom and Auto tilt. They're the camera's own settings, so they stay as set and show on its web page too. Click a person on the Next picture (their head works best) to have the camera follow them, which uses the page's Click Track; **Track** leaves the choice to the camera. Cue Live reads the camera about once a second, so the Track button and the badge say what the camera is really doing, even when its tracking was turned on with the remote.
- Any other camera can't say whether it's tracking, so Cue Live shows what it last asked for. If tracking was turned on with the remote or the web page, **Stop All Tracking** (⌘.) turns it off.

### Tracking settings on a shot

Right-click a shot or a preset in the shot grid and choose **Tracking settings…** to give it its own:

- **Start tracking when the camera gets there:** one press on the shot moves the camera, waits for it to hold still, then starts tracking. This works with Cue Live's tracking and with a camera's own. Moving the joystick or choosing another shot on the way cancels it.
- **Framing, headroom and speed:** used while the camera is on that shot. Anything not set follows the shared settings. These only apply to Cue Live's tracking; a camera using its own frames people itself.

A walking figure marks tiles with settings of their own: solid when the shot starts tracking, faint when it doesn't. The speed and headroom steppers under Track change the shot's values until tracking stops, without saving them. In the config file it's `"tracking": { "start": true, "size": "waist", "headroom": 1, "speed": 0.75 }` on a shot, and `presetTracking` (by preset number) on the camera. Claude can use `set_shot_tracking`.

### Telling people apart

Tracking keeps to one person by what they look like (clothes, build and colouring, worked out on this Mac with Apple's Vision framework), as well as by where they were. When two people cross it stays with the one it was following. After losing sight it waits for that person and does not pick up whoever is nearest; the badge says "Lost them, looking" until they're back, and clicking a person on the picture follows them instead. It is not face recognition and stores nothing between runs. People dressed alike are harder to tell apart: then it carries on by position while they're in sight.

## Stage scan

**Engineer → Stage scan** (⇧⌘S), for before a service with everyone in place (rehearsal or soundcheck):

1. Each Canon camera that isn't on Live, tracking or held by another controller goes to a wide shot, and comes back afterwards. The wide shot is that camera's shot named **Stage** or **Wide** if it has one (worth making: frame the stage as tightly as covers everyone, so people are bigger in the picture). Otherwise it's where the camera points now, zoomed all the way out.
2. Cue Live finds the people in each wide shot and works out the shot that frames each one from that camera (waist up by default), from the camera's own angles and angle of view.
3. It shows a small picture of each person per camera. A letter marks its guess at the same person on another camera. Type a name or role under one and the others with that letter fill in; fix any it got wrong.
4. **Save shots and names** adds a shot per labelled person to each camera's row in the shot grid (replacing the last scan's; shots made by hand are kept, and marked `"auto": true` in the config file), and remembers each person's look. Under Track, **Follow by name** then follows that person wherever they are in the shot. Names last until Cue Live quits.

The shots are for where people stood during the scan. Claude can use `scan_stage`, `label_stage_scan` and `start_tracking` with `person`.

## Canon cameras take one controller at a time

Only one session controls a Canon camera at a time. If another controller (another
copy of Cue Live or Churchfront Cues, a Companion Canon connection, an RC-IP100) keeps
claiming the same cameras, the two trade control and the joystick seems broken.
Cue Live shows "waiting for control" when this happens; close the other one.

## Testing without hardware

`python3 Tools/fake_atem.py 9910 --cams` starts a pretend ATEM and three pretend
VISCA cameras, then
`CUEVIDEO_HOST=127.0.0.1 CUEVIDEO_FAKECAMS=127.0.0.1 CUEVIDEO_SELFTEST=1 CUEVIDEO_SNAPSHOT=<folder> "./Cue Live.app/Contents/MacOS/CueVideo"`
runs every command, prints the state after each, and writes screenshots. Self-tests
never write to the setup file. Never run the self-test against a switcher that is
live on a service.

Keys: 1 to 0 put that source-row tile on Next, Shift plus a number cuts it to Live,
Space cuts, Return fades, arrows move the camera on Next.

## License

Apache License 2.0 (see `LICENSE` and `NOTICE`). The bundled Figtree font is under the SIL Open Font License 1.1 (`Resources/OFL.txt`). The Churchfront name and logo are trademarks of Churchfront LLC and aren't covered by the license. Test with your own gear before using it in a service; it's provided as is.
