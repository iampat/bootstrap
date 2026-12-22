#!/bin/bash
# Health check: does this machine match the repo? Suggests fixes and prompts before running them.
set -uo pipefail
cd "$(dirname "$0")"
# shellcheck source=lib.sh
source ./lib.sh
eval "$(/opt/homebrew/bin/brew shellenv 2>/dev/null || /usr/local/bin/brew shellenv 2>/dev/null || true)"

fail=0
interactive=0
[ -t 0 ] && [ -r /dev/tty ] && interactive=1
ok()   { printf '  \033[32mok\033[0m   %s\n' "$1"; }
bad()  { printf '  \033[31mFAIL\033[0m %s\n' "$1"; fail=1; }
warn() { printf '  \033[33mwarn\033[0m %s\n' "$1"; }

# Suggest a fix command; in an interactive terminal, ask for approval before running it.
# Usage: fix <desc> <display_cmd> <cmd> [args...]
fix() {
  local desc=$1 display=$2 yn=""
  shift 2
  printf '         \033[36mfix:\033[0m %s\n' "$display"
  if [ "$interactive" = 1 ]; then
    read -rp "         Run this ($desc)? [y/N] " yn </dev/tty
    if [[ "$yn" =~ ^[Yy] ]]; then
      if "$@" </dev/tty; then ok "applied: $desc"
      else warn "failed: $display"; fi
    else
      printf '         skipped\n'
    fi
  fi
}

