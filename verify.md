# Verify

Run this end to end, in order, from the repository root, before opening or updating a pull
request. **A skipped step is not a pass.** If a step cannot run, say which and why in the PR.
If any step fails, fix the cause and start again from step 1. Never delete, skip or loosen a test
to get through.

## 0. Prerequisites (Linux)

```sh
godot --version                  # 4.7.x
cargo --version
command -v xvfb-run identify     # two paths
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

`playthrough.sh` needs the bridge and import that `check.sh` produces. Do not point the one-test
command at `survival.gd` on a Mac ([why](docs/SECURITY.md#saves)).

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
PASS vista
PASS playthrough
PASS stills
```

A gate that lists more steps than this is fine; fewer is not. It takes several minutes. Run it in
the foreground with a long timeout, or in the background and wait for it.

On failure, `.godot-user/gate.log` (ignored by git) has the detail. Search it for `^FAIL` and `SCRIPT ERROR`; leaked-object `ERROR`
lines at exit are noise. A timeout or exit 124 on a loaded machine: check the load, then rerun.
## 4. Look at the stills

For any change you can see, open the PNGs in `artifacts/vistas/`. Expected: the scene is there and
the change looks right. They are `scripted` captures; label them so.

## 5. Mac playtest

Needed only to claim that something feels right. Only the author's Mac can show that:

```sh
cargo build -p gd_bridge
godot --path godot
```

If you have not played it there, write "Mac playtest: not done" in the PR. Never claim it.

## 6. Pull request

Paste the step 3 output into the PR body, with the commit it ran on. List any step skipped and why.
Label claims measured, inferred or guessed. After pushing, check that the `Merge gate` workflow is
green on the PR.
