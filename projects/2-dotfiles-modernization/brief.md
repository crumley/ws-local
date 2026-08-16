---
type: brief
floor: 2
audience: task agents on floor 2
---

# Dotfiles modernization — shared brief

Read this before touching anything. It is the contract every task on this floor works under.

## The repository

`https://github.com/crumley/dotfiles`, main line `main`. GNU Stow layout: each top-level
directory is a stow package whose contents are symlinked into `$HOME` with
`stow --dotfiles -t ~ <pkg>` (so a repo file named `.config/fish/config.fish` lands at
`~/.config/fish/config.fish`; `--dotfiles` also translates a literal `dot-` prefix, which this
repo does not currently use).

Canonical read-only checkout: `/Users/ryan/w/local/repos/dotfiles`. **Never work there.**

## The three goals, in the owner's words

1. **Portability.** He wants to use most of these configs on Linux too, and the repo is riddled
   with macOS-isms. Configs must work on Linux. **The installer is not responsible for
   installing Linux packages** — only for configuring them. Assume the tool may or may not be
   present and degrade cleanly either way.
2. **Installability.** The recurring failure: Atuin rewrites `~/.config/atuin/config.toml`
   whenever a shell starts, so `stow` refuses to link over it; you delete the file, and Atuin
   has already written a new one by the time you rerun. He wants to be able to say "these
   dotfiles take over — move everything else out of the way."
3. **Maintainability.** Readable, current, no dead weight. This repo has accumulated a decade of
   drift: a former employer's tooling, tools he no longer uses, hardcoded paths belonging to a
   username he no longer has (`/Users/rcrumley`), and a README copied wholesale from someone
   else's repo.

## Ground rules

- **Stay inside your own worktree.** Your worktree is a checkout of the dotfiles repo on your
  own branch. Everything you change lives there.
- **Own only your files.** Eight tasks run concurrently against this repo. The file boundaries
  in your prompt are hard. If you believe a change outside your boundary is needed, do not make
  it — write it in your final report and in your PR body under a `## Handoffs` heading.
- **`install.sh`, `upgrade.sh`, `README.md`, `CLAUDE.md`, and `AGENTS.md` are off-limits** to
  every task except the one that owns them (t1 owns the scripts, t9 owns the docs). Do not edit
  them "just a little." Report what you need instead.
- **Pruning is authorized, with a note.** The owner explicitly approved removing config that is
  demonstrably dead. Every deletion gets a line in the PR body saying what went and why. When
  genuinely unsure whether something is still in use, keep it and flag it under `## Handoffs`.
- **Do not invent secrets or host-specific values.** The host-config pattern
  (`~/.$hostname.fish`, `~/.$hostname.hammerspoon.lua`, permissions-checked before sourcing) is
  deliberate and stays.
- **Never touch the user's live `$HOME`.** No stowing, no `defaults write`, no writing to
  `~/.config`. Test against a throwaway `HOME` under your worktree's `/tmp` scratch if you need
  to test at all.
- **Do not merge or push to `main`.** Your branch, a PR, nothing else.

## Confirmed-dead inventory (repo-wide)

Found during survey. Remove any of these that fall inside *your* file boundary; leave the rest
to whoever owns them.

- **Former employer (Shopify) residue:** `/opt/dev/dev.sh` and `/opt/dev/sh/chruby/chruby.sh`
  sourcing (`bash/.bashrc`, `bash/.bash_profile`, `fish` `FISH_DEV` block); the hardcoded
  `~/.kube/config.shopify.cloudplatform` KUBECONFIG; `git/.gitconfig` includes of
  `~/.config/dev/gitconfig`; `ssh/.ssh/config`'s `Include ~/.config/dev/ssh/include`; Brewfile
  taps `shopify/private` and `shopify/shopify`; the `status@@` espanso trigger
  (`bin/semanticq …`).
- **Wrong username:** `/Users/rcrumley` appears in `install.sh` (`.zprofile` append),
  `fish/.config/fish/config.fish` (the `fe` Chrome abbreviation), and `git/.gitconfig`
  (include path). His home is `/Users/ryan`. Prefer `$HOME` over either.
- **Tools no longer used:** `asdf` (superseded by mise, but `FISH_ASDF` block and completions
  remain); `p4merge` as merge/difftool (points at a 2014.1 Caskroom path that cannot exist);
  iTerm2 shell integration (`.iterm2_shell_integration.{bash,fish}`) now that Ghostty is the
  terminal; `git commit.template = ~/.stCommitMsg` (SourceTree leftover; the file is not in the
  repo); `AWS_IAM_HOME` and the typo'd `AWS_CREDENTIAL_FILEs`; `ENHANCD_FILTER` (enhancd is not
  installed); `FISH_RPK`, `FISH_GT`, `FISH_CARAPACE` blocks for tools not in the Brewfile.
- **Dead Homebrew taps:** `adoptopenjdk/openjdk` (archived), `homebrew/core`, `homebrew/cask`,
  `homebrew/cask-fonts`, `homebrew/cask-versions` (all folded into homebrew/homebrew-* or
  deprecated no-ops), `homebrew/bundle` (now built in).
- **Bugs worth knowing about even outside your area:** `starship` is a stow package but is
  missing from `install.sh`'s stow list, so it has never been linked. `install.sh` appends to
  `~/.ssh/authorized_keys` on every run without deduping. `FZF_DEFAULT_COMMAND` is set twice in
  `config.fish` (the second wins, silently discarding the first). `config.fish` does
  `return -1` when the host file is missing, aborting the *entire* rest of the config.

## Portability reference

macOS-isms you will run into, and what they should become:

| macOS-ism | Portable form |
| --- | --- |
| `scutil --get LocalHostName` | `hostname -s` with `scutil` preferred on Darwin |
| `/usr/bin/stat -f %Lp` (BSD) | branch on `uname`; GNU is `stat -c %a` |
| `/opt/homebrew/bin/…` hardcoded | resolve at runtime (`command -v`, `brew --prefix`), never literal |
| `/usr/local/share/fish/vendor_completions.d` | wrong even on Apple Silicon macOS; derive it |
| `defaults write …` | Darwin-only, must be guarded |
| `open -a …` | Darwin-only |

macOS-only stow packages, which a Linux install must skip entirely: `hammerspoon`, `karabiner`,
`espanso`, `ghostty`.

## Deliverable

1. Commit to your branch with a clear message. Do not co-author-tag the commit to a human.
2. `git push -u origin <your-branch>`.
3. `gh pr create --draft` against `main`, with a body that covers: what changed and why, what was
   deleted and why it was safe, how you verified it, and a `## Handoffs` section for anything you
   deliberately left to another task.
4. From `/Users/ryan/w/local`, with `WARD_AGENT=1` set:
   `ward task pr <YOUR-TASK-CODE> <PR-URL>`.
5. Do **not** run `ward task close` — closing is the owner's act.
