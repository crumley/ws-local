#!/usr/bin/env bash
#
# setup.sh -- bring this machine up to what this workspace describes.
#
# The premise: every machine arrives with this workspace checked out and a
# working `ward` on PATH, and nothing else guaranteed. This script closes the
# gap between that and a machine you can actually work on, in one command:
#
#     ./setup.sh
#
# What it does, in order, and why that order:
#
#   1. Prerequisites. GNU Stow, git, gh -- and on macOS the Command Line Tools
#      and Homebrew to get them. This step exists because dotfiles/install.sh
#      refuses without stow, which is exactly the state a fresh machine is in.
#   2. Ward. Verified, never installed: the machine image delivers it. The
#      version is compared against the one stamped in workspace.md.
#   3. `ward workspace restore`. repos/ and worktrees/ are ignored by the
#      workspace's own git and die with the machine that held them; restore
#      re-materializes both from the record.
#   4. `ward repo refresh`. Fast-forward the canonical checkouts to their main
#      lines, so what we link from is today's main and not the clone's age.
#   5. dotfiles. repos/dotfiles/install.sh, which does its own linking, its own
#      conflict handling, and its own macOS defaults. We do not duplicate any
#      of it -- we just make sure it can run.
#   6. `ward doctor`. The last word on whether the workspace is sound here.
#
# Every step is check-then-act, so a second run changes nothing and takes
# seconds. Steps that fail are contained: the script keeps going, says what
# broke at the end, and exits non-zero.

set -euo pipefail

WORKSPACE_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)

# ---------------------------------------------------------------------------
# Options
# ---------------------------------------------------------------------------

DRY_RUN=0
SKIP_PREREQS=0
SKIP_DOTFILES=0
TAKEOVER=0
BREW_BUNDLE=0
VSCODE_EXTENSIONS=0

usage() {
  cat <<'EOF'
Usage: ./setup.sh [OPTIONS]

Sets this machine up to match the workspace: prerequisites, the materialized
repos and worktrees the record describes, and the dotfiles linked into $HOME.
Running it a second time changes nothing.

Options:
  -n, --dry-run           Say what would happen; change nothing.
  -f, --takeover          Passed to dotfiles/install.sh: move whatever is in
                          the way into ~/.dotfiles-backup/<timestamp>/ instead
                          of refusing. Nothing is ever deleted.
      --brew-bundle       Install everything in the dotfiles Brewfile (macOS).
                          Slow, and off by default -- worth it once, on a
                          fresh Mac.
      --vscode-extensions Install the VS Code extensions in Brewfile.vscode.
      --skip-prereqs      Do not install anything with Homebrew or the system
                          package manager; verify only.
      --skip-dotfiles     Do not run dotfiles/install.sh.
  -h, --help              This.

Ward itself is verified, never installed: the machine image is expected to
deliver it. If it is missing, this script says so and stops.

Examples:
  ./setup.sh --dry-run                  # what a fresh machine would do
  ./setup.sh                            # the normal one
  ./setup.sh --takeover --brew-bundle   # a brand-new Mac, all in
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help)           usage; exit 0 ;;
    -n|--dry-run)        DRY_RUN=1 ;;
    -f|--force|--takeover) TAKEOVER=1 ;;
    --brew-bundle)       BREW_BUNDLE=1 ;;
    --vscode-extensions) VSCODE_EXTENSIONS=1 ;;
    --skip-prereqs)      SKIP_PREREQS=1 ;;
    --skip-dotfiles)     SKIP_DOTFILES=1 ;;
    *) printf 'setup.sh: unknown option: %s (try --help)\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------

if [ -t 1 ]; then
  BOLD=$(printf '\033[1m'); DIM=$(printf '\033[2m')
  RED=$(printf '\033[31m'); YELLOW=$(printf '\033[33m'); RESET=$(printf '\033[0m')
else
  BOLD=''; DIM=''; RED=''; YELLOW=''; RESET=''
  # Not a terminal: something is driving this. Ward gives a declared agent
  # plain, deterministic output and never an interactive prompt.
  export WARD_AGENT="${WARD_AGENT:-1}"
fi

STEP=0
FAILURES=""
ATTENTION=""

