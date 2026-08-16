---
type: note
floor: 2
title: Task decomposition and why it splits this way
---

# Dotfiles modernization — the plan

Nine tasks. Eight run concurrently; one waits.

The decomposition is **by file ownership**, not by theme. Every task owns a disjoint set of paths,
which is what makes eight agents on one repo safe. The shared contract is in `brief.md`.

## The concurrent eight

| Task | Owns | The thing it exists to fix |
| --- | --- | --- |
| t1 installer | `install.sh`, `upgrade.sh`, new install machinery | Conflict takeover (the Atuin problem), idempotency, platform gating, dynamic package discovery |
| t2 fish | `fish/**` | 288-line config; `return -1` guts the shell when the host file is missing; macOS-only hostname; years of dead blocks |
| t3 shell-posix | `bash/**`, `home/**` | Inverted `.bashrc`/`.bash_profile` layering; former-employer residue; bash matters much more on Linux |
| t4 git | `git/**` | 2014-era config: dead `git://` URL rewrites, p4merge paths, wrong-username includes, a `dm` alias that will delete `main` |
| t5 terminal | `tmux/**`, `ghostty/**` | Hardcoded `/opt/homebrew/bin/fish` as tmux `default-shell` — on Linux, sessions simply don't start |
| t6 tool-configs | atuin, starship, rg, direnv, mise, ssh, vim, claude, agents, rclone, espanso | Eleven small configs; several have never actually taken effect |
| t7 brewfile | `Brewfile*` | 388 lines of `brew bundle dump` output — transitive deps, dead taps, 148 unreviewed vscode extensions |
| t8 ci | `.github/**`, `tests/**` | No validation exists; the Linux goal is unverifiable without it |

## The deferred one

**t9 docs** — `README.md`, `CLAUDE.md`, `AGENTS.md`. Paused deliberately. `README.md` is currently
copied wholesale from mathiasbynens' dotfiles and documents a `bootstrap.sh` this repo has never
had; `CLAUDE.md` describes a repo state that no longer exists. Both can only be written truthfully
*after* the other eight land, or they document a target instead of a fact.

## Coupling, and how it was removed rather than managed

Three couplings existed in the naive split. Each was designed out:

- **The stow package list.** Hardcoded in `install.sh`, which is why `starship` has never been
  linked. Any task adding a package would need to edit t1's file. Fixed by requiring t1 to
  *discover* packages by directory scan, so the list stops existing.
- **`upgrade.sh` vs the Brewfile.** `upgrade.sh` runs `brew bundle dump --force`, which would
  regenerate the dump and destroy t7's curation on the next upgrade. t1 owns the file, t7 owns
  the content; t7 raises it as a handoff.
- **Platform classification.** t5 and t6 may conclude that `ghostty` and `espanso` are genuinely
  cross-platform and should not be in t1's macOS-only skip set. They report it rather than editing
  the map.

Anything else that crosses a boundary goes in a `## Handoffs` section in the PR body, to be
reconciled at integration rather than by concurrent edits.

## Delivery

Each task: commit to its branch → push → draft PR → `ward task pr <code> <URL>`.
No task closes itself; merging and closing are the owner's acts.
