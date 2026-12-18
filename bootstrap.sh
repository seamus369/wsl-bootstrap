#!/usr/bin/env bash
# wsl-bootstrap: Idempotent Ubuntu/Debian WSL2 developer bootstrapper.
# Configures permanent hostname (/etc/wsl.conf + /etc/hosts), systemd,
# base CLI tools, and selectable dev/AI stacks using live upstream versions.

set -Eeuo pipefail

SCRIPT_VERSION="1.0.0"

# ----------------------------- Defaults & Flags -----------------------------
HOSTNAME_ARG=""
PRESET=""
NON_INTERACTIVE=0
AUTO_YES=0
DRY_RUN=0
SKIP_UPGRADE=0
NO_COLOR_FLAG=0
LOG_FILE="${HOME}/.local/state/wsl-bootstrap/last-run.log"
LOGGING_ACTIVE=0

# Optional configuration flags
GIT_NAME_ARG=""
GIT_EMAIL_ARG=""
SHELL_CHOICE="" # bash | zsh
ESP_IDF_TARGETS="esp32,esp32s3,esp32c3,esp32c6"

# Module selection flags (1 = selected, 0 = unselected)
OPT_BASE_EXTRAS=1      # ripgrep, fd-find, fzf, tree, htop, unzip, tmux
OPT_GH_CLI=1           # GitHub CLI via official cli.github.com apt repo
OPT_GIT_CONFIG=1       # Interactive Git user.name / user.email / defaults
OPT_ZSH_STARSHIP=0     # Zsh + Starship prompt

OPT_OPENCODE=1         # OpenCode CLI (v2)
OPT_CLAUDE_CODE=0      # Claude Code CLI
OPT_CODEX_CLI=0        # OpenAI Codex CLI
OPT_GEMINI_CLI=0       # Google Gemini CLI (requires Node/npm)

OPT_NODE_FNM=1         # fnm + latest Node.js LTS
OPT_PNPM=1             # pnpm standalone
OPT_BUN=0              # bun runtime

OPT_UV_PYTHON=1        # uv + latest managed Python + ruff
OPT_DOCKER=0           # Native Docker Engine via download.docker.com
OPT_NEOVIM=0           # Neovim latest release tarball (/opt/nvim)
OPT_LAZYGIT=0          # lazygit latest GitHub release

# IoT & Microcontroller modules
OPT_IOT_PLATFORMIO=0   # PlatformIO Core CLI (pio)
OPT_IOT_ARDUINO=0      # Arduino CLI (latest official release)
OPT_IOT_MICROPYTHON=0  # MicroPython / flashing tools (esptool, mpremote, adafruit-ampy via uv)
OPT_IOT_SERIAL=0       # Serial monitors & debug probes (picocom, tio, openocd, dfu-util)
OPT_IOT_ESP_IDF=0      # Full Espressif ESP-IDF SDK (~/esp/esp-idf)
OPT_IOT_MQTT=0         # Eclipse Mosquitto MQTT broker + CLI clients
MQTT_PORT="1883"
MQTT_BIND_MODE=""      # local | lan
MQTT_USER_ARG=""
MQTT_PASS_ARG=""

# Network & Remote Access modules
OPT_NET_DIAG=0         # nmap, mtr-tiny, iperf3, tcpdump, ethtool, dnsutils, net-tools, iproute2
OPT_NET_TAILSCALE=0    # Tailscale mesh VPN (pkgs.tailscale.com)
OPT_NET_SSH_SERVER=0   # OpenSSH Server (openssh-server + systemd enable)
OPT_NET_UFW=0          # UFW firewall (bare-metal/VM only)
OPT_NET_IP_CONFIG=0    # Static/DHCP IP & DNS config (bare-metal/VM only)
NET_IFACE_ARG=""
NET_MODE_ARG=""        # dhcp | static
NET_IP_ARG=""          # CIDR e.g. 192.168.1.50/24
NET_GW_ARG=""          # IPv4 gateway
NET_DNS_ARG=""         # Comma-separated DNS servers

# Runtime-detected system facts
DISTRO_ID=""
DISTRO_ID_LIKE=""
DISTRO_PRETTY=""
DISTRO_CODENAME=""
ARCH_RAW=""
DPKG_ARCH=""
TAR_ARCH=""
IS_WSL=0
WSL_DISTRO="${WSL_DISTRO_NAME:-}"
CURRENT_HOSTNAME=""
PID1_COMM=""
DOCKER_DESKTOP_ACTIVE=0
TARGET_HOSTNAME=""
HAS_IPV6=0
DOCKER_CODENAME=""

# Live-resolved upstream versions
VER_OPENCODE="latest"
VER_CLAUDE="latest"
VER_CODEX="latest"
VER_GEMINI="latest"
VER_FNM="latest"
VER_NODE_LTS="lts/*"
VER_PNPM="latest"
VER_BUN="latest"
VER_UV="latest"
VER_RUFF="latest"
VER_GH="latest"
VER_NEOVIM="latest"
VER_LAZYGIT="latest"
VER_STARSHIP="latest"
VER_PLATFORMIO="latest"
VER_ARDUINO_CLI="latest"
VER_ESPTOOL="latest"
VER_MPREMOTE="latest"
VER_ESP_IDF="latest"
VER_TAILSCALE="latest"
TAILSCALE_REPO_OK=1
DOCKER_REPO_OK=1
OPT_PRESET_VARS=(
  OPT_BASE_EXTRAS OPT_GH_CLI OPT_GIT_CONFIG OPT_ZSH_STARSHIP
  OPT_OPENCODE OPT_CLAUDE_CODE OPT_CODEX_CLI OPT_GEMINI_CLI
  OPT_NODE_FNM OPT_PNPM OPT_BUN OPT_UV_PYTHON OPT_DOCKER OPT_NEOVIM OPT_LAZYGIT
  OPT_IOT_PLATFORMIO OPT_IOT_ARDUINO OPT_IOT_MICROPYTHON OPT_IOT_SERIAL OPT_IOT_ESP_IDF OPT_IOT_MQTT
  OPT_NET_DIAG OPT_NET_TAILSCALE OPT_NET_SSH_SERVER OPT_NET_UFW OPT_NET_IP_CONFIG
)

# ----------------------------- Terminal Styling -----------------------------
setup_colors() {
  if [[ "$NO_COLOR_FLAG" -eq 1 || ! -t 1 || -n "${NO_COLOR:-}" ]]; then
    C_RESET="" C_BOLD="" C_DIM="" C_RED="" C_GREEN="" C_YELLOW="" C_BLUE="" C_CYAN=""
  else
    C_RESET=$'\033[0m'
    C_BOLD=$'\033[1m'
    C_DIM=$'\033[2m'
    C_RED=$'\033[31m'
    C_GREEN=$'\033[32m'
    C_YELLOW=$'\033[33m'
    C_BLUE=$'\033[34m'
    C_CYAN=$'\033[36m'
  fi
}

log_info()    { printf "%s[INFO]%s %s\n"  "$C_BLUE"   "$C_RESET" "$*"; }
log_ok()      { printf "%s[OK]%s   %s\n"  "$C_GREEN"  "$C_RESET" "$*"; }
log_warn()    { printf "%s[WARN]%s %s\n"  "$C_YELLOW" "$C_RESET" "$*" >&2; }
log_err()     { printf "%s[ERR]%s  %s\n"  "$C_RED"    "$C_RESET" "$*" >&2; }
log_step()    { printf "\n%s==> %s%s\n" "$C_BOLD$C_CYAN" "$*" "$C_RESET"; }

die() {
  log_err "$*"
  exit 1
}

trap 'log_err "Bootstrap failed on line $LINENO (exit code $?)"' ERR

# ----------------------------- Usage & Arg Parse ----------------------------
usage() {
  cat <<'EOF'
wsl-bootstrap — Ubuntu/Debian WSL2 & Linux/VM hostname & dev environment setup

Usage:
  bash bootstrap.sh [OPTIONS]

Options:
  --hostname <name>      Set permanent WSL hostname (RFC 1123: a-z, 0-9, hyphens)
  --preset <name>        Apply a selection preset:
                           opencode   (Default: Base CLI, gh, Git identity, OpenCode, Node LTS, pnpm, uv)
                           iot        (OpenCode + IoT core: PlatformIO, Arduino CLI, MicroPython, Serial probes)
                           ai-full    (All AI CLIs: OpenCode, Claude, Codex, Gemini + Node, Bun, uv)
                           minimal    (Hostname + /etc/wsl.conf + base CLI only)
                           all        (Enable all modules except Docker if Docker Desktop is active)
  --all                  Shorthand for --preset all
  --shell <bash|zsh>     Set default shell preference (zsh installs Zsh + Starship)
  --git-name <name>      Configure git user.name
  --git-email <email>    Configure git user.email
  --esp-idf-targets <t>  Comma-separated ESP-IDF chip targets (default: esp32,esp32s3,esp32c3,esp32c6)
  --mqtt-port <port>     Mosquitto MQTT broker port (default: 1883)
  --mqtt-lan             Bind MQTT broker to 0.0.0.0 for LAN/ESP32 devices (default: 127.0.0.1)
  --mqtt-user <user>     MQTT username for password_file authentication
  --mqtt-pass <pass>     MQTT password (requires --mqtt-user)
  --net-iface <name>     Network interface for IP config on Linux/VM (e.g. eth0, ens33)
  --net-mode <dhcp|static> Configure interface with DHCP or static IP (Linux/VM only)
  --net-ip <cidr>        Static IPv4 address with prefix (e.g. 192.168.1.50/24)
  --net-gw <ip>          Default IPv4 gateway (e.g. 192.168.1.1)
  --net-dns <csv>        Comma-separated DNS servers (e.g. 1.1.1.1,8.8.8.8)
  -y, --yes              Skip interactive prompts and pre-flight confirmation
  --non-interactive      Fail instead of prompting if required input is missing; implies --yes
  --dry-run              Detect system, resolve live versions, print plan, and exit without changes
  --skip-upgrade         Skip 'apt-get upgrade -y' for faster re-runs (still runs apt-get update)
  --no-color             Disable ANSI color output
  -v, --version          Print script version and exit
  -h, --help             Show this help message
EOF
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --hostname)
        [[ $# -ge 2 ]] || die "--hostname requires a value"
        HOSTNAME_ARG="$2"; shift 2 ;;
      --preset)
        [[ $# -ge 2 ]] || die "--preset requires a value"
        PRESET="$2"; shift 2 ;;
      --all)
        PRESET="all"; shift ;;
      --shell)
        [[ $# -ge 2 ]] || die "--shell requires bash or zsh"
        SHELL_CHOICE="$2"; shift 2 ;;
      --git-name)
        [[ $# -ge 2 ]] || die "--git-name requires a value"
        GIT_NAME_ARG="$2"; OPT_GIT_CONFIG=1; shift 2 ;;
      --git-email)
        [[ $# -ge 2 ]] || die "--git-email requires a value"
        GIT_EMAIL_ARG="$2"; OPT_GIT_CONFIG=1; shift 2 ;;
      --esp-idf-targets)
        [[ $# -ge 2 ]] || die "--esp-idf-targets requires a value"
        ESP_IDF_TARGETS="$2"; OPT_IOT_ESP_IDF=1; shift 2 ;;
      --mqtt-port)
        [[ $# -ge 2 ]] || die "--mqtt-port requires a port number"
        MQTT_PORT="$2"; OPT_IOT_MQTT=1; shift 2 ;;
      --mqtt-lan)
        MQTT_BIND_MODE="lan"; OPT_IOT_MQTT=1; shift ;;
      --mqtt-user)
        [[ $# -ge 2 ]] || die "--mqtt-user requires a value"
        MQTT_USER_ARG="$2"; OPT_IOT_MQTT=1; shift 2 ;;
      --mqtt-pass)
        [[ $# -ge 2 ]] || die "--mqtt-pass requires a value"
        MQTT_PASS_ARG="$2"; OPT_IOT_MQTT=1; shift 2 ;;
      --net-iface)
        [[ $# -ge 2 ]] || die "--net-iface requires a value"
        NET_IFACE_ARG="$2"; OPT_NET_IP_CONFIG=1; shift 2 ;;
      --net-mode)
        [[ $# -ge 2 ]] || die "--net-mode requires dhcp or static"
        NET_MODE_ARG="$2"; OPT_NET_IP_CONFIG=1; shift 2 ;;
      --net-ip)
        [[ $# -ge 2 ]] || die "--net-ip requires a CIDR value (e.g. 192.168.1.50/24)"
        NET_IP_ARG="$2"; OPT_NET_IP_CONFIG=1; shift 2 ;;
      --net-gw)
        [[ $# -ge 2 ]] || die "--net-gw requires an IPv4 gateway"
        NET_GW_ARG="$2"; OPT_NET_IP_CONFIG=1; shift 2 ;;
      --net-dns)
        [[ $# -ge 2 ]] || die "--net-dns requires comma-separated IPv4 servers"
        NET_DNS_ARG="$2"; OPT_NET_IP_CONFIG=1; shift 2 ;;
      -y|--yes)
        AUTO_YES=1; shift ;;
      --non-interactive)
        NON_INTERACTIVE=1; AUTO_YES=1; shift ;;
      --dry-run)
        DRY_RUN=1; shift ;;
      --skip-upgrade)
        SKIP_UPGRADE=1; shift ;;
      --allow-non-wsl)
        shift ;;
      --no-color)
        NO_COLOR_FLAG=1; shift ;;
      -v|--version)
        printf "wsl-bootstrap %s\n" "$SCRIPT_VERSION"; exit 0 ;;
      -h|--help)
        usage; exit 0 ;;
      *)
        die "Unknown option: $1 (use --help for usage)" ;;
    esac
  done
}

reset_all_options() {
  local var
  for var in "${OPT_PRESET_VARS[@]}"; do
    printf -v "$var" "0"
  done
}

apply_preset() {
  case "$PRESET" in
    "") ;;
    opencode)
      reset_all_options
      OPT_BASE_EXTRAS=1; OPT_GH_CLI=1; OPT_GIT_CONFIG=1
      OPT_OPENCODE=1; OPT_NODE_FNM=1; OPT_PNPM=1; OPT_UV_PYTHON=1
      ;;
    iot)
      reset_all_options
      OPT_BASE_EXTRAS=1; OPT_GH_CLI=1; OPT_GIT_CONFIG=1
      OPT_OPENCODE=1; OPT_NODE_FNM=1; OPT_PNPM=1; OPT_UV_PYTHON=1
      OPT_IOT_PLATFORMIO=1; OPT_IOT_ARDUINO=1; OPT_IOT_MICROPYTHON=1; OPT_IOT_SERIAL=1; OPT_IOT_MQTT=1
      OPT_NET_DIAG=1
      ;;
    ai-full)
      reset_all_options
      OPT_BASE_EXTRAS=1; OPT_GH_CLI=1; OPT_GIT_CONFIG=1
      OPT_OPENCODE=1; OPT_CLAUDE_CODE=1; OPT_CODEX_CLI=1; OPT_GEMINI_CLI=1
      OPT_NODE_FNM=1; OPT_PNPM=1; OPT_BUN=1
      OPT_UV_PYTHON=1; OPT_NEOVIM=1; OPT_LAZYGIT=1
      ;;
    minimal)
      reset_all_options
      OPT_BASE_EXTRAS=1
      ;;
    all)
      set_group_vars 1 "${OPT_PRESET_VARS[@]}"
      OPT_NET_IP_CONFIG=0
      [[ "$IS_WSL" -eq 1 ]] && OPT_NET_UFW=0
      [[ "$DOCKER_DESKTOP_ACTIVE" -eq 1 ]] && OPT_DOCKER=0
      ;;
    *)
      die "Unknown preset '$PRESET'. Expected: opencode, iot, ai-full, minimal, or all." ;;
  esac

  if [[ "$SHELL_CHOICE" == "zsh" ]]; then
    OPT_ZSH_STARSHIP=1
  elif [[ "$SHELL_CHOICE" == "bash" ]]; then
    OPT_ZSH_STARSHIP=0
  elif [[ -n "$SHELL_CHOICE" ]]; then
    die "Invalid --shell '$SHELL_CHOICE'. Expected bash or zsh."
  fi
}

