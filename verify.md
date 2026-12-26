# Verify

Run this end to end, in order, from the repository root, before opening or updating a pull
request. **A skipped step is not a pass.** If a step cannot run, say which and why in the PR.
If any step fails, fix the cause and start again from step 1. Never delete, skip or loosen a test
to get through.

## 0. Prerequisites (Linux)

```sh
godot --version                  # 4.7.x
cargo --version
command -v xvfb-run && command -v identify   # two paths
df -h /tmp .                     # not full
```

Expected: exit 0 from each. A missing tool is a blocker to report, not a reason to skip the gate.

## 1. Format and lint

```sh
cargo fmt --all --check
cargo clippy --workspace --all-targets -- -D warnings
```

Expected: exit 0; `fmt` prints nothing. On failure run `cargo fmt --all`, or fix the warning.

## 2. Targeted check for what you changed

Quick feedback. Step 3 is still required.

| Changed | Run | Expected |
|---|---|---|
| `rust/sim` | `cargo test -p sim` | exit 0, every `test result: ok` |
| bridge, scripts, scenes, data | `tools/check.sh`, then `tools/playthrough.sh` | exit 0, no `FAIL` or `SCRIPT ERROR` lines |
| one Godot test (after `check.sh`) | `XDG_DATA_HOME="$PWD/.godot-user" godot --headless --path godot --fixed-fps 60 -s res://tests/loot.gd` | `0 failure(s)`, no `SCRIPT ERROR` |
| attacks or bandit behaviour (after `check.sh`) | `XDG_DATA_HOME="$PWD/.godot-user" godot --headless --path godot --fixed-fps 60 -s res://tests/fight.gd -- parry 20` | exit 0; compare the outcomes with `main` |

`playthrough.sh` needs the bridge and import that `check.sh` produces. A one-test command has no
time limit of its own: put `timeout 300` before `godot`. On a Mac, read
[Saves](docs/SECURITY.md#saves) before running tests from an older branch.

### Co-op tests and soak

The co-op suites run inside `tools/check.sh`, and so inside the gate: `coop_state`, `coop_input`,
`coop_split`, `coop_join`, `coop_couch`, `coop_ui_focus`, `coop_solo_fixes`, `coop_quests`,
`coop_downed`, `coop_share`, `coop_seams`, `coop_view` and `soak_coop/test_pads_swap_after_both_drop`.
One on its own, after `tools/check.sh` has built the bridge and imported the project:

```sh
XDG_DATA_HOME="$PWD/.godot-user" timeout 300 godot --headless --audio-driver Dummy --fixed-fps 60 --path godot \
    -s res://tests/coop_downed.gd
```

The two-player soak seeds synthetic pads and runs the failing tests it has found. Cap the cores
and never run two full soaks at once (Holiday Mode). It uses its own throwaway `XDG_DATA_HOME`:

```sh
CORES=0-7 SEEDS="1 2 3 4" MINUTES=20 godot/tests/soak_coop/run.sh
```

Expected: every seed prints `RESULT seed=N faults=0`, the self-test and `test_*.gd` print no
`FAIL`, and the script exits 0.

## 3. Merge gate (what CI runs)

```sh
set -o pipefail
mkdir -p .godot-user
tools/gate.sh 2>&1 | tee .godot-user/gate.log | grep -E '^(PASS|FAIL)|SCRIPT ERROR|failure'
```

Expected: exit 0, no `FAIL` or `SCRIPT ERROR` line, and these, in this order among other lines:

```
PASS formatting
PASS tests
PASS clippy
PASS bridge
PASS smoke
PASS survival
PASS quest
PASS vista
PASS playthrough
PASS stills
```

A gate that lists more steps than this is fine; fewer is not (a branch cut before the quest chain,
#33, has no `quest` step: update it from `main`). It takes several minutes. Run it in the
foreground with a long timeout, or in the background and wait for it. If your issue caps cores, run
`taskset -c 0-7 tools/gate.sh` with the cap it gives.

On failure, `.godot-user/gate.log` (ignored by git) has the detail. Search it for `^FAIL` and `SCRIPT ERROR`; leaked-object `ERROR`
lines at exit are noise. A timeout or exit 124 on a loaded machine: check the load, then rerun.

## 4. Look at the stills

For any change you can see, open the PNGs in `artifacts/vistas/`. Expected: the scene is there and
the change looks right. They are `scripted` captures; label them so.

## 5. Mac playtest

Needed only to claim that something feels right. Only the author's Mac can show that:

Back up the save first ([where](docs/SECURITY.md#saves)): F5 in the game writes it.

```sh
cargo build -p gd_bridge
godot --headless --path godot --import   # a fresh clone does not start without this
godot --path godot
```

If you have not played it there, write "Mac playtest: not done" in the PR. Never claim it.

## 6. Pull request

Paste the step 3 output into the PR body, with the commit it ran on. List any step skipped and why.
Label claims measured, inferred or guessed. No attribution lines and no em dashes (see
[CLAUDE.md](CLAUDE.md)). After pushing, check that the `Merge gate` run is green:

```sh
gh run list --branch "$(git branch --show-current)" --limit 3
```

Use this rather than the PR's check status, which a worker token may not be able to read. Do not
merge.
