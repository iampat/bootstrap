#!/bin/bash
# Health check: does this machine match the repo? Suggests fixes and prompts before running them.
set -uo pipefail
cd "$(dirname "$0")"
eval "$(/opt/homebrew/bin/brew shellenv 2>/dev/null || /usr/local/bin/brew shellenv 2>/dev/null || true)"

fail=0
interactive=0
[ -t 0 ] && [ -r /dev/tty ] && interactive=1
ok()   { printf '  \033[32mok\033[0m   %s\n' "$1"; }
bad()  { printf '  \033[31mFAIL\033[0m %s\n' "$1"; fail=1; }
warn() { printf '  \033[33mwarn\033[0m %s\n' "$1"; }
# Suggest a fix command; in an interactive terminal, ask for approval before running it.
fix() {
  local desc=$1 cmd=$2 yn=""
  printf '         \033[36mfix:\033[0m %s\n' "$cmd"
  if [ "$interactive" = 1 ]; then
    read -rp "         Run this ($desc)? [y/N] " yn </dev/tty
    if [[ "$yn" =~ ^[Yy] ]]; then
      if bash -c "$cmd"; then ok "applied: $desc"
      else warn "failed: $cmd"; fi
    else
      printf '         skipped\n'
    fi
  fi
}

echo "Homebrew"
if command -v brew >/dev/null; then ok "brew $(brew --version | head -1 | cut -d' ' -f2)"; else bad "brew not installed"; fi
if brew bundle check --file=Brewfile >/dev/null 2>&1; then ok "Brewfile satisfied"
else
  bad "Brewfile has missing or outdated packages:"
  bundle_out="$(brew bundle check --file=Brewfile --verbose 2>&1 || true)"
  echo "$bundle_out" | sed 's/^/         /'
  # Offer any `brew trust ...` command Homebrew suggests for untrusted taps/formulae first.
  while IFS= read -r trust_cmd; do
    [ -n "$trust_cmd" ] && fix "trust tap/formula" "$trust_cmd"
  done < <(printf '%s\n' "$bundle_out" | sed -nE 's/.*Run `(brew trust [^`]+)`.*/\1/p' | sort -u)
  fix "install/upgrade Brewfile packages" "brew bundle --file=Brewfile"
fi
if command -v brew >/dev/null; then
  bf_formulae="$(sed -nE 's/^brew "([^"]+)".*/\1/p' Brewfile | awk -F/ '{print $NF}')"
  bf_casks="$(sed -nE 's/^cask "([^"]+)".*/\1/p' Brewfile)"
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    f_short="${f##*/}"
    if ! grep -Fxq "$f_short" <<< "$bf_formulae"; then
      warn "formula '$f' is installed but not in Brewfile"
      fix "add formula '$f' to Brewfile" "printf 'brew \"%s\"\n' '$f' >> Brewfile"
    fi
  done < <(brew leaves --installed-on-request 2>/dev/null || true)
  while IFS= read -r c; do
    [ -z "$c" ] && continue
    if ! grep -Fxq "$c" <<< "$bf_casks"; then
      warn "cask '$c' is installed but not in Brewfile"
      fix "add cask '$c' to Brewfile" "printf 'cask \"%s\"\n' '$c' >> Brewfile"
    fi
  done < <(brew list --cask 2>/dev/null || true)
fi

echo "App Store apps"
installed="$(mas list 2>/dev/null || true)"
while read -r _ id name; do
  if grep -Eq "^ *$id " <<< "$installed"; then ok "$name"
  else
    bad "$name not installed: https://apps.apple.com/app/id$id"
    fix "install $name" "sudo mas install $id"
  fi
done < <(grep -E '^mas_app ' bootstrap_mac.sh)
xcode_dev=/Applications/Xcode.app/Contents/Developer
if [ -d /Applications/Xcode.app ]; then
  ok "$("$xcode_dev/usr/bin/xcodebuild" -version 2>/dev/null | head -1)"
  if [ "$(xcode-select -p 2>/dev/null)" = "$xcode_dev" ]; then ok "xcode-select points at Xcode.app"
  else
    bad "xcode-select points at $(xcode-select -p 2>/dev/null)"
    fix "point xcode-select at Xcode.app" "sudo xcode-select -s $xcode_dev"
  fi
  if "$xcode_dev/usr/bin/xcodebuild" -checkFirstLaunchStatus >/dev/null 2>&1; then ok "first launch done"
  else
    bad "first launch pending"
    fix "run Xcode first launch" "sudo xcodebuild -runFirstLaunch"
  fi
fi

echo "Go"
if [ -x /usr/local/go/bin/go ]; then ok "$(/usr/local/go/bin/go version | cut -d' ' -f3) at /usr/local/go"; else bad "go not installed at /usr/local/go"; fi

echo "Dotfiles"
if ! command -v stow >/dev/null; then
  bad "stow not installed"
  fix "install stow" "brew install stow"
elif [ -z "$(ls -A home)" ]; then warn "home/ is empty"
else
  # Dry run. Silence means every link is already in place; any output is drift or a conflict.
  pkgs=(); for d in home/*/; do [ -d "$d" ] && pkgs+=("$(basename "$d")"); done
  out="$(stow --dir=home --target="$HOME" --no --no-folding --verbose=1 "${pkgs[@]}" 2>&1 | grep -v "^WARNING: in simulation mode" || true)"
  if [ -z "$out" ]; then ok "all of home/ linked"
  else
    bad "stow would change something:"; echo "$out" | sed 's/^/         /'
    fix "relink dotfiles" "stow --dir=home --target=\"$HOME\" --restow --no-folding ${pkgs[*]}"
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
iterm_font="$(defaults export com.googlecode.iterm2 - 2>/dev/null | plutil -extract 'New Bookmarks.0.Normal Font' raw -o - - 2>/dev/null || true)"
if [ -n "$iterm_font" ] && [[ "$iterm_font" != *JetBrainsMono* ]]; then
  warn "iTerm2 font is $iterm_font: select JetBrainsMono Nerd Font in iTerm2 > Settings > Profiles > Text"
fi
if tmux ls >/dev/null 2>&1; then
  tmux_want="$(awk '$1=="set" && $2=="-g" && $3=="prefix" {print $4}' ~/.tmux.conf 2>/dev/null)"
  if [ -n "$tmux_want" ] && [ "$(tmux show -gv prefix 2>/dev/null)" != "$tmux_want" ]; then
    warn "tmux server runs with an old config"
    fix "reload tmux config" "tmux source-file ~/.tmux.conf"
  fi
fi

echo "Repo"
if [ -n "$(git status --porcelain)" ]; then warn "uncommitted changes in $PWD"; else ok "working tree clean"; fi
if git fetch -q origin 2>/dev/null && git rev-parse -q --verify '@{u}' >/dev/null 2>&1; then
  behind=$(git rev-list --count 'HEAD..@{u}'); ahead=$(git rev-list --count '@{u}..HEAD')
  if [ "$behind" = 0 ]; then ok "up to date with origin"
  else
    warn "$behind commit(s) behind origin"
    fix "pull and re-run bootstrap" "git pull && ./bootstrap_mac.sh"
  fi
  [ "$ahead" = 0 ] || warn "$ahead commit(s) not pushed"
else
  warn "could not compare with origin (offline or no upstream)"
fi

exit $fail