# ----------------------------- Helpers & Checks -----------------------------
run_cmd() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf "  %s[dry-run]%s %s\n" "$C_DIM" "$C_RESET" "$*"
    return 0
  fi
  "$@"
}

run_sudo() {
  if [[ "$EUID" -eq 0 ]]; then
    run_cmd "$@"
  else
    run_cmd sudo "$@"
  fi
}

run_apt() {
  local -a extra_opts=(-o Acquire::Retries=3)
  if [[ "$HAS_IPV6" -eq 0 ]]; then
    extra_opts+=(-o Acquire::ForceIPv4=true)
  fi
  if [[ "${1:-}" == "install" || "${1:-}" == "upgrade" || "${1:-}" == "dist-upgrade" ]]; then
    extra_opts+=(-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf "  %s[dry-run]%s apt-get %s\n" "$C_DIM" "$C_RESET" "$*"
    return 0
  fi
  if [[ "$EUID" -eq 0 ]]; then
    DEBIAN_FRONTEND=noninteractive APT_LISTCHANGES_FRONTEND=none apt-get "${extra_opts[@]}" "$@"
  else
    sudo DEBIAN_FRONTEND=noninteractive APT_LISTCHANGES_FRONTEND=none apt-get "${extra_opts[@]}" "$@"
  fi
}

apt_upstream_family() {
  if [[ "$DISTRO_ID" == "ubuntu" ]] || [[ "$DISTRO_ID" != "debian" && "$DISTRO_ID_LIKE" == *ubuntu* ]]; then
    printf "ubuntu"
  else
    printf "debian"
  fi
}

run_tty() {
  if [[ "$LOGGING_ACTIVE" -eq 1 ]]; then
    "$@" >&3 2>&4
  else
    "$@"
  fi
}

require_non_root_user() {
  if [[ "$EUID" -eq 0 ]]; then
    log_warn "Running directly as root. User-level tools (opencode, fnm, uv) will install under /root."
    log_warn "If you have a normal Linux user, cancel and run as that user instead."
  fi
  if [[ "$EUID" -ne 0 ]] && ! command -v sudo >/dev/null 2>&1; then
    die "sudo is required to update system hostname config and install apt packages."
  fi
}

validate_hostname() {
  local h="$1"
  [[ -n "$h" ]] || return 1
  [[ ${#h} -le 63 ]] || return 1
  [[ "$h" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]] || return 1
  return 0
}

suggest_default_hostname() {
  local raw=""
  if [[ "$IS_WSL" -eq 1 ]]; then
    raw="${WSL_DISTRO:-${DISTRO_ID:-ubuntu}-dev}"
  else
    raw="${CURRENT_HOSTNAME:-${DISTRO_ID:-ubuntu}-dev}"
  fi
  # Lowercase, replace non-alnum with hyphens, collapse repeats, trim ends
  local cleaned
  cleaned="$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//')"
  if [[ -z "$cleaned" ]]; then
    cleaned="${DISTRO_ID:-linux}-dev"
  fi
  printf '%s' "${cleaned:0:63}"
}

detect_system() {
  log_step "Auto-detecting WSL & Linux system"

  [[ -r /etc/os-release ]] || die "Cannot read /etc/os-release; unsupported Linux environment."
  # shellcheck disable=SC1091
  source /etc/os-release

  DISTRO_ID="${ID:-unknown}"
  DISTRO_ID_LIKE="${ID_LIKE:-}"
  DISTRO_PRETTY="${PRETTY_NAME:-$DISTRO_ID}"
  if [[ "$DISTRO_ID" != "ubuntu" && "$DISTRO_ID_LIKE" == *ubuntu* && -n "${UBUNTU_CODENAME:-}" ]]; then
    DISTRO_CODENAME="$UBUNTU_CODENAME"
  else
    DISTRO_CODENAME="${VERSION_CODENAME:-${UBUNTU_CODENAME:-}}"
  fi

  if [[ -z "$DISTRO_CODENAME" ]] && command -v lsb_release >/dev/null 2>&1; then
    DISTRO_CODENAME="$(lsb_release -cs 2>/dev/null || true)"
  fi

  case "$DISTRO_ID" in
    ubuntu|debian|kali|linuxmint|pop) ;;
    *)
      if [[ "$DISTRO_ID_LIKE" != *ubuntu* && "$DISTRO_ID_LIKE" != *debian* ]]; then
        die "Unsupported distro '$DISTRO_PRETTY' ($DISTRO_ID). This bootstrap supports Ubuntu & Debian derivatives (apt-based)."
      fi
      ;;
  esac

  command -v apt-get >/dev/null 2>&1 || die "apt-get not found; cannot proceed."

  ARCH_RAW="$(uname -m)"
  case "$ARCH_RAW" in
    x86_64|amd64)
      DPKG_ARCH="amd64"
      TAR_ARCH="x86_64"
      ;;
    aarch64|arm64)
      DPKG_ARCH="arm64"
      TAR_ARCH="arm64"
      ;;
    *)
      die "Unsupported CPU architecture: $ARCH_RAW (expected x86_64 or arm64)" ;;
  esac

  CURRENT_HOSTNAME="$(hostname 2>/dev/null || cat /etc/hostname 2>/dev/null || echo 'unknown')"
  PID1_COMM="$(ps -p 1 -o comm= 2>/dev/null | tr -d ' ' || echo 'unknown')"

  if [[ -n "$WSL_DISTRO" ]] || grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; then
    IS_WSL=1
  else
    IS_WSL=0
  fi

  if command -v docker >/dev/null 2>&1; then
    local docker_path
    docker_path="$(command -v docker)"
    if [[ "$docker_path" == /mnt/* ]] || [[ -S /mnt/wsl/docker-desktop/shared-sockets/guest-services/docker.sock ]]; then
      DOCKER_DESKTOP_ACTIVE=1
    fi
  fi

  log_ok "Distro:   $DISTRO_PRETTY (codename: ${DISTRO_CODENAME:-unknown}, base: $DISTRO_ID)"
  log_ok "Arch:     $ARCH_RAW (dpkg: $DPKG_ARCH)"
  if [[ "$IS_WSL" -eq 1 ]]; then
    log_ok "Env:      WSL (${WSL_DISTRO:-unknown}) | Hostname: $CURRENT_HOSTNAME | PID 1: $PID1_COMM"
  else
    log_ok "Env:      Native Linux / VM | Hostname: $CURRENT_HOSTNAME | PID 1: $PID1_COMM"
  fi
  if [[ "$DOCKER_DESKTOP_ACTIVE" -eq 1 ]]; then
    log_warn "Docker Desktop WSL integration detected; native Docker Engine install is disabled by default to prevent conflicts."
  fi
}

# ----------------------------- Networking & Live Checks ---------------------
http_get() {
  local url="$1"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --connect-timeout 5 --max-time 12 "$url" 2>/dev/null
  elif command -v wget >/dev/null 2>&1; then
    wget -qO- --timeout=12 "$url" 2>/dev/null
  else
    return 1
  fi
}

http_head_ok() {
  local url="$1"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSIL --connect-timeout 5 --max-time 10 "$url" >/dev/null 2>&1
  elif command -v wget >/dev/null 2>&1; then
    wget -q --spider --timeout=10 "$url" >/dev/null 2>&1
  else
    return 1
  fi
}

github_latest_tag() {
  local repo="$1"
  local json
  json="$(http_get "https://api.github.com/repos/${repo}/releases/latest")" || return 1
  printf '%s' "$json" | sed -nE 's/.*"tag_name":[[:space:]]*"([^"]+)".*/\1/p' | head -n 1
}

npm_latest_version() {
  local pkg="$1"
  local encoded="${pkg//\//%2F}"
  local json
  json="$(http_get "https://registry.npmjs.org/${encoded}/latest")" || return 1
  printf '%s' "$json" | sed -nE 's/.*"version":[[:space:]]*"([^"]+)".*/\1/p' | head -n 1
}

pypi_latest_version() {
  local pkg="$1"
  local json
  json="$(http_get "https://pypi.org/pypi/${pkg}/json")" || return 1
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json,sys; print(json.load(sys.stdin)["info"]["version"])' <<<"$json" 2>/dev/null
  else
    printf '%s' "$json" | sed -nE 's/.*"info":\{[^}]*"version":[[:space:]]*"([^"]+)".*/\1/p' | head -n 1
  fi
}

any_iot_usb_selected() {
  [[ "$OPT_IOT_PLATFORMIO" -eq 1 || "$OPT_IOT_ARDUINO" -eq 1 || "$OPT_IOT_MICROPYTHON" -eq 1 || "$OPT_IOT_SERIAL" -eq 1 || "$OPT_IOT_ESP_IDF" -eq 1 ]]
}

node_latest_lts() {
  local json
  json="$(http_get "https://nodejs.org/dist/index.json")" || return 1
  # Extract the first object whose "lts" field is a quoted codename (not false)
  printf '%s' "$json" | tr '{' '\n' | grep -E '"lts":"[^"]+"' | head -n 1 | sed -nE 's/.*"version":"([^"]+)".*/\1/p'
}

resolve_live_versions() {
  log_step "Checking internet & resolving latest upstream versions (parallel)"

  if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
    log_warn "Neither curl nor wget found yet; installing curl + ca-certificates first so live version checks can run."
    if [[ "$DRY_RUN" -eq 0 ]]; then
      run_apt update -qq
      run_apt install -y -qq curl ca-certificates
    fi
  fi

  if http_head_ok "https://api.github.com" || http_head_ok "https://nodejs.org"; then
    log_ok "Internet connectivity verified."
  else
    die "No internet connectivity (or HTTPS blocked). Refusing to proceed without live upstream checks."
  fi

  HAS_IPV6=0
  if command -v curl >/dev/null 2>&1 && ip -6 route show default 2>/dev/null | grep -q .; then
    if curl -6 -fsSIL --connect-timeout 3 --max-time 4 https://api.github.com >/dev/null 2>&1; then
      HAS_IPV6=1
    fi
  fi
  if [[ "$HAS_IPV6" -eq 0 ]]; then
    log_info "No working IPv6 route detected; forcing IPv4 + retries for apt-get."
  fi

  local res_dir
  res_dir="$(mktemp -d)"

  # Run upstream version/repo queries concurrently for selected modules
  [[ "$OPT_GH_CLI" -eq 1 ]]          && ( github_latest_tag "cli/cli" >"$res_dir/gh" || true ) &
  [[ "$OPT_ZSH_STARSHIP" -eq 1 ]]    && ( github_latest_tag "starship/starship" >"$res_dir/starship" || true ) &
  [[ "$OPT_OPENCODE" -eq 1 ]]        && ( github_latest_tag "anomalyco/opencode" >"$res_dir/opencode" || true ) &
  [[ "$OPT_CLAUDE_CODE" -eq 1 ]]     && ( npm_latest_version "@anthropic-ai/claude-code" >"$res_dir/claude" || true ) &
  [[ "$OPT_CODEX_CLI" -eq 1 ]]       && ( npm_latest_version "@openai/codex" >"$res_dir/codex" || true ) &
  [[ "$OPT_GEMINI_CLI" -eq 1 ]]      && ( npm_latest_version "@google/gemini-cli" >"$res_dir/gemini" || true ) &
  if [[ "$OPT_NODE_FNM" -eq 1 ]]; then
    ( github_latest_tag "Schniz/fnm" >"$res_dir/fnm" || true ) &
    ( node_latest_lts >"$res_dir/node_lts" || true ) &
  fi
  [[ "$OPT_PNPM" -eq 1 ]]            && ( npm_latest_version "pnpm" >"$res_dir/pnpm" || true ) &
  [[ "$OPT_BUN" -eq 1 ]]             && ( github_latest_tag "oven-sh/bun" >"$res_dir/bun" || true ) &
  if [[ "$OPT_UV_PYTHON" -eq 1 ]]; then
    ( github_latest_tag "astral-sh/uv" >"$res_dir/uv" || true ) &
    ( github_latest_tag "astral-sh/ruff" >"$res_dir/ruff" || true ) &
  fi
  [[ "$OPT_NEOVIM" -eq 1 ]]          && ( github_latest_tag "neovim/neovim" >"$res_dir/neovim" || true ) &
  [[ "$OPT_LAZYGIT" -eq 1 ]]         && ( github_latest_tag "jesseduffield/lazygit" >"$res_dir/lazygit" || true ) &
  [[ "$OPT_IOT_PLATFORMIO" -eq 1 ]]  && ( pypi_latest_version "platformio" >"$res_dir/platformio" || true ) &
  [[ "$OPT_IOT_ARDUINO" -eq 1 ]]     && ( github_latest_tag "arduino/arduino-cli" >"$res_dir/arduino_cli" || true ) &
  if [[ "$OPT_IOT_MICROPYTHON" -eq 1 ]]; then
    ( pypi_latest_version "esptool" >"$res_dir/esptool" || true ) &
    ( pypi_latest_version "mpremote" >"$res_dir/mpremote" || true ) &
  fi
  [[ "$OPT_IOT_ESP_IDF" -eq 1 ]]     && ( github_latest_tag "espressif/esp-idf" >"$res_dir/esp_idf" || true ) &

  local ts_dist docker_dist
  ts_dist="$(apt_upstream_family)"
  docker_dist="$ts_dist"
  DOCKER_CODENAME="$DISTRO_CODENAME"
  if [[ "$DISTRO_ID" == "kali" ]]; then
    if http_head_ok "https://download.docker.com/linux/debian/dists/trixie/Release"; then
      DOCKER_CODENAME="trixie"
    else
      DOCKER_CODENAME="bookworm"
    fi
  fi

  if [[ "$OPT_NET_TAILSCALE" -eq 1 ]]; then
    { github_latest_tag "tailscale/tailscale" >"$res_dir/tailscale" || true; } &
    {
      if [[ -n "$DISTRO_CODENAME" ]] && http_head_ok "https://pkgs.tailscale.com/stable/${ts_dist}/${DISTRO_CODENAME}.tailscale-keyring.list"; then
        echo "1" >"$res_dir/tailscale_ok"
      else
        echo "0" >"$res_dir/tailscale_ok"
      fi
    } &
  fi
  if [[ "$OPT_DOCKER" -eq 1 ]]; then
    {
      if [[ -n "$DOCKER_CODENAME" ]] && http_head_ok "https://download.docker.com/linux/${docker_dist}/dists/${DOCKER_CODENAME}/Release"; then
        echo "1" >"$res_dir/docker_ok"
      else
        echo "0" >"$res_dir/docker_ok"
      fi
    } &
  fi

  wait

  local v=""
  [[ -s "$res_dir/gh" ]]          && VER_GH="$(cat "$res_dir/gh")"
  [[ -s "$res_dir/starship" ]]    && VER_STARSHIP="$(cat "$res_dir/starship")"
  [[ -s "$res_dir/opencode" ]]    && VER_OPENCODE="$(cat "$res_dir/opencode")"
  if [[ -s "$res_dir/claude" ]]; then
    v="$(cat "$res_dir/claude")"
    VER_CLAUDE="$v (via native claude.ai installer)"
  fi
  [[ -s "$res_dir/codex" ]]       && VER_CODEX="$(cat "$res_dir/codex")"
  [[ -s "$res_dir/gemini" ]]      && VER_GEMINI="$(cat "$res_dir/gemini")"
  [[ -s "$res_dir/fnm" ]]         && VER_FNM="$(cat "$res_dir/fnm")"
  [[ -s "$res_dir/node_lts" ]]    && VER_NODE_LTS="$(cat "$res_dir/node_lts")"
  [[ -s "$res_dir/pnpm" ]]        && VER_PNPM="$(cat "$res_dir/pnpm")"
  [[ -s "$res_dir/bun" ]]         && VER_BUN="$(cat "$res_dir/bun")"
  [[ -s "$res_dir/uv" ]]          && VER_UV="$(cat "$res_dir/uv")"
  [[ -s "$res_dir/ruff" ]]        && VER_RUFF="$(cat "$res_dir/ruff")"
  [[ -s "$res_dir/neovim" ]]      && VER_NEOVIM="$(cat "$res_dir/neovim")"
  [[ -s "$res_dir/lazygit" ]]     && VER_LAZYGIT="$(cat "$res_dir/lazygit")"
  [[ -s "$res_dir/platformio" ]]  && VER_PLATFORMIO="$(cat "$res_dir/platformio")"
  [[ -s "$res_dir/arduino_cli" ]] && VER_ARDUINO_CLI="$(cat "$res_dir/arduino_cli")"
  [[ -s "$res_dir/esptool" ]]     && VER_ESPTOOL="$(cat "$res_dir/esptool")"
  [[ -s "$res_dir/mpremote" ]]    && VER_MPREMOTE="$(cat "$res_dir/mpremote")"
  [[ -s "$res_dir/esp_idf" ]]     && VER_ESP_IDF="$(cat "$res_dir/esp_idf")"
  [[ -s "$res_dir/tailscale" ]]   && VER_TAILSCALE="$(cat "$res_dir/tailscale")"

  if [[ "$OPT_NET_TAILSCALE" -eq 1 && -s "$res_dir/tailscale_ok" ]]; then
    TAILSCALE_REPO_OK="$(cat "$res_dir/tailscale_ok")"
    [[ "$TAILSCALE_REPO_OK" -eq 0 ]] && log_warn "Tailscale repo list for ${ts_dist}/${DISTRO_CODENAME:-unknown} not confirmed; will use official tailscale.com/install.sh."
  fi
  if [[ "$OPT_DOCKER" -eq 1 && -s "$res_dir/docker_ok" ]]; then
    DOCKER_REPO_OK="$(cat "$res_dir/docker_ok")"
    [[ "$DOCKER_REPO_OK" -eq 0 ]] && log_warn "Docker apt repo for ${docker_dist}/${DISTRO_CODENAME:-unknown} was not found upstream; Docker install may fail or need a supported codename."
  fi

  rm -rf "$res_dir"
}

# ----------------------------- Interactive UI -------------------------------
mark() {
  if [[ "$1" -eq 1 ]]; then
    printf "%s[x]%s" "$C_GREEN$C_BOLD" "$C_RESET"
  else
    printf "[ ]"
  fi
}

toggle_var() {
  local var_name="$1"
  local cur="${!var_name}"
  if [[ "$cur" -eq 1 ]]; then
    printf -v "$var_name" "0"
  else
    printf -v "$var_name" "1"
  fi
}

prompt_read() {
  local prompt_text="$1"
  local var_name="$2"
  local reply=""
  if [[ "$LOGGING_ACTIVE" -eq 1 ]]; then
    if [[ -t 0 ]]; then
      read -r -p "$prompt_text" reply 2>&4
    elif [[ -r /dev/tty ]]; then
      read -r -p "$prompt_text" reply </dev/tty 2>&4
    else
      die "Interactive prompt required but no TTY is available. Pass --non-interactive --hostname <name>."
    fi
  elif [[ -t 0 ]]; then
    read -r -p "$prompt_text" reply
  elif [[ -r /dev/tty ]]; then
    read -r -p "$prompt_text" reply </dev/tty
  else
    die "Interactive prompt required but no TTY is available. Pass --non-interactive --hostname <name>."
  fi
  printf -v "$var_name" '%s' "$reply"
}

prompt_hostname() {
  if [[ -n "$HOSTNAME_ARG" ]]; then
    validate_hostname "$HOSTNAME_ARG" || die "Invalid hostname '$HOSTNAME_ARG'. Use 1-63 chars: a-z, 0-9, and internal hyphens."
    TARGET_HOSTNAME="$(printf '%s' "$HOSTNAME_ARG" | tr '[:upper:]' '[:lower:]')"
    return 0
  fi

  local default_host
  default_host="$(suggest_default_hostname)"

  if [[ "$NON_INTERACTIVE" -eq 1 || "$AUTO_YES" -eq 1 ]]; then
    TARGET_HOSTNAME="$default_host"
    return 0
  fi

  echo ""
  printf "%sPermanent Hostname Configuration%s\n" "$C_BOLD" "$C_RESET"
  printf "Current hostname: %s%s%s\n" "$C_CYAN" "$CURRENT_HOSTNAME" "$C_RESET"
  while true; do
    prompt_read "Enter permanent hostname [${default_host}]: " input_host
    input_host="${input_host:-$default_host}"
    if validate_hostname "$input_host"; then
      TARGET_HOSTNAME="$(printf '%s' "$input_host" | tr '[:upper:]' '[:lower:]')"
      break
    fi
    log_warn "Invalid hostname '$input_host'. Must be 1-63 chars (letters, digits, hyphens; cannot start/end with '-')."
  done
}

count_selected() {
  local count=0 total=$#
  local var
  for var in "$@"; do
    [[ "${!var}" -eq 1 ]] && count=$((count + 1))
  done
  printf "%d/%d" "$count" "$total"
}

set_group_vars() {
  local val="$1"; shift
  local var
  for var in "$@"; do
    printf -v "$var" "%s" "$val"
  done
}

menu_category_base() {
  local choice token
  while true; do
    echo ""
    printf "%s--- Category 1: Base, Git & Shell ---%s\n" "$C_BOLD$C_CYAN" "$C_RESET"
    printf "  1) %s Extra Dev CLI tools (ripgrep, fd, fzf, tmux, tree, htop, unzip)\n" "$(mark "$OPT_BASE_EXTRAS")"
    printf "  2) %s GitHub CLI (gh via official cli.github.com repo)\n" "$(mark "$OPT_GH_CLI")"
    printf "  3) %s Configure Git identity (user.name / user.email / main branch)\n" "$(mark "$OPT_GIT_CONFIG")"
    printf "  4) %s Zsh + Starship prompt (optional shell upgrade)\n" "$(mark "$OPT_ZSH_STARSHIP")"
    printf "  [1-4] toggle | [a] all | [n] none | [Enter/0] back\n"
    prompt_read "Base > " choice
    [[ -z "$choice" || "$choice" == "0" ]] && break
    for token in $choice; do
      case "$token" in
        1) toggle_var OPT_BASE_EXTRAS ;;
        2) toggle_var OPT_GH_CLI ;;
        3) toggle_var OPT_GIT_CONFIG ;;
        4) toggle_var OPT_ZSH_STARSHIP ;;
        a|A) set_group_vars 1 OPT_BASE_EXTRAS OPT_GH_CLI OPT_GIT_CONFIG OPT_ZSH_STARSHIP ;;
        n|N) set_group_vars 0 OPT_BASE_EXTRAS OPT_GH_CLI OPT_GIT_CONFIG OPT_ZSH_STARSHIP ;;
        0) return 0 ;;
        *) log_warn "Unknown choice: $token" ;;
      esac
    done
  done
}

