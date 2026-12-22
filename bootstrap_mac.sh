#!/bin/bash
# Runs everything. Safe to re-run at any time.
set -euo pipefail
cd "$(dirname "$0")"
eval "$(/opt/homebrew/bin/brew shellenv 2>/dev/null || /usr/local/bin/brew shellenv 2>/dev/null || true)"
source ./lib.sh

# Steps this script cannot do by itself (no terminal for sudo, App Store not signed in, ...)
# are recorded here and printed together at the end, so nothing silently stays undone.
manual_steps=()
manual() { manual_steps+=("$1"); echo "    manual: $1"; }

echo "==> Homebrew packages"
brew update
brew bundle --file=Brewfile

echo "==> App Store apps"
# App Store entries live in lib.sh (`each_mas_app`), not `mas` lines in the Brewfile: a failed
# mas there makes brew bundle exit non-zero and aborts the whole run. A missing app is offered as
# a `mas install` (needs a signed-in App Store and sudo) or as a link to click; no terminal
# means the link goes to the manual steps.
mas_installed="$(mas list 2>/dev/null || true)"
mas_app() {
  local id=$1 name=$2 url="https://apps.apple.com/app/id$1" yn=""
  if grep -Eq "^[[:space:]]*$id " <<< "$mas_installed"; then echo "    $name"; return; fi
  if [ -t 0 ]; then
    read -rp "    $name is missing. Install it now with mas (needs sudo)? [y/N] " yn
    if [[ "$yn" =~ ^[Yy] ]] && sudo mas install "$id"; then echo "    installed $name"; return; fi
  fi
  manual "install $name from the App Store: $url   (or: sudo mas install $id)"
}
each_mas_app

if [ -d /Applications/Xcode.app ]; then
  if [ "$(xcode-select -p 2>/dev/null || true)" != "$XCODE_DEV" ]; then
    if [ -t 0 ]; then sudo xcode-select -s "$XCODE_DEV"; echo "    xcode-select now points at Xcode.app"
    else manual "sudo xcode-select -s $XCODE_DEV"; fi
  fi
  # -runFirstLaunch accepts the license and installs the extra components; the check is its guard.
  if ! "$XCODE_DEV/usr/bin/xcodebuild" -checkFirstLaunchStatus >/dev/null 2>&1; then
    if [ -t 0 ]; then sudo "$XCODE_DEV/usr/bin/xcodebuild" -runFirstLaunch; echo "    first launch done"
    else manual "sudo $XCODE_DEV/usr/bin/xcodebuild -runFirstLaunch"; fi
  fi
  echo "    $(xcode_version)"
fi

echo "==> Go (official pkg from go.dev, Apple silicon only)"
if [ -x /usr/local/go/bin/go ]; then
  echo "    $(/usr/local/go/bin/go version)"
elif [ "$(uname -m)" != "arm64" ]; then
  manual "install Go manually (only Apple silicon pkg is automated): https://go.dev/dl/"
elif [ ! -t 0 ]; then
  manual "install Go (Apple silicon pkg from https://go.dev/dl/) and re-run ./bootstrap_mac.sh"
else
  tmp_dir="$(mktemp -d)"
  trap 'rm -rf "$tmp_dir"' EXIT
  ver_text="$(curl -fsSL 'https://go.dev/VERSION?m=text')"
  ver="${ver_text%%$'\n'*}"
  ver="${ver%$'\r'}"
  pkg="$tmp_dir/$ver.darwin-arm64.pkg"
  curl -fsSL "https://go.dev/dl/$ver.darwin-arm64.pkg" -o "$pkg"
  sudo installer -pkg "$pkg" -target /
  rm -rf "$tmp_dir"
  trap - EXIT
  echo "    installed $ver to /usr/local/go"
fi

echo "==> Dotfiles (home/<tool>/ mirrors \$HOME, linked file by file with stow)"
stow_dotfiles

echo "==> Git identity"
if [ -z "$(git config --global --includes user.email || true)" ]; then
  if [ -t 0 ]; then
    read -rp "    Git name:  " git_name
    read -rp "    Git email: " git_email
    git config --file "$HOME/.gitconfig.local" user.name "$git_name"
    git config --file "$HOME/.gitconfig.local" user.email "$git_email"
    echo "    written to ~/.gitconfig.local"
  else
    manual "git config --file ~/.gitconfig.local user.name 'Your Name' && git config --file ~/.gitconfig.local user.email you@example.com"
  fi
else
  echo "    $(git config --global --includes user.name) <$(git config --global --includes user.email)>"
fi

echo "==> Claude Code MCP servers"
./mcp.sh

echo "==> macOS defaults"
./macos.sh

# Silent when satisfied. doctor.sh checks the same conditions via lib.sh.
if iterm_bad_font >/dev/null; then
  manual "select JetBrainsMono Nerd Font in iTerm2 > Settings > Profiles > Text (Starship prompt icons)"
fi
if tmux_stale_prefix; then
  manual "tmux server runs with an old config: tmux source-file ~/.tmux.conf   (or tmux kill-server, ends all sessions)"
fi

if [ ${#manual_steps[@]} -gt 0 ]; then
  echo "==> Manual steps (this script could not do these; run them, then re-run ./bootstrap_mac.sh)"
  for s in "${manual_steps[@]}"; do echo "    - $s"; done
fi

echo "Done. Open a new terminal (or: exec zsh). Some macOS settings apply after logout."
