# wsl-bootstrap

Idempotent bootstrapper for **Ubuntu** and **Debian** (and derivatives) running either inside **WSL2** or on **dedicated Linux machines / VMs**. Sets a permanent hostname (`/etc/wsl.conf` on WSL2, `hostnamectl` + `/etc/hosts` on bare-metal/VMs), installs essential CLI tooling, and lets you select from modern developer, AI coding, and IoT/microcontroller tools — always resolving **live upstream latest versions** instead of stale distro packages.

## Quick Start (WSL2, Dedicated Linux, or VM)

```bash
git clone https://github.com/seamus369/wsl-bootstrap.git
cd wsl-bootstrap
./bootstrap.sh
```

Or if `git` isn't installed yet on a minimal image, run directly via `curl`:

```bash
curl -fsSL https://raw.githubusercontent.com/seamus369/wsl-bootstrap/main/bootstrap.sh -o bootstrap.sh
bash bootstrap.sh
```

> **Applying hostname & systemd:** After the script finishes, `/etc/wsl.conf` changes take effect once the WSL instance restarts (the script can optionally trigger `wsl.exe --terminate <distro>` for you at the end, or you can reopen after running `wsl --terminate <distro>`).

## Presets & CLI Flags

| Flag | Description |
| :--- | :--- |
| `--hostname <name>` | Set permanent hostname (`a-z`, `0-9`, hyphens, max 63 chars) |
| `--preset opencode` | Default: Base CLI, `gh`, Git identity, OpenCode, `fnm` + Node LTS, `pnpm`, `uv` + Python |
| `--preset iot` | OpenCode essentials + IoT core (PlatformIO, Arduino CLI, MicroPython, Serial probes, Mosquitto MQTT, Network diagnostics) |
| `--preset ai-full` | OpenCode, Claude Code, Codex CLI, Gemini CLI, Node LTS, `pnpm`, `bun`, `uv`, Neovim, `lazygit` |
| `--preset minimal` | Permanent hostname, `/etc/wsl.conf`, and core `apt` base tools only |
| `--preset all` / `--all` | All modules including ESP-IDF & Network tools (skips UFW/IP rewrites on WSL2 and native Docker if Docker Desktop is active) |
| `--esp-idf-targets <t>` | Comma-separated ESP-IDF targets (default: `esp32,esp32s3,esp32c3,esp32c6`) |
| `--mqtt-port <port>` | Mosquitto MQTT broker port (default: `1883`) |
| `--mqtt-lan` | Bind MQTT broker to `0.0.0.0` for LAN/ESP32 devices (default: `127.0.0.1`) |
| `--mqtt-user <user>` | MQTT username for `password_file` authentication |
| `--mqtt-pass <pass>` | MQTT password (requires `--mqtt-user`) |
| `--net-iface <name>` | Network interface for IP config on Linux/VM (e.g. `eth0`, `ens33`) |
| `--net-mode <dhcp\|static>` | Configure interface with DHCP or static IP (Linux/VM only) |
| `--net-ip <cidr>` | Static IPv4 address with prefix (e.g. `192.168.1.50/24`) |
| `--net-gw <ip>` | Default IPv4 gateway (e.g. `192.168.1.1`) |
| `--net-dns <csv>` | Comma-separated DNS servers (e.g. `1.1.1.1,8.8.8.8`) |
| `--shell <bash\|zsh>` | Use `bash` or switch to `zsh` + Starship prompt |
| `--git-name` / `--git-email` | Set global Git identity |
| `-y`, `--yes` | Skip interactive menu and pre-flight confirmation |
| `--non-interactive` | Fail instead of prompting if required input is missing; implies `--yes` |
| `--dry-run` | Detect OS, query live upstream versions, print plan, and exit without changes |
| `--skip-upgrade` | Skip `apt-get upgrade -y` for fast re-runs (still runs `apt-get update`) |
| `-v`, `--version` | Print script version and exit |

## What It Does

1. **Auto-detects your environment** (`/etc/os-release` for Ubuntu/Debian derivatives, CPU arch `amd64`/`arm64`, WSL vs. native Linux/VM, `systemd` PID 1 state, and Docker Desktop presence).
2. **Permanently fixes hostname**:
   - **On WSL2**: Backs up and updates `/etc/wsl.conf` (`[boot] systemd=true`, `[network] hostname=<name>`, `generateHosts=false`, `[interop] enabled=true`, `appendWindowsPath=true`), plus `/etc/hostname` and `127.0.1.1 <name>` in `/etc/hosts`.
   - **On dedicated Linux / VMs**: Skips `/etc/wsl.conf`, keeps your current hostname as the default prompt, and updates `hostnamectl` + `/etc/hostname` + `/etc/hosts` if changed.