menu_category_ai() {
  local choice token
  while true; do
    echo ""
    printf "%s--- Category 2: AI Coding Agents ---%s\n" "$C_BOLD$C_CYAN" "$C_RESET"
    printf "  1) %s OpenCode CLI (v2 official installer)\n" "$(mark "$OPT_OPENCODE")"
    printf "  2) %s Claude Code CLI (official claude.ai installer)\n" "$(mark "$OPT_CLAUDE_CODE")"
    printf "  3) %s OpenAI Codex CLI (official installer / npm)\n" "$(mark "$OPT_CODEX_CLI")"
    printf "  4) %s Google Gemini CLI (npm @google/gemini-cli; enables Node LTS)\n" "$(mark "$OPT_GEMINI_CLI")"
    printf "  [1-4] toggle | [a] all | [n] none | [Enter/0] back\n"
    prompt_read "AI Agents > " choice
    [[ -z "$choice" || "$choice" == "0" ]] && break
    for token in $choice; do
      case "$token" in
        1) toggle_var OPT_OPENCODE ;;
        2) toggle_var OPT_CLAUDE_CODE ;;
        3) toggle_var OPT_CODEX_CLI ;;
        4) toggle_var OPT_GEMINI_CLI ;;
        a|A) set_group_vars 1 OPT_OPENCODE OPT_CLAUDE_CODE OPT_CODEX_CLI OPT_GEMINI_CLI ;;
        n|N) set_group_vars 0 OPT_OPENCODE OPT_CLAUDE_CODE OPT_CODEX_CLI OPT_GEMINI_CLI ;;
        0) return 0 ;;
        *) log_warn "Unknown choice: $token" ;;
      esac
    done
  done
}

menu_category_runtimes() {
  local choice token
  while true; do
    echo ""
    printf "%s--- Category 3: Runtimes, Docker & Editors ---%s\n" "$C_BOLD$C_CYAN" "$C_RESET"
    printf "  1) %s Node.js LTS via fnm\n" "$(mark "$OPT_NODE_FNM")"
    printf "  2) %s pnpm (standalone installer)\n" "$(mark "$OPT_PNPM")"
    printf "  3) %s Bun runtime\n" "$(mark "$OPT_BUN")"
    printf "  4) %s Python toolchain (uv + latest Python + ruff)\n" "$(mark "$OPT_UV_PYTHON")"
    printf "  5) %s Docker Engine (native WSL2 via download.docker.com)\n" "$(mark "$OPT_DOCKER")"
    printf "  6) %s Neovim (latest GitHub release in /opt)\n" "$(mark "$OPT_NEOVIM")"
    printf "  7) %s lazygit (latest GitHub release)\n" "$(mark "$OPT_LAZYGIT")"
    printf "  [1-7] toggle | [a] all | [n] none | [Enter/0] back\n"
    prompt_read "Runtimes > " choice
    [[ -z "$choice" || "$choice" == "0" ]] && break
    for token in $choice; do
      case "$token" in
        1) toggle_var OPT_NODE_FNM ;;
        2) toggle_var OPT_PNPM ;;
        3) toggle_var OPT_BUN ;;
        4) toggle_var OPT_UV_PYTHON ;;
        5) toggle_var OPT_DOCKER ;;
        6) toggle_var OPT_NEOVIM ;;
        7) toggle_var OPT_LAZYGIT ;;
        a|A) set_group_vars 1 OPT_NODE_FNM OPT_PNPM OPT_BUN OPT_UV_PYTHON OPT_DOCKER OPT_NEOVIM OPT_LAZYGIT ;;
        n|N) set_group_vars 0 OPT_NODE_FNM OPT_PNPM OPT_BUN OPT_UV_PYTHON OPT_DOCKER OPT_NEOVIM OPT_LAZYGIT ;;
        0) return 0 ;;
        *) log_warn "Unknown choice: $token" ;;
      esac
    done
  done
}

menu_category_iot() {
  local choice token
  while true; do
    echo ""
    printf "%s--- Category 4: IoT & Microcontrollers ---%s\n" "$C_BOLD$C_CYAN" "$C_RESET"
    printf "  1) %s PlatformIO Core CLI (pio — ESP32, STM32, RP2040, Arduino, AVR)\n" "$(mark "$OPT_IOT_PLATFORMIO")"
    printf "  2) %s Arduino CLI (latest official release + core index)\n" "$(mark "$OPT_IOT_ARDUINO")"
    printf "  3) %s MicroPython & Flashing (esptool, mpremote, adafruit-ampy via uv)\n" "$(mark "$OPT_IOT_MICROPYTHON")"
    printf "  4) %s Serial Monitors & Debug Probes (picocom, tio, openocd, dfu-util)\n" "$(mark "$OPT_IOT_SERIAL")"
    printf "  5) %s Full Espressif ESP-IDF SDK (~/esp/esp-idf + 'get_idf' alias)\n" "$(mark "$OPT_IOT_ESP_IDF")"
    printf "  6) %s Mosquitto MQTT Broker + Clients (mosquitto, mosquitto_pub/sub)\n" "$(mark "$OPT_IOT_MQTT")"
    printf "  %sNote:%s Hardware tools also configure dialout/plugdev groups + PlatformIO udev rules.\n" "$C_DIM" "$C_RESET"
    printf "  [1-6] toggle | [a] all | [n] none | [Enter/0] back\n"
    prompt_read "IoT > " choice
    [[ -z "$choice" || "$choice" == "0" ]] && break
    for token in $choice; do
      case "$token" in
        1) toggle_var OPT_IOT_PLATFORMIO ;;
        2) toggle_var OPT_IOT_ARDUINO ;;
        3) toggle_var OPT_IOT_MICROPYTHON ;;
        4) toggle_var OPT_IOT_SERIAL ;;
        5) toggle_var OPT_IOT_ESP_IDF ;;
        6) toggle_var OPT_IOT_MQTT ;;
        a|A) set_group_vars 1 OPT_IOT_PLATFORMIO OPT_IOT_ARDUINO OPT_IOT_MICROPYTHON OPT_IOT_SERIAL OPT_IOT_ESP_IDF OPT_IOT_MQTT ;;
        n|N) set_group_vars 0 OPT_IOT_PLATFORMIO OPT_IOT_ARDUINO OPT_IOT_MICROPYTHON OPT_IOT_SERIAL OPT_IOT_ESP_IDF OPT_IOT_MQTT ;;
        0) return 0 ;;
        *) log_warn "Unknown choice: $token" ;;
      esac
    done
  done
}