append_brewfile() {
  local kind=$1 name=$2 tap=""
  if [[ "$name" == */*/* ]]; then
    tap="${name%/*}"
    if ! sed -nE 's/^(tap "[^"]+").*/\1/p' Brewfile | grep -Fqx "tap \"$tap\""; then
      printf 'tap "%s", trusted: true\n' "$tap" >> Brewfile
    fi
  fi
  printf '%s "%s"\n' "$kind" "$name" >> Brewfile
}

fix_brewfile_add() {
  local kind=$1 name=$2 label="formula" display
  [ "$kind" = cask ] && label="cask"
  if [[ "$name" == */*/* ]] && ! sed -nE 's/^(tap "[^"]+").*/\1/p' Brewfile | grep -Fqx "tap \"${name%/*}\""; then
    display="printf 'tap \"%s\", trusted: true\\n%s \"%s\"\\n' '${name%/*}' '$kind' '$name' >> Brewfile"
  else
    display="printf '%s \"%s\"\\n' '$kind' '$name' >> Brewfile"
  fi
  fix "add $label '$name' to Brewfile" "$display" append_brewfile "$kind" "$name"
}

pull_and_bootstrap() {
  git pull --ff-only && ./bootstrap_mac.sh
}

echo "Homebrew"
if command -v brew >/dev/null; then
  ok "brew $(brew --version | head -1 | cut -d' ' -f2)"
  if brew bundle check --file=Brewfile >/dev/null 2>&1; then
    ok "Brewfile satisfied"
  else
    bad "Brewfile has missing or outdated packages:"
    bundle_out="$(brew bundle check --file=Brewfile --verbose 2>&1 || true)"
    echo "$bundle_out" | sed 's/^/         /'
    # Offer any `brew trust ...` command Homebrew suggests for untrusted taps/formulae first.
    while IFS= read -r trust_target; do
      [ -n "$trust_target" ] || continue
      if [[ "$trust_target" =~ ^[A-Za-z0-9_./@:[:space:]-]+$ ]]; then
        IFS=' ' read -ra trust_args <<< "$trust_target"
        fix "trust tap/formula" "brew trust $trust_target" brew trust "${trust_args[@]}"
      else
        warn "skipping unexpected brew trust target: $trust_target"
      fi
    done < <(printf '%s\n' "$bundle_out" | sed -nE 's/.*Run `brew trust ([^`]+)`.*/\1/p' | sort -u)
    fix "install/upgrade Brewfile packages" "brew bundle --file=Brewfile" brew bundle --file=Brewfile
  fi
  bf_formulae="$(sed -nE 's/^brew "([^"]+)".*/\1/p' Brewfile | awk -F/ '{print $NF}')"
  bf_casks="$(sed -nE 's/^cask "([^"]+)".*/\1/p' Brewfile | awk -F/ '{print $NF}')"
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    f_short="${f##*/}"
    if ! grep -Fxq "$f_short" <<< "$bf_formulae"; then
      warn "formula '$f' is installed but not in Brewfile"
      fix_brewfile_add brew "$f"
    fi
  done < <(brew leaves --installed-on-request 2>/dev/null || true)
  while IFS= read -r c; do
    [ -z "$c" ] && continue
    c_short="${c##*/}"
    if ! grep -Fxq "$c_short" <<< "$bf_casks"; then
      warn "cask '$c' is installed but not in Brewfile"
      fix_brewfile_add cask "$c"
    fi
  done < <(brew list --cask 2>/dev/null || true)
else
  bad "brew not installed"
fi

echo "App Store apps"
installed="$(mas list 2>/dev/null || true)"
mas_app() {
  local id=$1 name=$2
  if grep -Eq "^ *$id " <<< "$installed"; then ok "$name"
  else
    bad "$name not installed: https://apps.apple.com/app/id$id"
    fix "install $name" "sudo mas install $id" sudo mas install "$id"
  fi
}
each_mas_app
if [ -d /Applications/Xcode.app ]; then
  ok "$(xcode_version)"
  if [ "$(xcode-select -p 2>/dev/null)" = "$XCODE_DEV" ]; then ok "xcode-select points at Xcode.app"
  else
    bad "xcode-select points at $(xcode-select -p 2>/dev/null)"
    fix "point xcode-select at Xcode.app" "sudo xcode-select -s $XCODE_DEV" sudo xcode-select -s "$XCODE_DEV"
  fi
  if "$XCODE_DEV/usr/bin/xcodebuild" -checkFirstLaunchStatus >/dev/null 2>&1; then ok "first launch done"
  else
    bad "first launch pending"
    fix "run Xcode first launch" "sudo $XCODE_DEV/usr/bin/xcodebuild -runFirstLaunch" sudo "$XCODE_DEV/usr/bin/xcodebuild" -runFirstLaunch
  fi
fi

echo "Go"
if [ -x /usr/local/go/bin/go ]; then ok "$(/usr/local/go/bin/go version | cut -d' ' -f3) at /usr/local/go"; else bad "go not installed at /usr/local/go"; fi

dangling_repo_links() {
  local repo_home dirs d rel_dir link target target_dir
  repo_home="$(pwd -P)/home"
  dirs=("$HOME")
  while IFS= read -r d; do
    rel_dir="${d#home/*/}"
    [ -d "$HOME/$rel_dir" ] && dirs+=("$HOME/$rel_dir")
  done < <(find home -mindepth 2 -type d)
  for d in "${dirs[@]}"; do
    while IFS= read -r link; do
      [ -L "$link" ] && [ ! -e "$link" ] || continue
      target="$(readlink "$link")"
      if [[ "$target" == "$repo_home/"* ]]; then
        printf 'DANGLING: %s -> %s\n' "$link" "$target"
      elif [[ "$target" != /* ]]; then
        target_dir="$(cd "$(dirname "$link")" && cd "$(dirname "$target")" 2>/dev/null && pwd -P || true)"
        if [ -n "$target_dir" ] && [[ "$target_dir/" == "$repo_home/"* ]]; then
          printf 'DANGLING: %s -> %s\n' "$link" "$target"
        fi
      fi
    done < <(find "$d" -maxdepth 1 -type l 2>/dev/null || true)
  done
}

echo "Dotfiles"
pkgs=(); for d in home/*/; do [ -d "$d" ] && pkgs+=("$(basename "$d")"); done
if ! command -v stow >/dev/null; then
  bad "stow not installed"
  fix "install stow" "brew install stow" brew install stow
elif [ ${#pkgs[@]} -eq 0 ]; then
  warn "home/ has no packages"
else
  # Dry run without --restow (which always prints UNLINK+LINK for existing links), plus dangling-link check.
  out="$(stow --dir=home --target="$HOME" --no --no-folding --verbose=1 "${pkgs[@]}" 2>&1 | grep -v "^WARNING: in simulation mode" || true)"
  dangling="$(dangling_repo_links)"
  if [ -z "$out" ] && [ -z "$dangling" ]; then ok "all of home/ linked"
  else
    bad "stow would change something:"
    [ -n "$out" ] && printf '%s\n' "$out" | sed 's/^/         /'
    [ -n "$dangling" ] && printf '%s\n' "$dangling" | sed 's/^/         /'
    fix "relink dotfiles" "stow --dir=home --target=\"\$HOME\" --restow --no-folding ${pkgs[*]}" stow_dotfiles
  fi
fi
if [ -n "$(git config --global --includes user.email 2>/dev/null)" ]; then ok "git identity $(git config --global --includes user.name) <$(git config --global --includes user.email)>"
else warn "git identity not set (bootstrap_mac.sh asks for it, or: git config --file ~/.gitconfig.local user.email ...)"; fi

echo "Claude Code"
if command -v claude >/dev/null; then ok "claude $(claude --version 2>/dev/null | head -1)"; else bad "claude not on PATH"; fi
if security find-generic-password -s "Claude Code-credentials" >/dev/null 2>&1 || [ -f "$HOME/.claude/.credentials.json" ]; then ok "logged in"; else warn "not logged in yet (run: claude)"; fi
if command -v claude >/dev/null; then
  for name in $(grep -E '^add ' mcp.sh | awk '{print $2}'); do
    claude mcp get "$name" >/dev/null 2>&1 && ok "mcp $name" || bad "mcp $name not registered"
  done
fi

echo "Manual settings"
if iterm_font="$(iterm_bad_font)"; then
  warn "iTerm2 font is $iterm_font: select JetBrainsMono Nerd Font in iTerm2 > Settings > Profiles > Text"
fi
if tmux_stale_prefix; then
  warn "tmux server runs with an old config"
  fix "reload tmux config" "tmux source-file ~/.tmux.conf" tmux source-file "$HOME/.tmux.conf"
fi

echo "Repo"
git_ok=0
dirty=""
if dirty="$(git status --porcelain 2>&1)"; then
  git_ok=1
  if [ -n "$dirty" ]; then
    warn "uncommitted changes in $PWD:"
    printf '%s\n' "$dirty" | sed 's/^/         /'
  else
    ok "working tree clean"
  fi
else
  warn "git status failed: $dirty"
fi
if git fetch -q origin 2>/dev/null && git rev-parse -q --verify '@{u}' >/dev/null 2>&1; then
  behind=$(git rev-list --count 'HEAD..@{u}'); ahead=$(git rev-list --count '@{u}..HEAD')
  if [ "$behind" = 0 ]; then
    ok "up to date with origin"
    [ "$ahead" = 0 ] || warn "$ahead commit(s) not pushed"
  elif [ "$ahead" != 0 ]; then
    warn "branch diverged ($behind behind, $ahead ahead of origin; reconcile manually)"
  elif [ "$git_ok" != 1 ] || [ -n "$dirty" ]; then
    warn "$behind commit(s) behind origin (resolve working tree state before running git pull --ff-only && ./bootstrap_mac.sh)"
  else
    warn "$behind commit(s) behind origin"
    fix "pull and re-run bootstrap" "git pull --ff-only && ./bootstrap_mac.sh" pull_and_bootstrap
  fi
else
  warn "could not compare with origin (offline or no upstream)"
fi

exit $fail