step() { STEP=$((STEP + 1)); printf '\n%s==> %d. %s%s\n' "$BOLD" "$STEP" "$*" "$RESET"; }
info() { printf '    %s\n' "$*"; }
note() { printf '    %s%s%s\n' "$DIM" "$*" "$RESET"; }
warn() { printf '    %swarning:%s %s\n' "$YELLOW" "$RESET" "$*" >&2; ATTENTION="$ATTENTION
  - $*"; return 0; }
fail() { printf '    %sfailed:%s %s\n' "$RED" "$RESET" "$*" >&2; FAILURES="$FAILURES
  - $*"; return 0; }
# A tool we could not get: a warning when it is optional, a failure when the
# machine genuinely needs it.
missing() { if [ -n "${2:-}" ]; then warn "$1"; else fail "$1"; fi; }
die()  { printf '\n%serror:%s %s\n' "$RED" "$RESET" "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }
would() { note "would $*"; }

# Run a command, honouring --dry-run. Returns the command's status.
run() {
  if [ "$DRY_RUN" = 1 ]; then would "run: $*"; return 0; fi
  "$@"
}

# ---------------------------------------------------------------------------
# 0. Is this actually the workspace?
# ---------------------------------------------------------------------------

[ -f "$WORKSPACE_ROOT/workspace.md" ] ||
  die "$WORKSPACE_ROOT does not look like a ward workspace (no workspace.md)"
grep -q '^type: workspace$' "$WORKSPACE_ROOT/workspace.md" ||
  die "$WORKSPACE_ROOT/workspace.md is not a workspace record"

WORKSPACE_NAME=$(sed -n 's/^name:[[:space:]]*//p' "$WORKSPACE_ROOT/workspace.md" | head -1)
WORKSPACE_WARD=$(sed -n 's/^wardVersion:[[:space:]]*//p' "$WORKSPACE_ROOT/workspace.md" | head -1)

case "$(uname -s)" in
  Darwin) PLATFORM=darwin ;;
  Linux)  PLATFORM=linux ;;
  *)      PLATFORM=linux ;;
esac

printf '%sworkspace%s %s  %s(%s, ward %s)%s\n' \
  "$BOLD" "$RESET" "$WORKSPACE_ROOT" "$DIM" "$PLATFORM" "${WORKSPACE_WARD:-unstamped}" "$RESET"
[ "$DRY_RUN" = 1 ] && note 'dry run: nothing will be changed'

# ---------------------------------------------------------------------------
# 1. Prerequisites
# ---------------------------------------------------------------------------

# The system package manager, and how to become root for it. Never sudo when
# we already are, and never assume sudo exists.
SUDO=''
if [ "$(id -u)" != 0 ] && have sudo; then SUDO=sudo; fi

APT_UPDATED=0

install_linux_package() {
  pkg=$1
  if have apt-get; then
    if [ "$APT_UPDATED" = 0 ]; then
      run $SUDO apt-get update -qq || true
      APT_UPDATED=1
    fi
    run $SUDO apt-get install -y "$pkg"
  elif have dnf; then run $SUDO dnf install -y "$pkg"
  elif have yum; then run $SUDO yum install -y "$pkg"
  elif have pacman; then run $SUDO pacman -S --noconfirm "$pkg"
  elif have zypper; then run $SUDO zypper install -y "$pkg"
  elif have apk; then run $SUDO apk add "$pkg"
  else
    return 127
  fi
}

ensure_xcode_clt() {
  xcode-select -p >/dev/null 2>&1 && return 0
  if [ "$DRY_RUN" = 1 ]; then would 'install the Xcode Command Line Tools'; return 0; fi
  info 'Installing the Xcode Command Line Tools...'
  # This hands off to a GUI installer and returns immediately, so there is
  # nothing sane to do but stop and be told to come back.
  xcode-select --install >/dev/null 2>&1 || true
  die 'the Command Line Tools installer is running -- rerun ./setup.sh when it finishes'
}

ensure_homebrew() {
  have brew && return 0
  # Installed but not on PATH is the common case in a non-login shell.
  for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew "$HOME/.linuxbrew/bin/brew"; do
    if [ -x "$candidate" ]; then eval "$("$candidate" shellenv)"; return 0; fi
  done
  if [ "$DRY_RUN" = 1 ]; then would 'install Homebrew'; return 0; fi
  info 'Installing Homebrew...'
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    [ -x "$candidate" ] && { eval "$("$candidate" shellenv)"; return 0; }
  done
  return 1
}

# One tool, one line. `optional` tools warn instead of failing: gh is not
# packaged everywhere, and its absence costs live forge state, not a machine.
ensure_tool() {
  tool=$1 optional=${2:-}
  if have "$tool"; then note "$tool: present"; return 0; fi
  if [ "$SKIP_PREREQS" = 1 ]; then
    missing "$tool is missing (--skip-prereqs)" "$optional"
    return 0
  fi
  info "Installing $tool..."
  if [ "$PLATFORM" = darwin ]; then
    if have brew || [ "$DRY_RUN" = 1 ]; then
      run brew install "$tool" || missing "could not install $tool" "$optional"
    else
      missing "$tool is missing and Homebrew is not available" "$optional"
    fi
  else
    if ! install_linux_package "$tool"; then
      missing "no known package manager to install $tool" "$optional"
    fi
  fi
}