menu_category_network() {
  local choice token
  while true; do
    echo ""
    printf "%s--- Category 5: Network & Remote Access ---%s\n" "$C_BOLD$C_CYAN" "$C_RESET"
    printf "  1) %s Network Diagnostics CLI (nmap, mtr-tiny, iperf3, tcpdump, ethtool, dnsutils, net-tools)\n" "$(mark "$OPT_NET_DIAG")"
    printf "  2) %s Tailscale Mesh VPN (official pkgs.tailscale.com repo)\n" "$(mark "$OPT_NET_TAILSCALE")"
    printf "  3) %s OpenSSH Server (openssh-server + enable ssh service)\n" "$(mark "$OPT_NET_SSH_SERVER")"
    printf "  4) %s UFW Firewall (allow SSH if enabled, deny incoming — Linux/VM only)\n" "$(mark "$OPT_NET_UFW")"
    printf "  5) %s IP Address Settings (DHCP / Static IP, Gateway, DNS — Linux/VM only)\n" "$(mark "$OPT_NET_IP_CONFIG")"
    if [[ "$IS_WSL" -eq 1 ]]; then
      printf "  %sNote:%s Running in WSL2 — UFW and interface IP rewrites are skipped on WSL2.\n" "$C_DIM" "$C_RESET"
    fi
    printf "  [1-5] toggle | [a] all | [n] none | [Enter/0] back\n"
    prompt_read "Network > " choice
    [[ -z "$choice" || "$choice" == "0" ]] && break
    for token in $choice; do
      case "$token" in
        1) toggle_var OPT_NET_DIAG ;;
        2) toggle_var OPT_NET_TAILSCALE ;;
        3) toggle_var OPT_NET_SSH_SERVER ;;
        4) toggle_var OPT_NET_UFW ;;
        5) toggle_var OPT_NET_IP_CONFIG ;;
        a|A)
          set_group_vars 1 OPT_NET_DIAG OPT_NET_TAILSCALE OPT_NET_SSH_SERVER
          [[ "$IS_WSL" -eq 0 ]] && OPT_NET_UFW=1
          ;;
        n|N) set_group_vars 0 OPT_NET_DIAG OPT_NET_TAILSCALE OPT_NET_SSH_SERVER OPT_NET_UFW OPT_NET_IP_CONFIG ;;
        0) return 0 ;;
        *) log_warn "Unknown choice: $token" ;;
      esac
    done
  done
}

validate_ipv4() {
  local ip="$1"
  local IFS='.'
  local -a parts
  read -r -a parts <<<"$ip"
  [[ ${#parts[@]} -eq 4 ]] || return 1
  local o
  for o in "${parts[@]}"; do
    [[ "$o" =~ ^[0-9]+$ ]] || return 1
    (( o >= 0 && o <= 255 )) || return 1
  done
  return 0
}

validate_cidr() {
  local cidr="$1"
  [[ "$cidr" == */* ]] || return 1
  local ip="${cidr%/*}"
  local prefix="${cidr#*/}"
  validate_ipv4 "$ip" || return 1
  [[ "$prefix" =~ ^[0-9]+$ ]] || return 1
  (( prefix >= 1 && prefix <= 32 )) || return 1
  return 0
}

validate_dns_csv() {
  local csv="$1"
  [[ -n "$csv" ]] || return 0
  local IFS=','
  local -a items
  read -r -a items <<<"$csv"
  local d
  for d in "${items[@]}"; do
    d="${d// /}"
    validate_ipv4 "$d" || return 1
  done
  return 0
}

detect_net_manager() {
  if systemctl is-active --quiet NetworkManager 2>/dev/null && command -v nmcli >/dev/null 2>&1; then
    printf "networkmanager"
  elif command -v netplan >/dev/null 2>&1 && [[ -d /etc/netplan ]]; then
    printf "netplan"
  elif [[ -f /etc/network/interfaces ]]; then
    printf "ifupdown"
  else
    printf "unknown"
  fi
}

prompt_network_ip_config() {
  [[ "$OPT_NET_IP_CONFIG" -eq 1 ]] || return 0

  if [[ "$IS_WSL" -eq 1 ]]; then
    log_warn "WSL2 manages virtual interface IP/DHCP from Windows; skipping interface IP configuration."
    OPT_NET_IP_CONFIG=0
    return 0
  fi

  local default_iface
  default_iface="$(ip route show default 2>/dev/null | awk '/default/ {print $5; exit}')"

  if [[ -z "$NET_IFACE_ARG" ]]; then
    echo ""
    printf "%sNetwork Interface IP Configuration%s\n" "$C_BOLD" "$C_RESET"
    ip -4 -br addr show 2>/dev/null || ip -br link show 2>/dev/null || true
    while true; do
      prompt_read "Target interface [${default_iface}]: " NET_IFACE_ARG
      NET_IFACE_ARG="${NET_IFACE_ARG:-$default_iface}"
      if [[ -n "$NET_IFACE_ARG" ]] && ip link show "$NET_IFACE_ARG" >/dev/null 2>&1; then
        break
      fi
      log_warn "Interface '$NET_IFACE_ARG' not found. Choose one from the list above."
      NET_IFACE_ARG=""
    done
  fi

  if [[ -z "$NET_MODE_ARG" ]]; then
    while true; do
      prompt_read "IP mode for $NET_IFACE_ARG (dhcp/static) [dhcp]: " NET_MODE_ARG
      NET_MODE_ARG="${NET_MODE_ARG:-dhcp}"
      NET_MODE_ARG="$(printf '%s' "$NET_MODE_ARG" | tr '[:upper:]' '[:lower:]')"
      [[ "$NET_MODE_ARG" == "dhcp" || "$NET_MODE_ARG" == "static" ]] && break
      log_warn "Please enter 'dhcp' or 'static'."
      NET_MODE_ARG=""
    done
  fi

  if [[ "$NET_MODE_ARG" == "static" ]]; then
    local cur_cidr
    cur_cidr="$(ip -4 -o addr show dev "$NET_IFACE_ARG" 2>/dev/null | awk '{print $4; exit}')"
    while [[ -z "$NET_IP_ARG" ]] || ! validate_cidr "$NET_IP_ARG"; do
      [[ -n "$NET_IP_ARG" ]] && log_warn "Invalid CIDR '$NET_IP_ARG' (example: 192.168.1.50/24)."
      prompt_read "Static IPv4/CIDR [${cur_cidr:-192.168.1.50/24}]: " NET_IP_ARG
      NET_IP_ARG="${NET_IP_ARG:-${cur_cidr:-}}"
    done

    local cur_gw
    cur_gw="$(ip route show default dev "$NET_IFACE_ARG" 2>/dev/null | awk '/default/ {print $3; exit}')"
    while true; do
      if [[ -z "$NET_GW_ARG" ]]; then
        prompt_read "Default gateway IPv4 [${cur_gw:-none}]: " NET_GW_ARG
        NET_GW_ARG="${NET_GW_ARG:-$cur_gw}"
      fi
      if [[ -z "$NET_GW_ARG" || "$NET_GW_ARG" == "none" ]]; then
        NET_GW_ARG=""
        break
      fi
      if validate_ipv4 "$NET_GW_ARG"; then
        break
      fi
      log_warn "Invalid gateway IPv4 '$NET_GW_ARG'."
      NET_GW_ARG=""
    done

    while true; do
      if [[ -z "$NET_DNS_ARG" ]]; then
        prompt_read "DNS servers comma-separated [1.1.1.1,8.8.8.8]: " NET_DNS_ARG
        NET_DNS_ARG="${NET_DNS_ARG:-1.1.1.1,8.8.8.8}"
      fi
      if validate_dns_csv "$NET_DNS_ARG"; then
        break
      fi
      log_warn "Invalid DNS IPv4 list '$NET_DNS_ARG'."
      NET_DNS_ARG=""
    done
  else
    if [[ -z "$NET_DNS_ARG" ]]; then
    prompt_read "Custom DNS servers (comma-separated, or Enter for DHCP automatic): " NET_DNS_ARG
    fi
    if [[ -n "$NET_DNS_ARG" ]] && ! validate_dns_csv "$NET_DNS_ARG"; then
      die "Invalid DNS list '$NET_DNS_ARG'."
    fi
  fi
}

prompt_read_secret() {
  local prompt_text="$1"
  local var_name="$2"
  local reply=""
  if [[ -t 0 ]]; then
    read -r -s -p "$prompt_text" reply
  elif [[ -r /dev/tty ]]; then
    read -r -s -p "$prompt_text" reply </dev/tty
  else
    die "Password prompt required but no TTY is available. Pass --mqtt-pass <password>."
  fi
  echo ""
  printf -v "$var_name" '%s' "$reply"
}

prompt_mqtt_config() {
  [[ "$OPT_IOT_MQTT" -eq 1 ]] || return 0

  echo ""
  printf "%sMosquitto MQTT Broker Configuration%s\n" "$C_BOLD" "$C_RESET"

  local port_input=""
  prompt_read "MQTT listener port [${MQTT_PORT}]: " port_input
  MQTT_PORT="${port_input:-$MQTT_PORT}"

  if [[ -z "$MQTT_BIND_MODE" ]]; then
    local default_bind="local"
    while true; do
      prompt_read "Listener scope: 'local' (127.0.0.1) or 'lan' (0.0.0.0 for ESP32/LAN devices) [${default_bind}]: " MQTT_BIND_MODE
      MQTT_BIND_MODE="${MQTT_BIND_MODE:-$default_bind}"
      MQTT_BIND_MODE="$(printf '%s' "$MQTT_BIND_MODE" | tr '[:upper:]' '[:lower:]')"
      [[ "$MQTT_BIND_MODE" == "local" || "$MQTT_BIND_MODE" == "lan" ]] && break
      log_warn "Enter 'local' or 'lan'."
      MQTT_BIND_MODE=""
    done
  fi

  if [[ -z "$MQTT_USER_ARG" ]]; then
    prompt_read "MQTT username (leave blank for anonymous local dev): " MQTT_USER_ARG
  fi

  if [[ -n "$MQTT_USER_ARG" && -z "$MQTT_PASS_ARG" ]]; then
    local p1="" p2=""
    while true; do
      prompt_read_secret "Password for MQTT user '${MQTT_USER_ARG}': " p1
      [[ -n "$p1" ]] || { log_warn "Password cannot be empty when username is set."; continue; }
      prompt_read_secret "Confirm MQTT password: " p2
      if [[ "$p1" == "$p2" ]]; then
        MQTT_PASS_ARG="$p1"
        break
      fi
      log_warn "Passwords did not match; try again."
    done
  fi
}

interactive_menu() {
  [[ "$NON_INTERACTIVE" -eq 1 || "$AUTO_YES" -eq 1 ]] && return 0

  local choice
  while true; do
    echo ""
    printf "%s================ WSL Bootstrap Category Hub ================%s\n" "$C_BOLD$C_CYAN" "$C_RESET"
    printf "  1) Base, Git & Shell             [%s%s%s selected]\n" "$C_GREEN" "$(count_selected OPT_BASE_EXTRAS OPT_GH_CLI OPT_GIT_CONFIG OPT_ZSH_STARSHIP)" "$C_RESET"
    printf "  2) AI Coding Agents              [%s%s%s selected]\n" "$C_GREEN" "$(count_selected OPT_OPENCODE OPT_CLAUDE_CODE OPT_CODEX_CLI OPT_GEMINI_CLI)" "$C_RESET"
    printf "  3) Runtimes, Docker & Editors    [%s%s%s selected]\n" "$C_GREEN" "$(count_selected OPT_NODE_FNM OPT_PNPM OPT_BUN OPT_UV_PYTHON OPT_DOCKER OPT_NEOVIM OPT_LAZYGIT)" "$C_RESET"
    printf "  4) IoT & Microcontrollers        [%s%s%s selected]\n" "$C_GREEN" "$(count_selected OPT_IOT_PLATFORMIO OPT_IOT_ARDUINO OPT_IOT_MICROPYTHON OPT_IOT_SERIAL OPT_IOT_ESP_IDF OPT_IOT_MQTT)" "$C_RESET"
    printf "  5) Network & Remote Access       [%s%s%s selected]\n" "$C_GREEN" "$(count_selected OPT_NET_DIAG OPT_NET_TAILSCALE OPT_NET_SSH_SERVER OPT_NET_UFW OPT_NET_IP_CONFIG)" "$C_RESET"
    printf "\n  Presets: [o] opencode | [i] opencode + iot | [f] ai-full | [a] all | [m] minimal\n"
    printf "  Actions: [1-5] open category | [Enter] review & install | [q] quit\n"
    prompt_read "Hub > " choice

    if [[ -z "$choice" ]]; then
      break
    fi

    case "$choice" in
      1) menu_category_base ;;
      2) menu_category_ai ;;
      3) menu_category_runtimes ;;
      4) menu_category_iot ;;
      5) menu_category_network ;;
      o|O) PRESET="opencode"; apply_preset ;;
      i|I) PRESET="iot"; apply_preset ;;
      f|F) PRESET="ai-full"; apply_preset ;;
      a|A) PRESET="all"; apply_preset ;;
      m|M) PRESET="minimal"; apply_preset ;;
      q|Q) exit 0 ;;
      *) log_warn "Unknown choice: $choice" ;;
    esac
  done

  if [[ "$OPT_DOCKER" -eq 1 && "$DOCKER_DESKTOP_ACTIVE" -eq 1 ]]; then
    log_warn "Docker Desktop WSL integration is active; installing native Docker Engine alongside it is not recommended."
    prompt_read "Keep native Docker Engine selected anyway? [y/N]: " ans
    if [[ ! "$ans" =~ ^[Yy]$ ]]; then
      OPT_DOCKER=0
    fi
  fi

  if [[ "$OPT_GIT_CONFIG" -eq 1 ]]; then
    local cur_name cur_email
    cur_name="$(git config --global user.name 2>/dev/null || true)"
    cur_email="$(git config --global user.email 2>/dev/null || true)"
    [[ -z "$GIT_NAME_ARG" ]] && prompt_read "Git user.name [${cur_name:-Your Name}]: " GIT_NAME_ARG
    GIT_NAME_ARG="${GIT_NAME_ARG:-$cur_name}"
    [[ -z "$GIT_EMAIL_ARG" ]] && prompt_read "Git user.email [${cur_email:-you@example.com}]: " GIT_EMAIL_ARG
    GIT_EMAIL_ARG="${GIT_EMAIL_ARG:-$cur_email}"
  fi

  if [[ "$OPT_IOT_ESP_IDF" -eq 1 ]]; then
    local idf_input=""
    prompt_read "ESP-IDF chip targets (comma-separated, or 'all') [${ESP_IDF_TARGETS}]: " idf_input
    ESP_IDF_TARGETS="${idf_input:-$ESP_IDF_TARGETS}"
  fi

  prompt_network_ip_config
  prompt_mqtt_config
}

