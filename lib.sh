# Shared App Store list, environment checks, and stow helper for bootstrap_mac.sh and doctor.sh.

XCODE_DEV="/Applications/Xcode.app/Contents/Developer"

xcode_version() {
  local ver
  ver="$("$XCODE_DEV/usr/bin/xcodebuild" -version 2>/dev/null || true)"
  printf '%s\n' "${ver%%$'\n'*}"
}

# Callers define `mas_app <id> <name>` before invoking `each_mas_app`.
each_mas_app() {
  mas_app 497799835 "Xcode"
  mas_app 937984704 "Amphetamine"
  mas_app 899247664 "TestFlight"
  mas_app 1475387142 "Tailscale"
  mas_app 1450874784 "Transporter"
}

iterm_bad_font() {
  local font
  font="$(defaults export com.googlecode.iterm2 - 2>/dev/null | plutil -extract 'New Bookmarks.0.Normal Font' raw -o - - 2>/dev/null || true)"
  if [ -n "$font" ] && [[ "$font" != *JetBrainsMono* ]]; then
    printf '%s\n' "$font"
    return 0
  fi
  return 1
}

tmux_stale_prefix() {
  local want
  tmux ls >/dev/null 2>&1 || return 1
  want="$(awk '$1=="set" && $2=="-g" && $3=="prefix" {print $4}' ~/.tmux.conf 2>/dev/null || true)"
  [ -n "$want" ] && [ "$(tmux show -gv prefix 2>/dev/null || true)" != "$want" ]
}

stow_dotfiles() {
  local pkgs=() d repo_home ts f rel pkg acc dst link_target
  local parts
  for d in home/*/; do [ -d "$d" ] && pkgs+=("$(basename "$d")"); done
  [ ${#pkgs[@]} -gt 0 ] || return 0
  # Walk each target path from $HOME down. Anything on the way that stow does not own would make
  # it refuse, so move it aside (.bak). A directory link of ours from an older run is removed so
  # stow can recreate it unfolded.
  repo_home="$(pwd -P)/home"
  ts=$(date +%s)
  while IFS= read -r f; do
    rel="${f#home/*/}"; pkg="${f#home/}"; pkg="${pkg%%/*}"
    IFS=/ read -ra parts <<< "$rel"; acc=""
    for part in "${parts[@]}"; do
      acc="${acc:+$acc/}$part"; dst="$HOME/$acc"
      if [ -L "$dst" ]; then
        link_target="$(readlink "$dst")"
        if [[ "$link_target" != /* ]] && [ "$dst" -ef "$repo_home/$pkg/$acc" ]; then
          [ "$acc" = "$rel" ] || { rm "$dst"; echo "    unfolding $dst"; }
        else
          echo "    removed foreign link $dst -> $link_target"; rm "$dst"
        fi
        break
      elif [ -e "$dst" ] && [ ! -d "$dst" ]; then
        mv "$dst" "$dst.bak.$ts"; echo "    backed up existing $dst"; break
      elif [ ! -e "$dst" ]; then break
      fi
    done
  done < <(find home -mindepth 2 -type f)
  # --no-folding: never link a directory itself, so ~/.claude and friends stay real directories
  # and their runtime state stays out of the repo. --restow: drop links to files removed from repo.
  # No "--" before the package list: stow 2.4 drops everything after it.
  stow --dir=home --target="$HOME" --restow --no-folding "${pkgs[@]}"
  echo "    linked: ${pkgs[*]}"
}
