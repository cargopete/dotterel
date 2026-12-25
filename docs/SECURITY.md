# Security

A local game: the game code has no network calls, accounts or server. What needs
care is the player's save, the licences of what is committed, and what CI runs.

## Saves

- The save is `user://camp.ron` (F5 writes, F9 loads). On macOS that is
  `~/Library/Application Support/Godot/app_userdata/Dotterel/camp.ron`. Losing or corrupting it is
  the worst thing a change here can do to the player.
- Since #50 (`552ab81`), saving keeps the file it replaces as `camp.ron.bak`, or as
  `camp.ron.kept-N` if this build could not write it back unchanged. Older builds keep no copy.
- **Godot on macOS ignores `XDG_DATA_HOME`** (read in Godot 4.7.2's `os_macos.mm`, not tried on a
  Mac). The test scripts set it to keep `user://` inside the checkout, which protects nothing there.
- Tests set `save_path` on the main scene to their own file before adding it to the tree, so that
  F5, F9 and `save_game()` stay off `camp.ron`, and delete only files they made.
- **On a checkout without `552ab81`, `tools/gate.sh` and `godot/tests/survival.gd` overwrite the
  real save. Run neither on the Mac.** `gate.sh` is meant for Linux, but on a Mac with a `timeout`
  command it reaches `survival.gd` before it fails at the Xvfb steps (inferred from the script).
  On 2026-12-24 this covered the branches of PRs #52 and #53. To check a checkout:

  ```sh
  git merge-base --is-ancestor 552ab81 HEAD && echo safe || echo "do not run the gate"
  ```

- Some older unpushed branches, and bundles made from them, delete the real save through
  `tools/check.sh` or `gate.sh` (their `tests/saves.gd` and `desktop.gd`), `tests/soak.gd`,
  `soak_stage2.gd` or `test_replay_gorge_fall.sh`. Back up the folder above before running anything
  from an old branch or bundle on the Mac.
- Keep old saves loading (see the save rule in [DESIGN.md](DESIGN.md)).
- A save or data file is input: parse it into types and refuse what is wrong, without panicking.

## Assets

- Every committed asset file is artist-made and CC0 (gray-box shapes built in code are fine while a
  mechanic is unproven). For each new one, add a row to
  [CREDITS.md](../godot/assets/CREDITS.md) with author, licence and source URL, after checking the
  licence on the source page. Commit only the pieces the game uses.
- A downloaded pack is untrusted: unpack it into its own empty directory and run nothing from it.

## Private material

The repository is private. `design/avalon-world.md` quotes a private literature repository, so do
not copy it, or the quotes, anywhere public.

## Dependencies and CI

- Rust dependencies come through cargo; `Cargo.lock` is committed. Add one only when the standard
  library or an existing crate will not do, and say why in the PR.
- `.github/workflows/gate.yml` has `contents: read` only. Keep it that way, and add no secrets.
- CI downloads a pinned Godot release from GitHub; it does not verify a checksum.