enforce_dependencies() {
  if [[ "$OPT_IOT_MQTT" -eq 1 ]]; then
    [[ "$MQTT_PORT" =~ ^[0-9]+$ ]] && (( MQTT_PORT >= 1 && MQTT_PORT <= 65535 )) || die "Invalid --mqtt-port '$MQTT_PORT' (expected 1-65535)."
    MQTT_BIND_MODE="${MQTT_BIND_MODE:-local}"
    [[ "$MQTT_BIND_MODE" == "local" || "$MQTT_BIND_MODE" == "lan" ]] || die "Invalid MQTT bind mode '$MQTT_BIND_MODE'."
    if [[ -n "$MQTT_USER_ARG" && -z "$MQTT_PASS_ARG" ]]; then
      die "--mqtt-user requires --mqtt-pass when running non-interactively."
    fi
    if [[ -n "$MQTT_PASS_ARG" && -z "$MQTT_USER_ARG" ]]; then
      die "--mqtt-pass requires --mqtt-user."
    fi
  fi
  if [[ "$OPT_GEMINI_CLI" -eq 1 && "$OPT_NODE_FNM" -eq 0 ]]; then
    log_info "Auto-enabling Node.js LTS via fnm (required by Gemini CLI)."
    OPT_NODE_FNM=1
  fi
  if [[ "$OPT_IOT_MICROPYTHON" -eq 1 && "$OPT_UV_PYTHON" -eq 0 ]]; then
    log_info "Auto-enabling uv + Python toolchain (required for MicroPython CLI tools)."
    OPT_UV_PYTHON=1
  fi
  if [[ "$IS_WSL" -eq 1 && "$OPT_NET_UFW" -eq 1 ]]; then
    log_warn "Disabling UFW setup inside WSL2 (Windows host manages WSL virtual networking)."
    OPT_NET_UFW=0
  fi
  if [[ "$IS_WSL" -eq 1 && "$OPT_NET_IP_CONFIG" -eq 1 ]]; then
    log_warn "Disabling interface IP/DHCP rewrite inside WSL2 (Windows manages WSL IP)."
    OPT_NET_IP_CONFIG=0
  fi
  if [[ "$OPT_NET_IP_CONFIG" -eq 1 ]]; then
    if [[ -z "$NET_IFACE_ARG" ]]; then
      NET_IFACE_ARG="$(ip route show default 2>/dev/null | awk '/default/ {print $5; exit}')"
    fi
    [[ -n "$NET_IFACE_ARG" ]] || die "No network interface specified or detected for IP config (--net-iface)."
    NET_MODE_ARG="${NET_MODE_ARG:-dhcp}"
    if [[ "$NET_MODE_ARG" == "static" ]]; then
      validate_cidr "$NET_IP_ARG" || die "Static mode requires valid --net-ip <ip/prefix> (got '$NET_IP_ARG')."
      [[ -z "$NET_GW_ARG" ]] || validate_ipv4 "$NET_GW_ARG" || die "Invalid --net-gw '$NET_GW_ARG'."
    fi
    validate_dns_csv "$NET_DNS_ARG" || die "Invalid --net-dns '$NET_DNS_ARG'."
  fi
}

print_preflight_summary() {
  echo ""
  printf "%s==================== Pre-Flight Summary ====================%s\n" "$C_BOLD$C_CYAN" "$C_RESET"
  printf "  Distro / Arch : %s (%s) [%s]\n" "$DISTRO_PRETTY" "${DISTRO_CODENAME:-unknown}" "$DPKG_ARCH"
  if [[ "$IS_WSL" -eq 1 ]]; then
    printf "  Environment   : WSL (%s)\n" "${WSL_DISTRO:-unknown}"
    printf "  Hostname      : %s -> %s%s%s\n" "$CURRENT_HOSTNAME" "$C_GREEN$C_BOLD" "$TARGET_HOSTNAME" "$C_RESET"
    printf "  /etc/wsl.conf : systemd=true, hostname=%s, generateHosts=false, interop=true\n" "$TARGET_HOSTNAME"
  else
    printf "  Environment   : Native Linux / VM\n"
    printf "  Hostname      : %s -> %s%s%s\n" "$CURRENT_HOSTNAME" "$C_GREEN$C_BOLD" "$TARGET_HOSTNAME" "$C_RESET"
  fi
  printf "\n  %sSelected Installs & Live Upstream Versions:%s\n" "$C_BOLD" "$C_RESET"
  printf "    • Core Base        : apt upgrade + git, curl, wget, jq, ca-certificates, build-essential\n"
  [[ "$OPT_BASE_EXTRAS" -eq 1 ]]   && printf "    • Extra Dev CLI    : ripgrep, fd-find, fzf, tmux, tree, htop, unzip\n"
  [[ "$OPT_GH_CLI" -eq 1 ]]        && printf "    • GitHub CLI (gh)  : %s (official apt repo)\n" "$VER_GH"
  [[ "$OPT_GIT_CONFIG" -eq 1 ]]    && printf "    • Git Identity     : %s <%s>\n" "${GIT_NAME_ARG:-unchanged}" "${GIT_EMAIL_ARG:-unchanged}"
  [[ "$OPT_ZSH_STARSHIP" -eq 1 ]]  && printf "    • Zsh + Starship   : %s\n" "$VER_STARSHIP"
  [[ "$OPT_OPENCODE" -eq 1 ]]      && printf "    • OpenCode CLI     : %s\n" "$VER_OPENCODE"
  [[ "$OPT_CLAUDE_CODE" -eq 1 ]]   && printf "    • Claude Code CLI  : %s\n" "$VER_CLAUDE"
  [[ "$OPT_CODEX_CLI" -eq 1 ]]     && printf "    • OpenAI Codex CLI : %s\n" "$VER_CODEX"
  [[ "$OPT_GEMINI_CLI" -eq 1 ]]    && printf "    • Gemini CLI       : %s\n" "$VER_GEMINI"
  [[ "$OPT_NODE_FNM" -eq 1 ]]      && printf "    • fnm + Node LTS   : fnm %s / Node %s\n" "$VER_FNM" "$VER_NODE_LTS"
  [[ "$OPT_PNPM" -eq 1 ]]          && printf "    • pnpm             : %s\n" "$VER_PNPM"
  [[ "$OPT_BUN" -eq 1 ]]           && printf "    • Bun              : %s\n" "$VER_BUN"
  [[ "$OPT_UV_PYTHON" -eq 1 ]]     && printf "    • uv + Python/ruff : uv %s / ruff %s + latest Python\n" "$VER_UV" "$VER_RUFF"
  [[ "$OPT_DOCKER" -eq 1 ]]        && printf "    • Docker Engine    : latest CE (repo ok: %s)\n" "$DOCKER_REPO_OK"
  [[ "$OPT_NEOVIM" -eq 1 ]]           && printf "    • Neovim           : %s\n" "$VER_NEOVIM"
  [[ "$OPT_LAZYGIT" -eq 1 ]]          && printf "    • lazygit          : %s\n" "$VER_LAZYGIT"
  [[ "$OPT_IOT_PLATFORMIO" -eq 1 ]]   && printf "    • PlatformIO Core  : %s\n" "$VER_PLATFORMIO"
  [[ "$OPT_IOT_ARDUINO" -eq 1 ]]      && printf "    • Arduino CLI      : %s\n" "$VER_ARDUINO_CLI"
  [[ "$OPT_IOT_MICROPYTHON" -eq 1 ]]  && printf "    • MicroPython CLI  : esptool %s / mpremote %s / adafruit-ampy\n" "$VER_ESPTOOL" "$VER_MPREMOTE"
  [[ "$OPT_IOT_SERIAL" -eq 1 ]]       && printf "    • Serial & Probes  : picocom, tio (if available), openocd, dfu-util, usbutils\n"
  [[ "$OPT_IOT_ESP_IDF" -eq 1 ]]      && printf "    • Espressif ESP-IDF: %s (targets: %s)\n" "$VER_ESP_IDF" "$ESP_IDF_TARGETS"
  if [[ "$OPT_IOT_MQTT" -eq 1 ]]; then
    local mqtt_auth="anonymous"
    [[ -n "$MQTT_USER_ARG" ]] && mqtt_auth="auth user '${MQTT_USER_ARG}'"
    printf "    • Mosquitto MQTT   : port %s (%s, %s)\n" "$MQTT_PORT" "$MQTT_BIND_MODE" "$mqtt_auth"
  fi
  if any_iot_usb_selected; then
    printf "    • IoT USB/Serial   : dialout/plugdev groups + 99-platformio-udev.rules\n"
  fi
  [[ "$OPT_NET_DIAG" -eq 1 ]]       && printf "    • Network Diag CLI : nmap, mtr-tiny, iperf3, tcpdump, ethtool, dnsutils, net-tools\n"
  [[ "$OPT_NET_TAILSCALE" -eq 1 ]]  && printf "    • Tailscale VPN    : %s (pkgs.tailscale.com repo ok: %s)\n" "$VER_TAILSCALE" "$TAILSCALE_REPO_OK"
  [[ "$OPT_NET_SSH_SERVER" -eq 1 ]] && printf "    • OpenSSH Server   : openssh-server (enabled via systemd)\n"
  [[ "$OPT_NET_UFW" -eq 1 ]]        && printf "    • UFW Firewall     : deny incoming, allow outgoing%s\n" "$([[ "$OPT_NET_SSH_SERVER" -eq 1 || -n "${SSH_CONNECTION:-}" ]] && echo ', allow OpenSSH')"
  if [[ "$OPT_NET_IP_CONFIG" -eq 1 ]]; then
    if [[ "$NET_MODE_ARG" == "static" ]]; then
      printf "    • IP Config (%s) : static %s (gw: %s, dns: %s)\n" "$NET_IFACE_ARG" "$NET_IP_ARG" "${NET_GW_ARG:-none}" "${NET_DNS_ARG:-none}"
    else
      printf "    • IP Config (%s) : dhcp (dns: %s)\n" "$NET_IFACE_ARG" "${NET_DNS_ARG:-auto}"
    fi
  fi
  printf "%s============================================================%s\n" "$C_BOLD$C_CYAN" "$C_RESET"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "Dry-run mode active: no files or packages will be modified."
    return 0
  fi

  if [[ "$AUTO_YES" -eq 0 ]]; then
    prompt_read "Proceed with installation? [Y/n]: " confirm
    if [[ -n "$confirm" && ! "$confirm" =~ ^[Yy]$ ]]; then
      log_info "Aborted by user."
      exit 0
    fi
  fi
}

# ----------------------------- Configuration Tasks --------------------------
# Idempotently set key=value inside [section] of an INI file
upsert_ini_key() {
  local file="$1" section="$2" key="$3" val="$4"
  local tmp
  tmp="$(mktemp)"
  awk -v sec="$section" -v k="$key" -v v="$val" '
    BEGIN { in_sec=0; found_sec=0; replaced=0 }
    /^[[:space:]]*\[.*\][[:space:]]*$/ {
      if (in_sec && !replaced) {
        print k "=" v
        replaced=1
      }
      in_sec=0
      if ($0 ~ "^[[:space:]]*\\[" sec "\\][[:space:]]*$") {
        in_sec=1
        found_sec=1
      }
      print
      next
    }
    in_sec && $0 ~ "^[[:space:]]*" k "[[:space:]]*=" {
      if (!replaced) {
        print k "=" v
        replaced=1
      }
      next
    }
    { print }
    END {
      if (!found_sec) {
        if (NR > 0) print ""
        print "[" sec "]"
        print k "=" v
      } else if (in_sec && !replaced) {
        print k "=" v
      }
    }
  ' "$file" > "$tmp"
  cat "$tmp"
  rm -f "$tmp"
}

configure_wsl_hostname() {
  if [[ "$IS_WSL" -eq 0 ]]; then
    log_step "Configuring permanent hostname (Linux / VM)"
    if [[ "$DRY_RUN" -eq 1 ]]; then
      if [[ "$TARGET_HOSTNAME" == "$CURRENT_HOSTNAME" ]]; then
        log_info "[dry-run] Hostname already '$TARGET_HOSTNAME'; skipping hostname changes."
      else
        log_info "[dry-run] Would set hostname '$TARGET_HOSTNAME' via hostnamectl, /etc/hostname, and /etc/hosts"
      fi
      return 0
    fi

    if [[ "$TARGET_HOSTNAME" == "$CURRENT_HOSTNAME" ]]; then
      log_ok "Hostname '$TARGET_HOSTNAME' already set."
      return 0
    fi
  else
    log_step "Configuring permanent hostname & /etc/wsl.conf"
    if [[ "$DRY_RUN" -eq 1 ]]; then
      log_info "[dry-run] Would update /etc/wsl.conf (systemd=true, hostname=$TARGET_HOSTNAME, generateHosts=false, interop=true)"
      log_info "[dry-run] Would write /etc/hostname = $TARGET_HOSTNAME and map 127.0.1.1 in /etc/hosts"
      return 0
    fi
  fi

  local ts
  ts="$(date +%Y%m%d%H%M%S)"

  if [[ "$IS_WSL" -eq 1 ]]; then
    local work_wsl
    work_wsl="$(mktemp)"
    if [[ -f /etc/wsl.conf ]]; then
      run_sudo cp /etc/wsl.conf "/etc/wsl.conf.bak.${ts}"
      cp /etc/wsl.conf "$work_wsl"
    else
      : > "$work_wsl"
    fi

    local next_wsl
    next_wsl="$(mktemp)"
    upsert_ini_key "$work_wsl" "boot"    "systemd"           "true"             > "$next_wsl"; mv "$next_wsl" "$work_wsl"
    upsert_ini_key "$work_wsl" "network" "hostname"          "$TARGET_HOSTNAME" > "$next_wsl"; mv "$next_wsl" "$work_wsl"
    upsert_ini_key "$work_wsl" "network" "generateHosts"     "false"            > "$next_wsl"; mv "$next_wsl" "$work_wsl"
    upsert_ini_key "$work_wsl" "interop" "enabled"           "true"             > "$next_wsl"; mv "$next_wsl" "$work_wsl"
    upsert_ini_key "$work_wsl" "interop" "appendWindowsPath" "true"             > "$next_wsl"; mv "$next_wsl" "$work_wsl"

    run_sudo install -m 0644 "$work_wsl" /etc/wsl.conf
    rm -f "$work_wsl"
  fi

  printf '%s\n' "$TARGET_HOSTNAME" | run_sudo tee /etc/hostname >/dev/null

  if [[ -f /etc/hosts ]]; then
    run_sudo cp /etc/hosts "/etc/hosts.bak.${ts}"
  fi

  local work_hosts
  work_hosts="$(mktemp)"
  if [[ -f /etc/hosts ]]; then
    grep -vE '^[[:space:]]*127\.0\.1\.1[[:space:]]' /etc/hosts > "$work_hosts" || true
  fi
  if ! grep -qE '^[[:space:]]*127\.0\.0\.1[[:space:]]+localhost' "$work_hosts" 2>/dev/null; then
    printf '127.0.0.1\tlocalhost\n' >> "$work_hosts"
  fi
  printf '127.0.1.1\t%s\n' "$TARGET_HOSTNAME" >> "$work_hosts"
  run_sudo install -m 0644 "$work_hosts" /etc/hosts
  rm -f "$work_hosts"

  if [[ "$PID1_COMM" == "systemd" ]] && command -v hostnamectl >/dev/null 2>&1; then
    run_sudo hostnamectl set-hostname "$TARGET_HOSTNAME" || true
  else
    run_sudo hostname "$TARGET_HOSTNAME" || true
  fi

  if [[ "$IS_WSL" -eq 1 ]]; then
    log_ok "Permanent hostname '$TARGET_HOSTNAME' configured in /etc/wsl.conf, /etc/hostname, and /etc/hosts."
  else
    log_ok "Permanent hostname '$TARGET_HOSTNAME' configured in /etc/hostname and /etc/hosts."
  fi
}

