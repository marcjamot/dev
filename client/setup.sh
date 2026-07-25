#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NVM_VERSION="0.40.6"
START="# >>> dev-client >>>"
END="# <<< dev-client <<<"
SET_SHELL=0

log() {
  printf '==> %s\n' "$*"
}

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

add_source() {
  local file="$1" source="$2" tmp

  touch "$file"
  tmp="$(mktemp "${TMPDIR:-/tmp}/dev-client.XXXXXX")"
  awk -v start="$START" -v end="$END" '
    $0 == start { skip = 1; next }
    $0 == end { skip = 0; next }
    !skip { print }
  ' "$file" >"$tmp"

  {
    cat "$tmp"
    printf '\n%s\n' "$START"
    printf '[ -r "%s" ] && . "%s"\n' "$source" "$source"
    printf '%s\n' "$END"
  } >"$file"
  rm -f "$tmp"
}

install_brew() {
  command -v brew >/dev/null 2>&1 && return

  log "Installing Homebrew"
  NONINTERACTIVE=1 /bin/bash -c \
    "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  else
    fail "Homebrew was not installed"
  fi
}

install_config() {
  local dir="$HOME/.config/dev-client"

  mkdir -p "$dir"
  install -m 0644 "$ROOT/bashrc" "$dir/bashrc"
  printf 'eval "$(%q shellenv)"\n' "$(command -v brew)" >"$dir/brew.sh"

  add_source "$HOME/.bashrc" "$dir/bashrc"
  add_source "$HOME/.bash_profile" "$dir/profile.sh"

  {
    printf '[ -r "%s/brew.sh" ] && . "%s/brew.sh"\n' "$dir" "$dir"
    printf '[ -r "%s" ] && . "%s"\n' "$HOME/.bashrc" "$HOME/.bashrc"
  } >"$dir/profile.sh"
}

install_rust() {
  if [[ ! -x "$HOME/.cargo/bin/rustup" ]]; then
    log "Installing Rust"
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs |
      sh -s -- -y
  fi

  # shellcheck disable=SC1091
  . "$HOME/.cargo/env"
}

install_node() {
  export NVM_DIR="$HOME/.nvm"

  if [[ ! -s "$NVM_DIR/nvm.sh" ]]; then
    log "Installing nvm $NVM_VERSION"
    curl -fsSL \
      "https://raw.githubusercontent.com/nvm-sh/nvm/v$NVM_VERSION/install.sh" |
      PROFILE=/dev/null bash
  fi

  # shellcheck disable=SC1090
  . "$NVM_DIR/nvm.sh"
  log "Ensuring Node.js LTS"
  nvm install --lts
  nvm alias default 'lts/*'
}

set_login_shell() {
  local shell
  shell="$(brew --prefix)/bin/bash"

  grep -Fxq "$shell" /etc/shells ||
    printf '%s\n' "$shell" | sudo tee -a /etc/shells >/dev/null
  [[ "$SHELL" == "$shell" ]] || chsh -s "$shell"
}

main() {
  while (($#)); do
    case "$1" in
      --login-shell) SET_SHELL=1 ;;
      -h | --help)
        printf 'Usage: %s [--login-shell]\n' "$0"
        exit
        ;;
      *) fail "unknown option: $1" ;;
    esac
    shift
  done

  [[ "$(uname -s)" == Darwin ]] || fail "macOS is required"
  [[ "$EUID" -ne 0 ]] || fail "run as your normal user"

  if ! xcode-select -p >/dev/null 2>&1; then
    xcode-select --install
    fail "finish the Command Line Tools install, then run this again"
  fi

  install_brew
  log "Installing packages"
  brew bundle install --file="$ROOT/Brewfile"
  install_config
  install_rust
  install_node
  ((SET_SHELL == 0)) || set_login_shell
  log "Done. Open a new terminal."
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