3. **Verifies live upstream versions first**: Queries GitHub Releases, npm registry, `nodejs.org`, and `download.docker.com` before installing, and shows a pre-flight summary for confirmation.
4. **Installs selected stacks cleanly**:
   - **Base**: `apt` upgrade, `curl`, `wget`, `git`, `jq`, `build-essential`, `ripgrep`, `fd-find` (`fd`), `fzf`, `tmux`, `tree`, `htop`, `gh` (via `cli.github.com`), Git identity defaults, plus optional `~/.ssh/id_ed25519` generation & `gh auth login --scopes workflow` (so pushing `.github/workflows` files works out of the box).
   - **AI Agents**: OpenCode v2 (`opencode.ai/v2/install`), Claude Code (`claude.ai/install.sh`), OpenAI Codex (`chatgpt.com/codex/install.sh`), Gemini CLI (`@google/gemini-cli@latest`).
   - **Runtimes & Tools**: `fnm` + Node.js LTS, `pnpm`, `bun`, `uv` + Python + `ruff`, native Docker Engine (`download.docker.com`), Neovim, `lazygit`, and optional Zsh + Starship.
   - **IoT & Microcontrollers** (Category 4 in the interactive hub):
     - PlatformIO Core CLI (`pio` via `get-platformio.py`)
     - Arduino CLI (official latest release + core index update)
     - MicroPython & Flashing (`esptool`, `mpremote`, `adafruit-ampy` via `uv tool`)
     - Serial Monitors & Debug Probes (`picocom`, `tio` when available, `openocd`, `dfu-util`, `usbutils`)
     - Full Espressif ESP-IDF SDK (`~/esp/esp-idf` latest release tag + `get_idf` shell alias)
     - Mosquitto MQTT Broker & Clients (`mosquitto`, `mosquitto_pub`/`mosquitto_sub`, `/etc/mosquitto/conf.d/99-bootstrap.conf`, local or LAN listener, optional `mosquitto_passwd` auth, UFW rule if enabled)
     - Automatic `dialout` / `plugdev` group setup + `99-platformio-udev.rules` whenever any hardware IoT option is selected.
   - **Network & Remote Access** (Category 5 in the interactive hub):
     - Network Diagnostics CLI (`nmap`, `mtr-tiny`, `iperf3`, `tcpdump`, `ethtool`, `bind9-dnsutils`/`dnsutils`, `net-tools`, `iproute2`, `whois`)
     - Tailscale Mesh VPN (official `pkgs.tailscale.com` apt repo + `tailscaled` enabled)
     - OpenSSH Server (`openssh-server` + `ssh` systemd service enabled)
     - UFW Firewall (Linux/VM only — default deny incoming, allow outgoing, allows OpenSSH & `tailscale0` when enabled; safely skipped on WSL2)
     - IP Address Settings (Linux/VM only — interactive or CLI DHCP/Static IP, gateway & DNS via Netplan, NetworkManager `nmcli`, or Debian `ifupdown` with backups; safely skipped on WSL2)
5. **Idempotent shell RC blocks & run logs**: Manages `~/.bashrc` and `~/.zshrc` inside `# >>> wsl-bootstrap >>>` markers so re-runs never duplicate `PATH` lines, and saves live run output to `~/.local/state/wsl-bootstrap/last-run.log`.

## What It Will Not Do (Boundaries)

- **No non-Debian/Ubuntu distros**: Rejects Alpine, Arch, Fedora, or openSUSE cleanly rather than guessing package managers.
- **No stored secrets or logins**: Never prompts for or persists API keys or OAuth tokens (`opencode`, `claude`, `gh auth login` stay interactive afterward).
- **No Windows-side files or launchers**: Does not modify Windows files or `%USERPROFILE%\.wslconfig`.
- **No Docker Desktop conflicts**: Detects active Docker Desktop WSL integration and avoids installing a conflicting native `docker-ce` daemon by default.
- **No SSH key / dotfile clobbering**: Never overwrites `~/.ssh` keys or custom user configurations outside the managed RC block.
- **No GUI / GPU drivers**: Does not install X11/Wayland desktop apps or CUDA toolkits.