add_apt_keyring_repo() {
  local keyring_path="$1" gpg_url="$2" list_path="$3" repo_line="$4"
  local keyring_dir tmp_gpg
  keyring_dir="$(dirname "$keyring_path")"
  run_sudo install -m 0755 -d "$keyring_dir"
  tmp_gpg="$(mktemp)"
  curl -fsSL "$gpg_url" -o "$tmp_gpg"
  run_sudo install -m 0644 "$tmp_gpg" "$keyring_path"
  rm -f "$tmp_gpg"
  printf '%s\n' "$repo_line" | run_sudo tee "$list_path" >/dev/null
}

start_run_logging() {
  [[ "$DRY_RUN" -eq 0 && "$LOGGING_ACTIVE" -eq 0 ]] || return 0
  mkdir -p "$(dirname "$LOG_FILE")"
  : > "$LOG_FILE"
  exec 3>&1 4>&2
  LOGGING_ACTIVE=1
  exec > >(tee -a "$LOG_FILE") 2>&1
  printf "=== wsl-bootstrap %s run started at %s ===\n" "$SCRIPT_VERSION" "$(date -Is 2>/dev/null || date)" >> "$LOG_FILE"
}

find_windows_exe() {
  local exe_name="$1" fallback_path="$2"
  if command -v "$exe_name" >/dev/null 2>&1; then
    printf '%s' "$exe_name"
  elif [[ -x "$fallback_path" ]]; then
    printf '%s' "$fallback_path"
  fi
}

install_base_packages() {
  log_step "Updating apt & installing core developer packages"

  if [[ "$DRY_RUN" -eq 0 ]]; then
    if [[ "$EUID" -eq 0 ]]; then
      DEBIAN_FRONTEND=noninteractive dpkg --configure -a || true
    else
      sudo DEBIAN_FRONTEND=noninteractive dpkg --configure -a || true
    fi
  fi

  run_apt update
  if [[ "$SKIP_UPGRADE" -eq 0 ]]; then
    run_apt upgrade -y
  else
    log_info "Skipping apt-get upgrade (--skip-upgrade)."
  fi

  local pkgs=(
    ca-certificates curl wget gnupg git jq build-essential pkg-config
    openssh-client
  )
  if [[ "$OPT_BASE_EXTRAS" -eq 1 ]]; then
    pkgs+=(ripgrep fd-find fzf tmux tree htop unzip zip xz-utils)
  fi
  if [[ "$OPT_ZSH_STARSHIP" -eq 1 ]]; then
    pkgs+=(zsh)
  fi

  run_apt install -y "${pkgs[@]}"

  # Ubuntu/Debian installs fd as fdfind; symlink ~/.local/bin/fd if needed
  if [[ "$OPT_BASE_EXTRAS" -eq 1 && "$DRY_RUN" -eq 0 ]] && command -v fdfind >/dev/null 2>&1 && ! command -v fd >/dev/null 2>&1; then
    mkdir -p "$HOME/.local/bin"
    ln -sf "$(command -v fdfind)" "$HOME/.local/bin/fd"
  fi

  log_ok "Base packages installed."
}

install_gh_cli() {
  [[ "$OPT_GH_CLI" -eq 1 ]] || return 0
  log_step "Installing GitHub CLI (gh) from official apt repository"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would configure cli.github.com apt repo and install gh"
    return 0
  fi

  add_apt_keyring_repo \
    "/etc/apt/keyrings/githubcli-archive-keyring.gpg" \
    "https://cli.github.com/packages/githubcli-archive-keyring.gpg" \
    "/etc/apt/sources.list.d/github-cli.list" \
    "deb [arch=${DPKG_ARCH} signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main"

  run_apt update
  run_apt install -y gh
  log_ok "gh installed: $(gh --version | head -n 1)"
}

configure_git() {
  [[ "$OPT_GIT_CONFIG" -eq 1 ]] || return 0
  log_step "Configuring Git defaults"

  [[ -n "$GIT_NAME_ARG" ]]  && run_cmd git config --global user.name "$GIT_NAME_ARG"
  [[ -n "$GIT_EMAIL_ARG" ]] && run_cmd git config --global user.email "$GIT_EMAIL_ARG"
  run_cmd git config --global init.defaultBranch main
  run_cmd git config --global core.autocrlf input
  run_cmd git config --global pull.rebase false
  log_ok "Git configuration updated."
}

install_node_fnm() {
  [[ "$OPT_NODE_FNM" -eq 1 ]] || return 0
  log_step "Installing fnm + latest Node.js LTS ($VER_NODE_LTS)"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would install fnm via https://fnm.vercel.app/install and Node.js LTS"
    return 0
  fi

  curl -fsSL https://fnm.vercel.app/install | bash -s -- --skip-shell

  export PATH="$HOME/.local/share/fnm:$PATH"
  if command -v fnm >/dev/null 2>&1; then
    eval "$(fnm env --shell bash)"
    fnm install --lts
    fnm default lts-latest
    log_ok "Node installed: $(node -v), npm: $(npm -v)"
  else
    log_warn "fnm binary not found in PATH after install; verify ~/.local/share/fnm"
  fi
}

install_pnpm() {
  [[ "$OPT_PNPM" -eq 1 ]] || return 0
  log_step "Installing pnpm (latest standalone)"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would install pnpm via https://get.pnpm.io/install.sh"
    return 0
  fi

  SHELL=/bin/bash curl -fsSL https://get.pnpm.io/install.sh | sh -
  export PNPM_HOME="$HOME/.local/share/pnpm"
  export PATH="$PNPM_HOME:$PATH"
  log_ok "pnpm installed: $(pnpm --version 2>/dev/null || echo 'installed in ~/.local/share/pnpm')"
}

install_bun() {
  [[ "$OPT_BUN" -eq 1 ]] || return 0
  log_step "Installing Bun (latest)"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would install bun via https://bun.sh/install"
    return 0
  fi

  curl -fsSL https://bun.sh/install | bash
  export BUN_INSTALL="$HOME/.bun"
  export PATH="$BUN_INSTALL/bin:$PATH"
  log_ok "Bun installed: $(bun --version 2>/dev/null || echo 'installed in ~/.bun/bin')"
}

install_uv_python() {
  [[ "$OPT_UV_PYTHON" -eq 1 ]] || return 0
  log_step "Installing uv + latest Python + ruff"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would install uv via https://astral.sh/uv/install.sh, install Python, and install ruff"
    return 0
  fi

  curl -LsSf https://astral.sh/uv/install.sh | sh
  export PATH="$HOME/.local/bin:$PATH"
  uv python install
  uv tool install --upgrade ruff
  log_ok "uv installed: $(uv --version)"
}

install_ai_tools() {
  # Ensure user-local toolchains (including fnm/npm from previous runs) are in PATH
  export PATH="$HOME/.local/bin:$HOME/.opencode/bin:$HOME/.bun/bin:$HOME/.local/share/pnpm:$PATH"
  if [[ -d "$HOME/.local/share/fnm" ]]; then
    export PATH="$HOME/.local/share/fnm:$PATH"
    eval "$(fnm env --shell bash)" || true
  fi

  if [[ "$OPT_OPENCODE" -eq 1 ]]; then
    log_step "Installing OpenCode CLI (latest v2)"
    if [[ "$DRY_RUN" -eq 1 ]]; then
      log_info "[dry-run] Would run https://opencode.ai/v2/install"
    else
      curl -fsSL https://opencode.ai/v2/install | bash
      export PATH="$HOME/.opencode/bin:$PATH"
      log_ok "OpenCode installed: $(opencode --version 2>/dev/null || echo 'installed in ~/.opencode/bin')"
    fi
  fi

  if [[ "$OPT_CLAUDE_CODE" -eq 1 ]]; then
    log_step "Installing Claude Code CLI (latest)"
    if [[ "$DRY_RUN" -eq 1 ]]; then
      log_info "[dry-run] Would run https://claude.ai/install.sh"
    else
      curl -fsSL https://claude.ai/install.sh | bash
      export PATH="$HOME/.local/bin:$PATH"
      log_ok "Claude Code installed: $(claude --version 2>/dev/null || echo 'installed')"
    fi
  fi

  if [[ "$OPT_CODEX_CLI" -eq 1 ]]; then
    log_step "Installing OpenAI Codex CLI (latest)"
    if [[ "$DRY_RUN" -eq 1 ]]; then
      log_info "[dry-run] Would install Codex CLI via https://chatgpt.com/codex/install.sh (or npm @openai/codex@latest)"
    else
      if ! curl -fsSL https://chatgpt.com/codex/install.sh | sh; then
        log_warn "Standalone Codex installer failed; falling back to npm install -g @openai/codex@latest"
        command -v npm >/dev/null 2>&1 || die "npm not available for Codex CLI fallback"
        npm install -g @openai/codex@latest
      fi
      log_ok "Codex CLI installed: $(codex --version 2>/dev/null || echo 'installed')"
    fi
  fi

  if [[ "$OPT_GEMINI_CLI" -eq 1 ]]; then
    log_step "Installing Google Gemini CLI (latest via npm)"
    if [[ "$DRY_RUN" -eq 1 ]]; then
      log_info "[dry-run] Would run npm install -g @google/gemini-cli@latest"
    else
      command -v npm >/dev/null 2>&1 || die "npm is required for Gemini CLI"
      npm install -g @google/gemini-cli@latest
      log_ok "Gemini CLI installed: $(gemini --version 2>/dev/null || echo 'installed')"
    fi
  fi
}

install_docker_engine() {
  [[ "$OPT_DOCKER" -eq 1 ]] || return 0
  log_step "Installing native Docker Engine (download.docker.com)"

  local docker_dist docker_codename
  docker_dist="$(apt_upstream_family)"
  docker_codename="${DOCKER_CODENAME:-$DISTRO_CODENAME}"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would add Docker apt repo (${docker_dist}/${docker_codename}) and install docker-ce"
    return 0
  fi

  for pkg in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do
    run_apt remove -y "$pkg" >/dev/null 2>&1 || true
  done

  add_apt_keyring_repo \
    "/etc/apt/keyrings/docker.asc" \
    "https://download.docker.com/linux/${docker_dist}/gpg" \
    "/etc/apt/sources.list.d/docker.list" \
    "deb [arch=${DPKG_ARCH} signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/${docker_dist} ${docker_codename} stable"

  run_apt update
  run_apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  run_sudo usermod -aG docker "$USER" || true
  log_ok "Docker Engine installed. Note: systemd=true is required in /etc/wsl.conf for the docker daemon."
}

install_neovim() {
  [[ "$OPT_NEOVIM" -eq 1 ]] || return 0
  log_step "Installing Neovim ($VER_NEOVIM)"

  local asset="nvim-linux-${TAR_ARCH}.tar.gz"
  local url="https://github.com/neovim/neovim/releases/latest/download/${asset}"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would download $url to /opt/nvim-linux-${TAR_ARCH}"
    return 0
  fi

  local tmp_dir
  tmp_dir="$(mktemp -d)"
  curl -fsSL "$url" -o "${tmp_dir}/${asset}"
  run_sudo rm -rf "/opt/nvim-linux-${TAR_ARCH}"
  run_sudo tar -C /opt -xzf "${tmp_dir}/${asset}"
  rm -rf "$tmp_dir"
  log_ok "Neovim installed: $(/opt/nvim-linux-${TAR_ARCH}/bin/nvim --version | head -n 1)"
}

install_lazygit() {
  [[ "$OPT_LAZYGIT" -eq 1 ]] || return 0
  log_step "Installing lazygit ($VER_LAZYGIT)"

  local ver="${VER_LAZYGIT#v}"
  local asset="lazygit_${ver}_Linux_${TAR_ARCH}.tar.gz"
  local url="https://github.com/jesseduffield/lazygit/releases/download/v${ver}/${asset}"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would download $url and install to /usr/local/bin/lazygit"
    return 0
  fi

  local tmp_dir
  tmp_dir="$(mktemp -d)"
  curl -fsSL "$url" -o "${tmp_dir}/${asset}"
  tar -C "$tmp_dir" -xzf "${tmp_dir}/${asset}" lazygit
  run_sudo install -D -m 0755 "${tmp_dir}/lazygit" /usr/local/bin/lazygit
  rm -rf "$tmp_dir"
  log_ok "lazygit installed: $(lazygit --version | head -n 1)"
}

install_starship_and_shell() {
  [[ "$OPT_ZSH_STARSHIP" -eq 1 ]] || return 0
  log_step "Installing Starship prompt ($VER_STARSHIP) & configuring Zsh"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would install starship via https://starship.rs/install.sh and set Zsh as default shell"
    return 0
  fi

  curl -fsSL https://starship.rs/install.sh | sh -s -- -y

  local zsh_bin
  zsh_bin="$(command -v zsh)"
  if [[ -n "$zsh_bin" && "${SHELL:-}" != "$zsh_bin" ]]; then
    run_sudo usermod -s "$zsh_bin" "$USER" || log_warn "Could not set default shell automatically; run 'chsh -s $zsh_bin' manually."
  fi
  log_ok "Starship & Zsh configured."
}

