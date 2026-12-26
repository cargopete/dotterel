# Couch co-op on the Mac

Two players, one Mac, one TV, two DualSense controllers. The split screen is for two; solo play is
unchanged.

None of this has been tried on a real Mac, TV or DualSense yet. It was built and tested on Linux
with stand-in controllers.

## Once: what the Mac needs

- Godot 4.7.x (standard build), on `PATH` or in `/Applications`.
- Rust from rustup (edition 2024).
- The Xcode command line tools: `xcode-select --install`.

## Pair the controllers

For each DualSense, with the other one off:

1. Hold **Create + PS** until the light bar flashes.
2. Connect it in System Settings > Bluetooth.

A USB-C cable works too, with no pairing. Turn on or plug in player 1's controller first: player 1
gets the first one the game sees. Do not press PS while playing, as macOS may act on it.

## TV picture and sound

- **Picture:** connect the TV by HDMI. In System Settings > Displays, either mirror the Mac or use
  the TV as a second screen. With a second screen, start with `COUCH_SCREEN=1 tools/couch.sh` if the
  game opens on the laptop. Turn on the TV's game mode if it has one.
- **Sound:** in System Settings > Sound > Output, pick the TV. The game plays to whatever is picked
  there. AirPlay delays picture and sound, so prefer the cable.

## Start

In the game's folder:

```sh
tools/couch.sh
```

or double-click `tools/Dotterel Couch.command` in Finder. The script copies the save aside, builds
what is checked out (it does not pull), and starts full screen with `--couch`: no mouse pointer,
PlayStation button names from the start, and "Player 2: press Options to join" under the clock.
The first build takes a few minutes.

The build stays in `target/debug`, optimised, because that is the library `godot --path` loads. A
`--release` build would not be used.

## Join and leave

- Player 1 just plays.
- Player 2 presses **Options** on the second controller. The screen splits and each half has its own
  status, panels and messages.
- With two players, press and release **Options** for the shared pause menu: resume, save, load,
  side by side or top and bottom, leave co-op, quit.
- To rejoin after leaving, press Options again. Player 2's character is kept in the save.
- If a controller drops, the game pauses and asks for it back.

| Do | Buttons |
|---|---|
| Move, look | left stick, right stick |
| Sprint | L3 or R2 |
| Jump, dodge, swing, guard | Cross, Circle, Square, hold L1 |
| Talk, take, use | Triangle |
| Give to your partner (within 3 m) | backpack, D-pad to Give, Cross |
| Revive your downed partner | hold Triangle beside them, 3 s |
| Answer a rest question | Cross rests, Circle says not now |
| Backpack, journal | D-pad up or touchpad, D-pad down |
| Eat, drink | D-pad left, D-pad right |
| Fire, rest, pack down or up | R1+Square, R1+Circle, R1+Triangle |
| In a panel | D-pad moves, Cross picks, Circle closes |
| Save, load (player 1) | Options+Square, Options+Triangle |

If both controllers drop, the game waits for both to be claimed: player 1 presses L1 and player 2
presses R1, whichever pad comes back first. No other button claims a pad or leaves the pause menu.

## Save backup and restore

There is one save folder for every build of the game:
`~/Library/Application Support/Godot/app_userdata/Dotterel`. A newer build can write a save that an
older one cannot read.

`tools/couch.sh` copies the whole folder to `~/DotterelSaves/<date-time>-XXXX/` before every start
and prints where. **Keep the first copy.** To take one by hand, with the game closed:

```sh
cp -Rp "$HOME/Library/Application Support/Godot/app_userdata/Dotterel" ~/DotterelSaves/by-hand-$(date +%Y%m%d-%H%M%S)
```

(`mkdir -p ~/DotterelSaves` first if the script has never made a copy.)

To restore, close the game, list the copies with `ls ~/DotterelSaves`, and put the folder name in
place of `FOLDER`. The present save folder is moved aside, not deleted:

```sh
saves="$HOME/Library/Application Support/Godot/app_userdata/Dotterel"
test -d ~/DotterelSaves/FOLDER &&
    mv "$saves" ~/DotterelSaves/replaced-$(date +%Y%m%d-%H%M%S) &&
    cp -Rp ~/DotterelSaves/FOLDER "$saves"
```

## If it stutters

The frame rate on the Mac has not been measured. The game is capped at 60; see what it does with two
players:

```sh
tools/couch.sh --print-fps
```

If it falls short, two settings make the split cheaper. Both are off unless given, go after `--`, and
leave a lone player's screen as it was.

| Option | Does |
|---|---|
| `--half-scale=0.75` | draws both halves' 3D at three quarters of the size (0.5 to 1) |
| `--half-scale=1,0.75` | player 1's half in full, player 2's smaller |
| `--half-shadows=low` | one sun shadow split, up to 35 m |
| `--half-shadows=off` | no sun shadows |

```sh
tools/couch.sh --print-fps -- --half-shadows=low
```

The shadow setting is the same for both halves, because there is one sun. Status text and panels
are not scaled down.

Each half's 3D is already drawn small and stretched: about 800x900 side by side, whatever the TV's
resolution (measured on Linux). So a 4K TV should not cost more than a 1080p one, and a scale below
1 soon looks soft. Try the shadows first.
