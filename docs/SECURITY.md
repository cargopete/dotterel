# Security

A local, single-player game: the game code has no network calls, accounts or server. What needs
care is the player's save, the licences of what is committed, and what CI runs.

## Saves

- The save is `user://camp.ron` (F5 writes, F9 loads). Losing or corrupting it is the worst thing a
  change here can do to the player.
- **Godot on macOS ignores `XDG_DATA_HOME`.** The test scripts set it to keep `user://` inside the
  checkout, which protects nothing on the author's Mac.
- New tests pass their own path to `save_game` and `load_game`, and delete only files they made.
- `godot/tests/survival.gd` is the exception today: it presses F5 and so writes the real save. It
  runs from `tools/gate.sh`, which is Linux only. **Do not run it on the Mac.**
- Keep old saves loading (see the save rule in [DESIGN.md](DESIGN.md)).
- A save or data file is input: parse it into types and refuse what is wrong, without panicking.

## Assets

- Every visible asset is artist-made and CC0. Add a row to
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