configure_iot_usb_permissions() {
  any_iot_usb_selected || return 0
  log_step "Configuring Linux USB/serial permissions (dialout/plugdev + udev rules)"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would add $USER to dialout/plugdev and install 99-platformio-udev.rules"
    return 0
  fi

  local grp
  for grp in dialout plugdev; do
    if getent group "$grp" >/dev/null 2>&1; then
      run_sudo usermod -aG "$grp" "$USER" || true
    fi
  done

  run_sudo mkdir -p /etc/udev/rules.d
  local tmp_rules
  tmp_rules="$(mktemp)"
  curl -fsSL https://raw.githubusercontent.com/platformio/platformio-core/develop/platformio/assets/system/99-platformio-udev.rules -o "$tmp_rules"
  run_sudo install -m 0644 "$tmp_rules" /etc/udev/rules.d/99-platformio-udev.rules
  rm -f "$tmp_rules"

  if command -v udevadm >/dev/null 2>&1 && [[ "$PID1_COMM" == "systemd" ]]; then
    run_sudo udevadm control --reload-rules >/dev/null 2>&1 || true
    run_sudo udevadm trigger >/dev/null 2>&1 || true
  fi

  log_ok "USB/serial groups and udev rules configured."
}

install_iot_platformio() {
  [[ "$OPT_IOT_PLATFORMIO" -eq 1 ]] || return 0
  log_step "Installing PlatformIO Core CLI ($VER_PLATFORMIO)"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would install python3-venv and run get-platformio.py into ~/.platformio/penv"
    return 0
  fi

  run_apt install -y python3-venv python3-pip
  local tmp_pio
  tmp_pio="$(mktemp)"
  curl -fsSL https://raw.githubusercontent.com/platformio/platformio-core-installer/master/get-platformio.py -o "$tmp_pio"
  python3 "$tmp_pio"
  rm -f "$tmp_pio"

  mkdir -p "$HOME/.local/bin"
  ln -sf "$HOME/.platformio/penv/bin/platformio" "$HOME/.local/bin/platformio"
  ln -sf "$HOME/.platformio/penv/bin/pio" "$HOME/.local/bin/pio"
  ln -sf "$HOME/.platformio/penv/bin/piodebuggdb" "$HOME/.local/bin/piodebuggdb" 2>/dev/null || true

  log_ok "PlatformIO installed: $("$HOME/.local/bin/pio" --version 2>/dev/null || echo 'installed in ~/.local/bin/pio')"
}

install_iot_arduino() {
  [[ "$OPT_IOT_ARDUINO" -eq 1 ]] || return 0
  log_step "Installing Arduino CLI ($VER_ARDUINO_CLI)"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would install arduino-cli to ~/.local/bin and update core index"
    return 0
  fi

  mkdir -p "$HOME/.local/bin"
  curl -fsSL https://raw.githubusercontent.com/arduino/arduino-cli/master/install.sh | BINDIR="$HOME/.local/bin" sh
  "$HOME/.local/bin/arduino-cli" core update-index || true
  log_ok "Arduino CLI installed: $("$HOME/.local/bin/arduino-cli" version 2>/dev/null || echo 'installed in ~/.local/bin')"
}

install_iot_micropython() {
  [[ "$OPT_IOT_MICROPYTHON" -eq 1 ]] || return 0
  log_step "Installing MicroPython & Flashing CLI tools (esptool, mpremote, adafruit-ampy)"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would run uv tool install --upgrade for esptool, mpremote, and adafruit-ampy"
    return 0
  fi

  export PATH="$HOME/.local/bin:$PATH"
  command -v uv >/dev/null 2>&1 || die "uv is required to install MicroPython CLI tools."
  uv tool install --upgrade esptool
  uv tool install --upgrade mpremote
  uv tool install --upgrade adafruit-ampy
  log_ok "MicroPython tools installed in ~/.local/bin (esptool, mpremote, ampy)."
}

install_iot_serial() {
  [[ "$OPT_IOT_SERIAL" -eq 1 ]] || return 0
  log_step "Installing Serial Monitors & Debug Probes"

  local iot_pkgs=(picocom openocd dfu-util usbutils)
  if apt-cache show tio >/dev/null 2>&1; then
    iot_pkgs+=(tio)
  fi

  run_apt install -y "${iot_pkgs[@]}"
  log_ok "Installed serial/probe tools: ${iot_pkgs[*]}"
}

install_iot_esp_idf() {
  [[ "$OPT_IOT_ESP_IDF" -eq 1 ]] || return 0
  log_step "Installing Espressif ESP-IDF ($VER_ESP_IDF, targets: $ESP_IDF_TARGETS)"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would install ESP-IDF prerequisites, clone $VER_ESP_IDF to ~/esp/esp-idf, and run ./install.sh $ESP_IDF_TARGETS"
    return 0
  fi

  run_apt install -y git wget flex bison gperf python3 python3-pip python3-venv cmake ninja-build ccache libffi-dev libssl-dev dfu-util libusb-1.0-0

  mkdir -p "$HOME/esp"
  local idf_dir="$HOME/esp/esp-idf"
  if [[ -d "$idf_dir/.git" ]]; then
    log_info "Existing ESP-IDF repo found in $idf_dir; fetching updates and checking out $VER_ESP_IDF..."
    git -C "$idf_dir" fetch --tags --depth 1 origin || true
    if [[ "$VER_ESP_IDF" != "latest" ]]; then
      git -C "$idf_dir" checkout "$VER_ESP_IDF" || true
      git -C "$idf_dir" submodule update --init --recursive --depth 1 || true
    fi
  else
    local clone_args=(--recursive --shallow-submodules --depth 1)
    if [[ "$VER_ESP_IDF" != "latest" ]]; then
      clone_args+=(-b "$VER_ESP_IDF")
    fi
    git clone "${clone_args[@]}" https://github.com/espressif/esp-idf.git "$idf_dir"
  fi

  (cd "$idf_dir" && ./install.sh "$ESP_IDF_TARGETS")
  log_ok "ESP-IDF installed in $idf_dir (activate any time with 'get_idf')."
}

install_iot_mqtt() {
  [[ "$OPT_IOT_MQTT" -eq 1 ]] || return 0
  log_step "Installing & configuring Mosquitto MQTT broker (port $MQTT_PORT, $MQTT_BIND_MODE)"

  run_apt install -y mosquitto mosquitto-clients

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would write /etc/mosquitto/conf.d/99-bootstrap.conf (port $MQTT_PORT, bind $MQTT_BIND_MODE) and enable mosquitto"
    return 0
  fi

  local bind_addr="127.0.0.1"
  [[ "$MQTT_BIND_MODE" == "lan" ]] && bind_addr="0.0.0.0"

  local ts
  ts="$(date +%Y%m%d%H%M%S)"
  local conf_path="/etc/mosquitto/conf.d/99-bootstrap.conf"
  if [[ -f "$conf_path" ]]; then
    run_sudo cp "$conf_path" "${conf_path}.bak.${ts}"
  fi

  local tmp_conf
  tmp_conf="$(mktemp)"
  {
    printf "# Managed by wsl-bootstrap\n"
    printf "listener %s %s\n" "$MQTT_PORT" "$bind_addr"
    if [[ -n "$MQTT_USER_ARG" ]]; then
      printf "allow_anonymous false\n"
      printf "password_file /etc/mosquitto/passwd\n"
    else
      printf "allow_anonymous true\n"
    fi
  } > "$tmp_conf"

  run_sudo mkdir -p /etc/mosquitto/conf.d
  run_sudo install -m 0644 "$tmp_conf" "$conf_path"
  rm -f "$tmp_conf"

  if [[ -n "$MQTT_USER_ARG" ]]; then
    if [[ -f /etc/mosquitto/passwd ]]; then
      run_sudo cp /etc/mosquitto/passwd "/etc/mosquitto/passwd.bak.${ts}"
    fi
    local tmp_pw
    tmp_pw="$(mktemp)"
    chmod 600 "$tmp_pw"
    mosquitto_passwd -b -c "$tmp_pw" "$MQTT_USER_ARG" "$MQTT_PASS_ARG"
    run_sudo install -m 0600 "$tmp_pw" /etc/mosquitto/passwd
    rm -f "$tmp_pw"
    run_sudo chown mosquitto:mosquitto /etc/mosquitto/passwd || true
  fi
  run_sudo chown mosquitto:mosquitto "$conf_path" || true

  if [[ "$PID1_COMM" == "systemd" ]] && command -v systemctl >/dev/null 2>&1; then
    run_sudo systemctl enable --now mosquitto >/dev/null 2>&1 || true
    run_sudo systemctl restart mosquitto || log_warn "Could not restart mosquitto; check 'sudo journalctl -u mosquitto -e'."
  fi

  log_ok "Mosquitto MQTT broker configured on ${bind_addr}:${MQTT_PORT}."
}

install_network_diagnostics() {
  [[ "$OPT_NET_DIAG" -eq 1 ]] || return 0
  log_step "Installing Network Diagnostics CLI tools"

  local net_pkgs=(nmap mtr-tiny iperf3 tcpdump ethtool net-tools iproute2 whois)
  if apt-cache show bind9-dnsutils >/dev/null 2>&1; then
    net_pkgs+=(bind9-dnsutils)
  else
    net_pkgs+=(dnsutils)
  fi

  run_apt install -y "${net_pkgs[@]}"
  log_ok "Installed network diagnostics: ${net_pkgs[*]}"
}

install_network_tailscale() {
  [[ "$OPT_NET_TAILSCALE" -eq 1 ]] || return 0
  log_step "Installing Tailscale ($VER_TAILSCALE)"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would configure Tailscale apt repo and install tailscale"
    return 0
  fi

  local ts_dist
  ts_dist="$(apt_upstream_family)"

  if [[ "$TAILSCALE_REPO_OK" -eq 1 && -n "$DISTRO_CODENAME" ]]; then
    run_sudo mkdir -p --mode=0755 /usr/share/keyrings
    local tmp_gpg tmp_list
    tmp_gpg="$(mktemp)"
    tmp_list="$(mktemp)"
    curl -fsSL "https://pkgs.tailscale.com/stable/${ts_dist}/${DISTRO_CODENAME}.noarmor.gpg" -o "$tmp_gpg"
    curl -fsSL "https://pkgs.tailscale.com/stable/${ts_dist}/${DISTRO_CODENAME}.tailscale-keyring.list" -o "$tmp_list"
    run_sudo install -m 0644 "$tmp_gpg" /usr/share/keyrings/tailscale-archive-keyring.gpg
    run_sudo install -m 0644 "$tmp_list" /etc/apt/sources.list.d/tailscale.list
    rm -f "$tmp_gpg" "$tmp_list"
    run_apt update
    run_apt install -y tailscale
  else
    curl -fsSL https://tailscale.com/install.sh | DEBIAN_FRONTEND=noninteractive sh
  fi

  if [[ "$PID1_COMM" == "systemd" ]] && command -v systemctl >/dev/null 2>&1; then
    run_sudo systemctl enable --now tailscaled || true
  fi
  log_ok "Tailscale installed: $(tailscale version 2>/dev/null | head -n 1 || echo 'installed')"
}

install_network_ssh_server() {
  [[ "$OPT_NET_SSH_SERVER" -eq 1 ]] || return 0
  log_step "Installing & enabling OpenSSH Server"

  run_apt install -y openssh-server
  if [[ "$DRY_RUN" -eq 0 && "$PID1_COMM" == "systemd" ]] && command -v systemctl >/dev/null 2>&1; then
    run_sudo systemctl enable --now ssh >/dev/null 2>&1 || run_sudo systemctl enable --now sshd >/dev/null 2>&1 || true
  fi
  log_ok "OpenSSH Server installed."
}

install_network_ufw() {
  [[ "$OPT_NET_UFW" -eq 1 ]] || return 0
  if [[ "$IS_WSL" -eq 1 ]]; then
    log_warn "Skipping UFW inside WSL2."
    return 0
  fi

  log_step "Configuring UFW Firewall"
  run_apt install -y ufw

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would configure UFW (deny incoming, allow outgoing, allow OpenSSH if enabled)"
    return 0
  fi

  run_sudo ufw default deny incoming
  run_sudo ufw default allow outgoing
  if [[ "$OPT_NET_SSH_SERVER" -eq 1 || -n "${SSH_CONNECTION:-}" ]] || systemctl is-active --quiet ssh 2>/dev/null; then
    run_sudo ufw allow OpenSSH
  fi
  if [[ "$OPT_NET_TAILSCALE" -eq 1 ]] || command -v tailscale >/dev/null 2>&1; then
    run_sudo ufw allow in on tailscale0 || true
  fi
  if [[ "$OPT_IOT_MQTT" -eq 1 && "$MQTT_BIND_MODE" == "lan" ]]; then
    run_sudo ufw allow "${MQTT_PORT}/tcp" || true
  fi
  run_sudo ufw --force enable
  log_ok "UFW firewall enabled."
}

