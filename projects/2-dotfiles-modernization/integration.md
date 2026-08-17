---
type: note
floor: 2
title: Integration state and merge order
---

# Integration

Nine PRs against `crumley/dotfiles`, all draft, none merged.

| PR | branch | task | |
| --- | --- | --- | --- |
| #4 | `shell-posix` | t3 | bash + `home/` |
| #5 | `git` | t4 | gitconfig, global ignore, `git/bin` |
| #6 | `terminal` | t5 | tmux + ghostty |
| #7 | `fish` | t2 | fish restructure |
| #8 | `brewfile` | t7 | Brewfile + `Brewfile.vscode` |
| #9 | `tool-configs` | t6 | eleven small configs |
| #10 | `installer` | t1 | `install.sh`, `upgrade.sh`, `lib/`, `macos/` |
| #11 | `ci` | t8 | GitHub Actions + `test/` |
| #12 | `docs` | t9 | `README.md`, `AGENTS.md` (+ `CLAUDE.md` symlink) |

## Conflict state: clean

Verified twice by merging all branches sequentially into a scratch tree — once at eight
branches, and again at nine after six of them took follow-up commits. **No conflicts either
time.** Pairwise `git merge-tree` of `installer` against each other branch is also clean.

End-state checks on the nine-branch merge:

- `./install.sh --list` → 19 packages on Darwin, including `starship`
- `RIPGREP_CONFIG_PATH` set in both `fish/…/conf.d/20-env.fish` and `home/.profile`, each
  guarded on the rc file existing (an unguarded export makes `rg` print to stderr on *every*
  invocation when the file is absent — the normal state mid-install)
- `claude/.claude/settings.json` carries `attribution: {commit:"", pr:"", sessionUrl:false}`,
  validated against the published JSON Schema with four negative controls
- `CLAUDE.md` → `AGENTS.md`, a relative symlink that survives a fresh clone
- zero `mathiasbynens` references left in `README.md`
- `./test/run.sh lint syntax` → **55 passed, 0 failed**

The one structural risk was t1's directory renames — `git/.bin` → `git/bin` and
`rclone/.bin` → `rclone/bin`, made because as dotdirs neither was ever on `$PATH`, so
`git-by-date` and `rclone-cron.sh` had never been reachable. Git's rename detection carried both
siblings' rewrites across correctly: t4's `git-by-date` (new shebang, `IFS= read -r`) lands at
`git/bin/`, t6's `rclone-cron.sh` (binary resolution, absolute source, working lock) at
`rclone/bin/`. Verified by reading the merged tree, not inferred.

Merged tree sanity: `./install.sh --list` reports 19 packages on Darwin, including `starship` —
the package that had never been linked because it was missing from the old hardcoded list.

## Two ordering constraints

1. **#11 (ci) carries two deliberate suppressions for `home/.profile`** — an entry in
   `known_broken()` and one in `tests/shellcheck-baseline.txt` — which exist only so CI is green
   against today's `main`, where that file is empty. **When #4 lands, both must be deleted.**
   The suite reports them as stale but cannot remove them itself. If #11 merges after #4, do it
   in the same pass.
2. **#10 must land before anyone runs `./install.sh` again.** On `main` and on every branch
   except `installer`, `install.sh` is still the old script, which ignores its arguments and
   proceeds to `git pull`, Homebrew, `defaults write`, an `authorized_keys` append, and stow into
   the real `$HOME`. This is not theoretical: a task agent ran `./install.sh --list` against the
   owner's machine expecting `--list` to be inert, and tripled his `authorized_keys` entries.
   Deduped, backup at `~/.ssh/authorized_keys.bak`.

Otherwise order is free.

## After merging

`install.sh` gained a prune pass that removes symlinks pointing into the repo whose destination
no longer exists. That is what clears the links orphaned by this project: `~/.iterm2_shell_integration.bash`,
`~/.screenrc`, `~/.tmux.conf` (t5 moved it to `~/.config/tmux/tmux.conf`, and tmux 3.1+ reads
*both*, so a stale link errors on every start), and the fish iTerm2 integration. Running the new
`./install.sh` once after merging is what reconciles `$HOME`.

Note the owner's live `$HOME` is stowed from `~/work/repos/dotfiles`, not from this workspace's
checkout.

## Corrections this project made to its own brief

Recorded because the brief was wrong in ways worth remembering:

- **Atuin does not rewrite its config.** It creates `config.toml` only when absent (upstream
  `settings.rs`; verified against 18.16.1). The failure was a delete/relink race, which
  `--takeover` closes by never opening a window. No retry loop was needed.
- **Ghostty and espanso are cross-platform**, not macOS-only. Ghostty's config schema is
  platform-independent — the macOS build accepts `gtk-titlebar` and `linux-cgroup` and echoes
  them from `+show-config`. macOS-only is exactly `hammerspoon` and `karabiner`.
- **p4merge is installed** (`cask "p4v"`; `/opt/homebrew/bin/p4merge` → p4v 2026.1). It was
  listed as dead. Kept as an available difftool backend, just not the default.
- **`brew leaves --installed-on-request` was useless here** — a prior `brew bundle install` from
  the dump had marked all 159 entries as requested, laundering every transitive dependency into
  looking deliberate.
- **The old Brewfile was not installable**: `tap "shopify/private"` no longer resolves, plus
  twelve formulae and casks since disabled or removed upstream. That is almost certainly why
  `brew bundle` was commented out in `install.sh`.
- **`home/.profile` was not empty.** The brief called it "empty (0 bytes)" because `wc -l`
  reported 0 — it is one line with no trailing newline, holding a malformed
  `eval \$($(brew --prefix)/bin/brew shellenv)` whose escaped `$` leaves a bare `(`. dash aborts
  the login shell on it (`rc=2`); macOS's `sh` is bash-in-sh-mode and only warns. So POSIX login
  shells have been broken on Linux, invisibly from macOS. This is also what t8's CI caught, and
  why its two suppressions become stale the moment #4 lands.
- **Adopting `AGENTS.md` was free.** The brief warned it "changes what the installer links";
  it does not — `dotfiles_all_packages()` iterates `"$DOTFILES_REPO"/*/`, directories only, so
  root-level markdown has never been a stow package.

## Operational lesson: the scratchpad is fleet-shared

Three separate agents wrote PR bodies to the same generic scratch filename and raced each other.
One published another task's body onto its PR; the `gh pr edit` exited 0 and returned a valid
URL, so there was nothing to notice. Two others caught it only because they asserted on content
anchors before publishing.

For future fan-out: task-unique scratch filenames, and verify published output by content, never
by exit code. `gh pr view --json body` is the source of truth for a PR body, not a local file.