step 'Prerequisites'
if [ "$PLATFORM" = darwin ]; then
  [ "$SKIP_PREREQS" = 1 ] || ensure_xcode_clt
  if [ "$SKIP_PREREQS" = 1 ]; then
    have brew || warn 'Homebrew is not installed (--skip-prereqs)'
  else
    ensure_homebrew || fail 'Homebrew installed but brew was not found afterwards'
  fi
fi
ensure_tool git
ensure_tool stow            # dotfiles/install.sh refuses without it
ensure_tool gh optional     # ward reads live PR state through it

if have gh; then
  if gh auth status >/dev/null 2>&1; then
    note 'gh: authenticated'
  else
    warn 'gh is not authenticated -- run: gh auth login  (ward reads PR state through it)'
  fi
fi

# ---------------------------------------------------------------------------
# 2. Ward
# ---------------------------------------------------------------------------

step 'Ward'
if ! have ward; then
  die "ward is not on PATH.
    This workspace expects the machine image to deliver a working ward binary;
    setup.sh verifies it rather than installing it. Install ward, then rerun."
fi
WARD_VERSION=$(ward --version 2>/dev/null | awk '{print $NF}')
info "ward $WARD_VERSION"
if [ -n "$WORKSPACE_WARD" ] && [ "$WARD_VERSION" != "$WORKSPACE_WARD" ]; then
  warn "this workspace is stamped by ward $WORKSPACE_WARD but this machine has $WARD_VERSION -- if the workspace is behind, run: ward workspace upgrade"
fi

# ---------------------------------------------------------------------------
# 3. Materialize what the record describes
# ---------------------------------------------------------------------------

step 'Restore the workspace (repos and worktrees)'
if [ "$DRY_RUN" = 1 ]; then
  would 'run: ward workspace restore'
elif (cd "$WORKSPACE_ROOT" && ward workspace restore); then
  :
else
  # Restore contains its own per-item failures and exits 1 if anything failed
  # or a branch is unreachable. It has already printed which; do not guess.
  fail 'ward workspace restore did not converge -- see the rows above'
fi

step 'Refresh the canonical checkouts'
if [ "$DRY_RUN" = 1 ]; then
  would 'run: ward repo refresh'
elif (cd "$WORKSPACE_ROOT" && ward repo refresh); then
  :
else
  fail 'ward repo refresh reported a problem -- see the rows above'
fi

# ---------------------------------------------------------------------------
# 4. Dotfiles
# ---------------------------------------------------------------------------

step 'Dotfiles'
DOTFILES_INSTALL="$WORKSPACE_ROOT/repos/dotfiles/install.sh"
if [ "$SKIP_DOTFILES" = 1 ]; then
  note 'skipped (--skip-dotfiles)'
elif [ ! -x "$DOTFILES_INSTALL" ]; then
  if [ "$DRY_RUN" = 1 ]; then
    would "run: $DOTFILES_INSTALL (not materialized yet in a dry run)"
  else
    fail "repos/dotfiles/install.sh is missing -- the dotfiles checkout did not materialize"
  fi
else
  # The checkout is ward's, refreshed in the step above, so the installer is
  # never asked to update itself: no --update here, deliberately.
  set --
  [ "$DRY_RUN" = 1 ]            && set -- "$@" --dry-run
  [ "$TAKEOVER" = 1 ]           && set -- "$@" --takeover
  [ "$BREW_BUNDLE" = 1 ]        && set -- "$@" --brew-bundle
  [ "$VSCODE_EXTENSIONS" = 1 ]  && set -- "$@" --vscode-extensions
  info "running install.sh $*"
  if "$DOTFILES_INSTALL" "$@"; then
    :
  else
    fail 'dotfiles/install.sh failed -- if it refused on a conflict, rerun ./setup.sh --takeover'
  fi
fi

# ---------------------------------------------------------------------------
# 5. The last word
# ---------------------------------------------------------------------------

step 'Doctor'
if [ "$DRY_RUN" = 1 ]; then
  would 'run: ward doctor'
elif (cd "$WORKSPACE_ROOT" && ward doctor); then
  :
else
  fail 'ward doctor is not happy -- see the rows above'
fi

printf '\n'
if [ -n "$FAILURES" ]; then
  printf '%ssetup incomplete%s%s\n' "$RED" "$RESET" "$FAILURES"
  [ -n "$ATTENTION" ] && printf '\nalso worth a look:%s\n' "$ATTENTION"
  exit 1
fi
if [ -n "$ATTENTION" ]; then
  printf '%ssetup complete%s, with things worth a look:%s\n' "$BOLD" "$RESET" "$ATTENTION"
  exit 0
fi
printf '%ssetup complete%s -- %s is ready\n' "$BOLD" "$RESET" "${WORKSPACE_NAME:-this workspace}"