apply_network_ip_config() {
  [[ "$OPT_NET_IP_CONFIG" -eq 1 ]] || return 0
  if [[ "$IS_WSL" -eq 1 ]]; then
    log_warn "Skipping interface IP/DHCP configuration inside WSL2."
    return 0
  fi

  local mgr
  mgr="$(detect_net_manager)"
  log_step "Configuring IP settings on $NET_IFACE_ARG ($NET_MODE_ARG via $mgr)"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would configure $NET_IFACE_ARG ($NET_MODE_ARG) via $mgr"
    return 0
  fi

  local ts
  ts="$(date +%Y%m%d%H%M%S)"

  case "$mgr" in
    netplan)
      local renderer="networkd"
      systemctl is-active --quiet NetworkManager 2>/dev/null && renderer="NetworkManager"
      local bak_dir="/etc/netplan/backups.${ts}"
      if compgen -G "/etc/netplan/*.yaml" >/dev/null 2>&1; then
        run_sudo mkdir -p "$bak_dir"
        run_sudo cp /etc/netplan/*.yaml "$bak_dir/" || true
      fi

      local tmp_yaml
      tmp_yaml="$(mktemp)"
      {
        printf "network:\n"
        printf "  version: 2\n"
        printf "  renderer: %s\n" "$renderer"
        printf "  ethernets:\n"
        printf "    %s:\n" "$NET_IFACE_ARG"
        if [[ "$NET_MODE_ARG" == "static" ]]; then
          printf "      dhcp4: false\n"
          printf "      dhcp6: false\n"
          printf "      addresses:\n"
          printf "        - %s\n" "$NET_IP_ARG"
          if [[ -n "$NET_GW_ARG" ]]; then
            printf "      routes:\n"
            printf "        - to: default\n"
            printf "          via: %s\n" "$NET_GW_ARG"
          fi
        else
          printf "      dhcp4: true\n"
        fi
        if [[ -n "$NET_DNS_ARG" ]]; then
          printf "      nameservers:\n"
          printf "        addresses:\n"
          local IFS=','
          local -a dns_list
          read -r -a dns_list <<<"$NET_DNS_ARG"
          local d
          for d in "${dns_list[@]}"; do
            d="${d// /}"
            [[ -n "$d" ]] && printf "          - %s\n" "$d"
          done
        fi
      } > "$tmp_yaml"

      run_sudo install -m 0600 "$tmp_yaml" "/etc/netplan/99-bootstrap-${NET_IFACE_ARG}.yaml"
      rm -f "$tmp_yaml"

      if [[ "$AUTO_YES" -eq 0 && "$NON_INTERACTIVE" -eq 0 ]]; then
        run_tty run_sudo netplan try || log_warn "netplan try timed out or was cancelled; previous config preserved."
      else
        run_sudo netplan apply
      fi
      ;;

    networkmanager)
      local con_name
      con_name="$(nmcli -t -f NAME,DEVICE con show --active 2>/dev/null | awk -F: -v dev="$NET_IFACE_ARG" '$2==dev {print $1; exit}')"
      if [[ -z "$con_name" ]]; then
        con_name="$(nmcli -t -f NAME,DEVICE con show 2>/dev/null | awk -F: -v dev="$NET_IFACE_ARG" '$2==dev {print $1; exit}')"
      fi
      if [[ -z "$con_name" ]]; then
        con_name="bootstrap-${NET_IFACE_ARG}"
        run_sudo nmcli con add type ethernet ifname "$NET_IFACE_ARG" con-name "$con_name"
      fi

      if [[ "$NET_MODE_ARG" == "static" ]]; then
        local nm_args=(ipv4.method manual ipv4.addresses "$NET_IP_ARG")
        [[ -n "$NET_GW_ARG" ]] && nm_args+=(ipv4.gateway "$NET_GW_ARG")
        if [[ -n "$NET_DNS_ARG" ]]; then
          nm_args+=(ipv4.dns "$NET_DNS_ARG" ipv4.ignore-auto-dns yes)
        fi
        run_sudo nmcli con mod "$con_name" "${nm_args[@]}"
      else
        local nm_args=(ipv4.method auto ipv4.addresses "" ipv4.gateway "")
        if [[ -n "$NET_DNS_ARG" ]]; then
          nm_args+=(ipv4.dns "$NET_DNS_ARG" ipv4.ignore-auto-dns yes)
        else
          nm_args+=(ipv4.dns "" ipv4.ignore-auto-dns no)
        fi
        run_sudo nmcli con mod "$con_name" "${nm_args[@]}"
      fi
      run_sudo nmcli con up "$con_name"
      ;;

    ifupdown)
      run_sudo cp /etc/network/interfaces "/etc/network/interfaces.bak.${ts}"
      run_sudo mkdir -p /etc/network/interfaces.d
      local tmp_if
      tmp_if="$(mktemp)"
      {
        printf "auto %s\n" "$NET_IFACE_ARG"
        if [[ "$NET_MODE_ARG" == "static" ]]; then
          printf "iface %s inet static\n" "$NET_IFACE_ARG"
          printf "    address %s\n" "$NET_IP_ARG"
          [[ -n "$NET_GW_ARG" ]] && printf "    gateway %s\n" "$NET_GW_ARG"
        else
          printf "iface %s inet dhcp\n" "$NET_IFACE_ARG"
        fi
        if [[ -n "$NET_DNS_ARG" ]]; then
          printf "    dns-nameservers %s\n" "${NET_DNS_ARG//,/ }"
        fi
      } > "$tmp_if"
      run_sudo install -m 0644 "$tmp_if" "/etc/network/interfaces.d/99-bootstrap-${NET_IFACE_ARG}"
      rm -f "$tmp_if"
      run_sudo systemctl restart networking >/dev/null 2>&1 || { run_sudo ifdown "$NET_IFACE_ARG" || true; run_sudo ifup "$NET_IFACE_ARG"; }
      ;;

    *)
      die "Could not detect Netplan, NetworkManager, or ifupdown for configuring $NET_IFACE_ARG." ;;
  esac

  log_ok "Network interface $NET_IFACE_ARG configured ($NET_MODE_ARG)."
}

write_shell_rc_block() {
  local rc_file="$1" shell_kind="$2"
  local start_marker="# >>> wsl-bootstrap >>>"
  local end_marker="# <<< wsl-bootstrap <<<"

  local block
  block="$(cat <<EOF
${start_marker}
# Managed by wsl-bootstrap — edits inside this block are replaced on re-run.
export PATH="\$HOME/.local/bin:\$HOME/.opencode/bin:\$HOME/.bun/bin:\$HOME/.local/share/pnpm:/opt/nvim-linux-${TAR_ARCH}/bin:\$PATH"

if [ -d "\$HOME/.local/share/fnm" ]; then
  export PATH="\$HOME/.local/share/fnm:\$PATH"
  eval "\$(fnm env --use-on-cd --shell ${shell_kind})"
fi
EOF
)"
  if [[ "$OPT_ZSH_STARSHIP" -eq 1 ]]; then
    block+=$'\n'"if command -v starship >/dev/null 2>&1; then eval \"\$(starship init ${shell_kind})\"; fi"
  fi
  if [[ "$OPT_IOT_ESP_IDF" -eq 1 || -f "$HOME/esp/esp-idf/export.sh" ]]; then
    block+=$'\n'"alias get_idf='. \"\$HOME/esp/esp-idf/export.sh\"'"
  fi
  block+=$'\n'"${end_marker}"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would update managed PATH/tool block in $rc_file"
    return 0
  fi

  touch "$rc_file"
  local tmp
  tmp="$(mktemp)"
  awk -v s="$start_marker" -v e="$end_marker" '
    $0 == s { skip=1; next }
    $0 == e { skip=0; next }
    !skip { print }
  ' "$rc_file" > "$tmp"
  printf '\n%s\n' "$block" >> "$tmp"
  mv "$tmp" "$rc_file"
}

configure_shell_profiles() {
  log_step "Updating shell startup files (~/.bashrc / ~/.zshrc)"
  write_shell_rc_block "$HOME/.bashrc" "bash"
  if [[ "$OPT_ZSH_STARSHIP" -eq 1 || -f "$HOME/.zshrc" ]]; then
    write_shell_rc_block "$HOME/.zshrc" "zsh"
  fi
  log_ok "Shell profiles updated idempotently."
}

setup_github_auth_and_ssh() {
  [[ "$DRY_RUN" -eq 0 && "$AUTO_YES" -eq 0 && "$NON_INTERACTIVE" -eq 0 ]] || return 0
  [[ "$OPT_GH_CLI" -eq 1 || "$OPT_GIT_CONFIG" -eq 1 ]] || return 0

  log_step "Optional SSH key & GitHub CLI authentication"

  if [[ -f "$HOME/.ssh/id_ed25519" || -f "$HOME/.ssh/id_rsa" ]]; then
    log_ok "Existing SSH key detected in ~/.ssh (skipping key generation)."
  else
    local ssh_ans=""
    prompt_read "Generate an SSH key (~/.ssh/id_ed25519) for GitHub? ('y' for SSH, 'n' if using HTTPS) [y/N]: " ssh_ans
    if [[ "$ssh_ans" =~ ^[Yy]$ ]]; then
      mkdir -p "$HOME/.ssh"
      chmod 700 "$HOME/.ssh"
      local ssh_comment
      ssh_comment="${GIT_EMAIL_ARG:-$(git config --global user.email 2>/dev/null || echo "${USER}@${TARGET_HOSTNAME}")}"
      run_tty ssh-keygen -t ed25519 -C "$ssh_comment" -f "$HOME/.ssh/id_ed25519" || log_warn "SSH key generation skipped or cancelled."
    fi
  fi

  if [[ "$OPT_GH_CLI" -eq 1 ]] && command -v gh >/dev/null 2>&1; then
    if gh auth status >/dev/null 2>&1; then
      log_ok "GitHub CLI (gh) is already authenticated."
      if ! gh auth status 2>&1 | grep -q "workflow"; then
        local wf_ans=""
        prompt_read "Add 'workflow' scope to gh so you can push .github/workflows files? [y/N]: " wf_ans
        if [[ "$wf_ans" =~ ^[Yy]$ ]]; then
          run_tty gh auth refresh -h github.com -s workflow || log_warn "Could not refresh gh scopes; run 'gh auth refresh -h github.com -s workflow' later if needed."
        fi
      fi
    else
      local gh_ans=""
      prompt_read "Authenticate GitHub CLI now ('gh auth login --scopes workflow')? [Y/n]: " gh_ans
      if [[ -z "$gh_ans" || "$gh_ans" =~ ^[Yy]$ ]]; then
        run_tty gh auth login --scopes workflow || log_warn "GitHub login was skipped or incomplete; you can run 'gh auth login --scopes workflow' later."
      fi
    fi

    if gh auth status >/dev/null 2>&1; then
      gh auth setup-git >/dev/null 2>&1 || true
      log_ok "Git configured to authenticate HTTPS remotes via GitHub CLI (gh)."
    fi
  fi
}

print_final_report() {
  echo ""
  printf "%s==================== Bootstrap Complete ====================%s\n" "$C_BOLD$C_GREEN" "$C_RESET"
  printf "  Permanent Hostname : %s\n" "$TARGET_HOSTNAME"
  if [[ "$IS_WSL" -eq 1 ]]; then
    printf "  /etc/wsl.conf      : Updated (systemd=true, hostname=%s, generateHosts=false)\n" "$TARGET_HOSTNAME"
  else
    printf "  Environment        : Native Linux / VM\n"
  fi
  echo ""
  if [[ "$IS_WSL" -eq 1 && "$DRY_RUN" -eq 0 ]]; then
    printf "%sIMPORTANT — Restart this WSL distro to activate the permanent hostname & systemd:%s\n" "$C_YELLOW$C_BOLD" "$C_RESET"
    printf "  Next time you open this distro after terminating it, hostname will be '%s'.\n" "$TARGET_HOSTNAME"
    printf "  1. Type %sexit%s to close this WSL session cleanly\n" "$C_CYAN" "$C_RESET"
    printf "  2. In PowerShell, run:\n"
    printf "       %swsl --terminate %s%s\n" "$C_CYAN" "${WSL_DISTRO:-<distro-name>}" "$C_RESET"
    printf "  3. Reopen with: %swsl -d %s%s\n" "$C_CYAN" "${WSL_DISTRO:-<distro-name>}" "$C_RESET"
  fi
  echo ""
  if [[ "$IS_WSL" -eq 1 ]]; then
    printf "Next steps (after reopening WSL):\n"
  else
    printf "Next steps (open a new shell or run 'exec \$SHELL -l'):\n"
  fi
  [[ "$OPT_OPENCODE" -eq 1 ]]    && printf "  • Run %sopencode%s to authenticate & start coding\n" "$C_BOLD" "$C_RESET"
  [[ "$OPT_CLAUDE_CODE" -eq 1 ]] && printf "  • Run %sclaude%s to sign in\n" "$C_BOLD" "$C_RESET"
  if [[ "$OPT_GH_CLI" -eq 1 ]] && { ! command -v gh >/dev/null 2>&1 || ! gh auth status >/dev/null 2>&1; }; then
    printf "  • Run %sgh auth login --scopes workflow%s to authenticate GitHub CLI\n" "$C_BOLD" "$C_RESET"
  fi
  [[ "$OPT_IOT_ESP_IDF" -eq 1 ]]    && printf "  • Run %sget_idf%s in any shell before running idf.py\n" "$C_BOLD" "$C_RESET"
  if [[ "$OPT_IOT_MQTT" -eq 1 ]]; then
    if [[ -n "$MQTT_USER_ARG" ]]; then
      printf "  • Test MQTT broker: %smosquitto_sub -h localhost -p %s -u %s -P '<pass>' -t 'test/#'%s\n" "$C_CYAN" "$MQTT_PORT" "$MQTT_USER_ARG" "$C_RESET"
    else
      printf "  • Test MQTT broker: %smosquitto_sub -h localhost -p %s -t 'test/#'%s\n" "$C_CYAN" "$MQTT_PORT" "$C_RESET"
    fi
  fi
  [[ "$OPT_NET_TAILSCALE" -eq 1 ]]  && printf "  • Run %ssudo tailscale up%s to join your Tailscale tailnet\n" "$C_BOLD" "$C_RESET"
  [[ "$OPT_NET_SSH_SERVER" -eq 1 ]] && printf "  • SSH server enabled (verify with: %ssudo systemctl status ssh%s)\n" "$C_BOLD" "$C_RESET"
  [[ "$OPT_NET_UFW" -eq 1 ]]        && printf "  • UFW firewall active (check rules with: %ssudo ufw status verbose%s)\n" "$C_BOLD" "$C_RESET"
  if any_iot_usb_selected; then
    if [[ "$IS_WSL" -eq 1 ]]; then
      local usbipd_hint="not detected on Windows PATH"
      if [[ -n "$(find_windows_exe "usbipd.exe" "/mnt/c/Program Files/usbipd-win/usbipd.exe")" ]]; then
        usbipd_hint="detected on Windows"
      fi
      printf "  • USB boards in WSL2 (%s): attach from Windows Admin PowerShell via:\n" "$usbipd_hint"
      printf "      %susbipd list%s  ->  %susbipd attach --wsl --busid <BUSID>%s\n" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
    else
      printf "  • Log out and back in once so %sdialout/plugdev%s group permissions apply to USB serial ports.\n" "$C_BOLD" "$C_RESET"
    fi
  fi
  if [[ "$LOGGING_ACTIVE" -eq 1 ]]; then
    printf "  • Run log saved to: %s\n" "$LOG_FILE"
  fi
  printf "%s============================================================%s\n" "$C_BOLD$C_GREEN" "$C_RESET"
}

# ----------------------------- Main Entrypoint ------------------------------
main() {
  parse_args "$@"
  setup_colors
  require_non_root_user
  detect_system
  apply_preset
  prompt_hostname
  interactive_menu
  enforce_dependencies
  resolve_live_versions
  print_preflight_summary

  if [[ "$DRY_RUN" -eq 1 ]]; then
    configure_wsl_hostname
    exit 0
  fi

  start_run_logging
  configure_wsl_hostname
  install_base_packages
  install_gh_cli
  configure_git
  install_node_fnm
  install_pnpm
  install_bun
  install_uv_python
  install_ai_tools
  install_docker_engine
  install_neovim
  install_lazygit
  configure_iot_usb_permissions
  install_iot_platformio
  install_iot_arduino
  install_iot_micropython
  install_iot_serial
  install_iot_esp_idf
  install_iot_mqtt
  install_network_diagnostics
  install_network_tailscale
  install_network_ssh_server
  install_network_ufw
  apply_network_ip_config
  install_starship_and_shell
  configure_shell_profiles
  setup_github_auth_and_ssh
  print_final_report
}

main "$@"
