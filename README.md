# Development environment

Bootstrap scripts for a disposable Mac client and an Ubuntu 24.04 development
server.

```text
client/
├── Brewfile
├── bashrc
└── setup.sh

server/
├── bashrc
├── packages.txt
└── setup.sh
```

## Mac client

Run as the normal macOS user:

```bash
./client/setup.sh
```

The script installs Apple's Command Line Tools, Homebrew, packages from the
`Brewfile`, and the client Bash configuration. This includes Ghostty, VS Code,
OrbStack, `uv`, and `ruff`. Rust is installed through `rustup`; Node.js LTS is
installed through `nvm`. Existing shell files are kept.

Open OrbStack once after installation to finish its setup.

Homebrew Bash can be set as the login shell:

```bash
./client/setup.sh --login-shell
```

## Ubuntu server

Run as the normal development user with `sudo` access:

```bash
./server/setup.sh
```

The server setup installs:

- APT packages from `server/packages.txt`
- Docker CE from Docker's repository
- Go 1.26.5 from the official binary archive
- Rust through `rustup`
- Node.js LTS through `nvm`
- `uv` with Python 3.11, 3.12, and 3.13

Ubuntu's system Python is left unchanged. Development work belongs under
`~/workspace`, with source checkouts in `~/workspace/src`.

The script can be run again after package or configuration changes. A new login
is required after the user is first added to the `docker` group.
