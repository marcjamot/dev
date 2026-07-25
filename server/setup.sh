#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
USER_NAME="$(id -un)"
GO_VERSION="1.26.5"
NVM_VERSION="0.40.6"
START="# >>> dev-server >>>"
END="# <<< dev-server <<<"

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
  tmp="$(mktemp)"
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

check_host() {
  [[ -r /etc/os-release ]] || fail "cannot identify the operating system"
  # shellcheck disable=SC1091
  . /etc/os-release
  [[ "${ID:-}" == ubuntu && "${VERSION_ID:-}" == 24.04 ]] ||
    fail "Ubuntu 24.04 is required"
  [[ "$EUID" -ne 0 ]] || fail "run as your normal user"
  command -v sudo >/dev/null || fail "sudo is required"
}

install_apt_packages() {
  local package
  local -a packages=()

  while IFS= read -r package || [[ -n "$package" ]]; do
    [[ "$package" =~ ^[[:space:]]*(#|$) ]] || packages+=("$package")
  done <"$ROOT/packages.txt"

  log "Installing APT packages"
  sudo apt-get update
  sudo env DEBIAN_FRONTEND=noninteractive \
    apt-get install -y "${packages[@]}"
}

install_config() {
  local dir="$HOME/.config/dev-server"

  mkdir -p "$dir" "$HOME/.local/bin"
  install -m 0644 "$ROOT/bashrc" "$dir/bashrc"
  add_source "$HOME/.bashrc" "$dir/bashrc"

  ln -sf "$(command -v batcat)" "$HOME/.local/bin/bat"
  ln -sf "$(command -v fdfind)" "$HOME/.local/bin/fd"
}

install_docker() {
  local key=/etc/apt/keyrings/docker.asc
  local source=/etc/apt/sources.list.d/docker.sources
  local package
  local -a conflicts=()

  for package in docker.io docker-compose docker-compose-v2 docker-doc \
    podman-docker containerd runc; do
    dpkg-query -W -f='${db:Status-Abbrev}' "$package" 2>/dev/null |
      grep -q '^ii' && conflicts+=("$package")
  done

  if ((${#conflicts[@]})); then
    log "Removing conflicting Docker packages"
    sudo apt-get remove -y "${conflicts[@]}"
  fi

  if [[ ! -f "$key" ]]; then
    log "Adding Docker signing key"
    sudo install -m 0755 -d /etc/apt/keyrings
    sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o "$key"
    sudo chmod a+r "$key"
  fi

  if [[ ! -f "$source" ]]; then
    log "Adding Docker repository"
    {
      printf 'Types: deb\n'
      printf 'URIs: https://download.docker.com/linux/ubuntu\n'
      printf 'Suites: noble\n'
      printf 'Components: stable\n'
      printf 'Architectures: %s\n' "$(dpkg --print-architecture)"
      printf 'Signed-By: %s\n' "$key"
    } | sudo tee "$source" >/dev/null
  fi

  sudo apt-get update
  sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y \
    docker-ce docker-ce-cli containerd.io \
    docker-buildx-plugin docker-compose-plugin
  sudo systemctl enable --now docker.service

  if ! id -nG "$USER_NAME" | tr ' ' '\n' | grep -Fxq docker; then
    sudo usermod -aG docker "$USER_NAME"
    ADDED_DOCKER_GROUP=1
  fi
}

install_go() {
  local arch archive checksum

  if [[ "$(/usr/local/go/bin/go version 2>/dev/null || true)" == \
    *" go$GO_VERSION "* ]]; then
    return
  fi

  case "$(uname -m)" in
    x86_64)
      arch=amd64
      checksum=5c2c3b16caefa1d968a94c1daca04a7ca301a496d9b086e17ad77bb81393f053
      ;;
    aarch64 | arm64)
      arch=arm64
      checksum=fe4789e92b1f33358680864bbe8704289e7bb5fc207d80623c308935bd696d49
      ;;
    *) fail "unsupported Go architecture: $(uname -m)" ;;
  esac

  log "Installing Go $GO_VERSION"
  archive="$(mktemp)"
  curl -fsSL "https://go.dev/dl/go$GO_VERSION.linux-$arch.tar.gz" \
    -o "$archive"
  printf '%s  %s\n' "$checksum" "$archive" | sha256sum -c -
  sudo rm -rf /usr/local/go
  sudo tar -C /usr/local -xzf "$archive"
  rm -f "$archive"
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

install_uv() {
  export PATH="$HOME/.local/bin:$PATH"

  if ! command -v uv >/dev/null 2>&1; then
    log "Installing uv"
    curl -LsSf https://astral.sh/uv/install.sh |
      UV_NO_MODIFY_PATH=1 sh
  fi

  log "Ensuring Python 3.11, 3.12, and 3.13"
  uv python install 3.11 3.12 3.13
}

main() {
  (($# == 0)) || fail "no arguments expected"
  check_host
  sudo -v

  install_apt_packages
  install_config
  install_docker
  install_go
  install_rust
  install_node
  install_uv

  sudo systemctl enable --now unattended-upgrades.service
  mkdir -p "$HOME/workspace"/{src,data,tmp}
  chmod 700 "$HOME/workspace/data"

  log "Done."
  [[ "${ADDED_DOCKER_GROUP:-0}" == 0 ]] ||
    log "Sign out and back in to use Docker."
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
