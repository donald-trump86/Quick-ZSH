#!/usr/bin/env bash
# ==============================================================================
# Quick-ZSH: Automated Production-Grade Zsh + Oh My Zsh + Powerlevel10k Installer
# Repository: https://github.com/donald-trump86/Quick-ZSH
# License: MIT
# ==============================================================================

set -euo pipefail

# ------------------------------------------------------------------------------
# Global Variables and Defaults
# ------------------------------------------------------------------------------
MIRROR_CONFIGURED="${USE_MIRROR:+1}"
USE_MIRROR="${USE_MIRROR:-0}"
INSTALL_FONT="${INSTALL_FONT:-0}"
UNATTENDED="${UNATTENDED:-0}"
SKIP_CHSH="${SKIP_CHSH:-0}"
GH_MIRROR_PREFIX="${GH_MIRROR_PREFIX:-https://ghfast.top/}"
LAST_BACKUP=""
OVERWRITE_P10K="${OVERWRITE_P10K:-}"
RESTORE_BACKUP=0
TEMPORARY_PATHS=()

# Modular Feature Toggles (1 = Enable, 0 = Disable)
ENABLE_P10K="${ENABLE_P10K:-1}"
ENABLE_AUTOSUGGESTIONS="${ENABLE_AUTOSUGGESTIONS:-1}"
ENABLE_SYNTAX_HIGHLIGHTING="${ENABLE_SYNTAX_HIGHLIGHTING:-1}"
ENABLE_COMPLETIONS="${ENABLE_COMPLETIONS:-1}"

EXPLICIT_FLAGS_PASSED=0
CUSTOM_INTERACTIVE=0
TTY_INPUT=""

# Installation permissions. These are plain assignments on purpose: a value
# inherited from the environment must never grant permission to modify
# configuration or to change the login shell.
PRESET=plain
APPLY_PRESET=0
CHSH_REQUESTED=0
CONFIG_AUTHORIZED=0
CONFIG_CANDIDATES=()
CONFIG_BACKUPS=()
CONFIG_WRITTEN=()
CONFIG_STATUS=not-applied
COMPONENT_STATUS=not-started
FONT_STATUS=not-started
CUSTOM_APPEARANCE=0
SHELL_CHANGE_STATUS=unchanged

# Track explicit p10k overwrite choices so conflicting flags can be rejected.
KEEP_P10K_PASSED=0
OVERWRITE_P10K_PASSED=0

# ------------------------------------------------------------------------------
# Colors and Styling
# ------------------------------------------------------------------------------
if [[ -t 1 ]] && [[ "${TERM:-dumb}" != "dumb" ]] && [[ -z "${NO_COLOR:-}" ]]; then
  BOLD='\033[1m'
  DIM='\033[2m'
  GREEN='\033[32m'
  BLUE='\033[34m'
  YELLOW='\033[33m'
  RED='\033[31m'
  CYAN='\033[36m'
  RESET='\033[0m'
else
  BOLD=''
  DIM=''
  GREEN=''
  BLUE=''
  YELLOW=''
  RED=''
  CYAN=''
  RESET=''
fi

log_info() {
  printf "${BLUE}${BOLD}[INFO]${RESET} %s\n" "$*"
}

log_step() {
  printf "\n${CYAN}${BOLD}==>${RESET} ${BOLD}%s${RESET}\n" "$*"
}

log_success() {
  printf "${GREEN}${BOLD}[SUCCESS]${RESET} %s\n" "$*"
}

log_warn() {
  printf "${YELLOW}${BOLD}[WARN]${RESET} %s\n" "$*" >&2
}

log_error() {
  printf "${RED}${BOLD}[ERROR]${RESET} %s\n" "$*" >&2
}

# ------------------------------------------------------------------------------
# Welcome Banner
# ------------------------------------------------------------------------------
print_banner() {
  printf "\n${CYAN}${BOLD}"
  cat <<'EOF'
   ____        _      __          __________  __  __
  / __ \__  __(_)____/ /__       /__  / ___/ / / / /
 / / / / / / / / ___/ //_/         / /\__ \ / /_/ / 
/ /_/ / /_/ / / /__/ ,<           / /___/ // __  /  
\___\_\__,_/_/\___/_/|_|         /_//____//_/ /_/   
EOF
  printf "${RESET}\n"
  printf "  ${BOLD}Automated Production-Grade Zsh Environment Installer${RESET}\n\n"
}

# ------------------------------------------------------------------------------
# CLI Help and Argument Parsing
# ------------------------------------------------------------------------------
print_help() {
  cat <<'EOF'
Quick-ZSH Installer
Automated production-grade modular installer for Zsh, Oh My Zsh, Powerlevel10k, and popular plugins.

Usage:
  install.sh [options]
  bash -c "$(curl -fsSL https://raw.githubusercontent.com/donald-trump86/Quick-ZSH/main/install.sh)" -- [options]

Prerequisites:
  zsh, git and curl must already be installed. Quick-ZSH only checks for missing
  dependencies and reports which ones an administrator should install; it never
  installs packages and never escalates with sudo or doas. Nothing is changed
  when a dependency is missing.

Interactive Setup:
  Choose whether to use a GitHub mirror, then select an installation profile.
  USE_MIRROR=0|1 or --mirror skips the mirror question.
  Unattended mode or no terminal: direct downloads, theme and plugins enabled,
  fonts disabled unless explicitly selected.

Core Options:
  -m, --mirror                Use GitHub proxy/mirror acceleration (for fast download in China)
  -a, --all                   Install all components (Powerlevel10k + 3 Plugins + Meslo Fonts)
  -c, --custom                Interactive custom setup (choose individual components)
  -u, -y, --yes, --unattended Run in non-interactive / automated mode
  --skip-chsh                 Compatibility no-op; the login shell is never
                              changed unless --chsh is given
  --chsh                      Request changing the current user's login shell to zsh
                              (interactive terminal only, requires the target in
                              /etc/shells, never elevates; cannot prompt in
                              unattended mode)
  --preset=plain|pretty       Prompt appearance (default: plain, no special font required)
  --apply-preset              Allow applying the selected preset to existing configuration
  --restore                   Interactively restore a .zshrc or .p10k.zsh backup and exit
  -h, --help                  Show this help message and exit

Theme Selection:
  --with-p10k, --p10k         Enable Powerlevel10k theme (default: enabled)
  --no-p10k, --skip-p10k      Disable Powerlevel10k theme (uses standard OMZ theme)
  --overwrite-p10k            Apply the selected preset to an existing .p10k.zsh
                              (the default once installation is authorized)
  --keep-p10k                 Retain an existing .p10k.zsh; the result is a
                              custom appearance, not a standard preset

Plugin Selection:
  --plugins=<list>            Specify plugins to enable (comma-separated: autosuggestions,syntax-highlighting,completions,all,none)
  --with-autosuggestions      Enable zsh-autosuggestions
  --no-autosuggestions        Disable zsh-autosuggestions
  --with-syntax-highlighting  Enable zsh-syntax-highlighting
  --no-syntax-highlighting    Disable zsh-syntax-highlighting
  --with-completions          Enable zsh-completions
  --no-completions            Disable zsh-completions

Font Options:
  -f, --with-font             Automatically download and install MesloLGS NF fonts
  --no-font, --skip-font      Skip font installation

Environment Variables:
  USE_MIRROR=0|1              Choose direct downloads / mirror acceleration without prompting
  ENABLE_P10K=1|0             Enable / disable Powerlevel10k theme
  ENABLE_AUTOSUGGESTIONS=1|0  Enable / disable zsh-autosuggestions
  ENABLE_SYNTAX_HIGHLIGHTING=1|0 Enable / disable zsh-syntax-highlighting
  ENABLE_COMPLETIONS=1|0      Enable / disable zsh-completions
  INSTALL_FONT=1|0            Enable / disable MesloLGS NF font installation
  UNATTENDED=1                Non-interactive execution mode
  SKIP_CHSH=1                 Do not attempt to change default shell
  GH_MIRROR_PREFIX            Custom proxy prefix (default: https://ghfast.top/)
  OVERWRITE_P10K=0|1          Keep / replace an existing Powerlevel10k configuration

Downloads are attempted up to 3 times per source. After failure, interactive
setup offers one switch between GitHub and the mirror for this and later downloads.
Existing custom plugins are retained; selected Quick-ZSH plugins are merged in.
EOF
}

parse_args() {
  # Handle when invoked via `bash -c "..." --option` where $0 holds the first flag
  if [[ "$0" == -* ]] && [[ "$0" != "--" ]]; then
    set -- "$0" "$@"
  fi

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --)
        shift
        ;;
      -m|--mirror)
        USE_MIRROR=1
        MIRROR_CONFIGURED=1
        shift
        ;;
      -a|--all)
        ENABLE_P10K=1
        ENABLE_AUTOSUGGESTIONS=1
        ENABLE_SYNTAX_HIGHLIGHTING=1
        ENABLE_COMPLETIONS=1
        INSTALL_FONT=1
        EXPLICIT_FLAGS_PASSED=1
        shift
        ;;
      -f|--with-font|--font)
        INSTALL_FONT=1
        EXPLICIT_FLAGS_PASSED=1
        shift
        ;;
      --no-font|--skip-font)
        INSTALL_FONT=0
        EXPLICIT_FLAGS_PASSED=1
        shift
        ;;
      --with-p10k|--p10k)
        ENABLE_P10K=1
        EXPLICIT_FLAGS_PASSED=1
        shift
        ;;
      --no-p10k|--skip-p10k)
        ENABLE_P10K=0
        EXPLICIT_FLAGS_PASSED=1
        shift
        ;;
      --with-autosuggestions)
        ENABLE_AUTOSUGGESTIONS=1
        EXPLICIT_FLAGS_PASSED=1
        shift
        ;;
      --no-autosuggestions)
        ENABLE_AUTOSUGGESTIONS=0
        EXPLICIT_FLAGS_PASSED=1
        shift
        ;;
      --with-syntax-highlighting)
        ENABLE_SYNTAX_HIGHLIGHTING=1
        EXPLICIT_FLAGS_PASSED=1
        shift
        ;;
      --no-syntax-highlighting)
        ENABLE_SYNTAX_HIGHLIGHTING=0
        EXPLICIT_FLAGS_PASSED=1
        shift
        ;;
      --with-completions)
        ENABLE_COMPLETIONS=1
        EXPLICIT_FLAGS_PASSED=1
        shift
        ;;
      --no-completions)
        ENABLE_COMPLETIONS=0
        EXPLICIT_FLAGS_PASSED=1
        shift
        ;;
      --plugins=*)
        local plugins_arg="${1#*=}"
        ENABLE_AUTOSUGGESTIONS=0
        ENABLE_SYNTAX_HIGHLIGHTING=0
        ENABLE_COMPLETIONS=0
        local p
        local p_arr=()
        IFS=',' read -ra p_arr <<< "$plugins_arg"
        if [[ ${#p_arr[@]} -eq 0 ]]; then
          log_error "--plugins requires at least one plugin name."
          exit 1
        fi
        for p in "${p_arr[@]}"; do
          case "$p" in
            all)
              ENABLE_AUTOSUGGESTIONS=1
              ENABLE_SYNTAX_HIGHLIGHTING=1
              ENABLE_COMPLETIONS=1
              ;;
            none)
              ENABLE_AUTOSUGGESTIONS=0
              ENABLE_SYNTAX_HIGHLIGHTING=0
              ENABLE_COMPLETIONS=0
              ;;
            autosuggestions|zsh-autosuggestions)
              ENABLE_AUTOSUGGESTIONS=1
              ;;
            syntax-highlighting|zsh-syntax-highlighting)
              ENABLE_SYNTAX_HIGHLIGHTING=1
              ;;
            completions|zsh-completions)
              ENABLE_COMPLETIONS=1
              ;;
            *)
              log_error "Unknown plugin in --plugins list: $p"
              log_error "Valid names: autosuggestions, syntax-highlighting, completions, all, none."
              exit 1
              ;;
          esac
        done
        EXPLICIT_FLAGS_PASSED=1
        shift
        ;;
      -c|--custom)
        CUSTOM_INTERACTIVE=1
        shift
        ;;
      -u|-y|--yes|--unattended)
        UNATTENDED=1
        shift
        ;;
      --skip-chsh|--no-chsh)
        SKIP_CHSH=1
        shift
        ;;
      --restore)
        RESTORE_BACKUP=1
        shift
        ;;
      --overwrite-p10k)
        OVERWRITE_P10K=1
        OVERWRITE_P10K_PASSED=1
        shift
        ;;
      --keep-p10k)
        OVERWRITE_P10K=0
        KEEP_P10K_PASSED=1
        shift
        ;;
      --preset=*)
        local preset="${1#*=}"
        case "$preset" in
          plain|pretty) PRESET="$preset" ;;
          *)
            log_error "Invalid --preset value: $preset"
            log_error "Valid values: --preset=plain, --preset=pretty"
            exit 1
            ;;
        esac
        EXPLICIT_FLAGS_PASSED=1
        shift
        ;;
      --apply-preset)
        APPLY_PRESET=1
        shift
        ;;
      --chsh)
        CHSH_REQUESTED=1
        shift
        ;;
      -h|--help)
        print_help
        exit 0
        ;;
      *)
        log_error "Unknown option: $1"
        log_error "Run 'install.sh --help' for the list of supported options."
        exit 1
        ;;
    esac
  done

  if [[ "$CHSH_REQUESTED" == "1" && "$SKIP_CHSH" == "1" ]]; then
    log_error "--chsh conflicts with --skip-chsh/--no-chsh. Pass only one of them."
    exit 1
  fi
  if [[ "$KEEP_P10K_PASSED" == "1" && "$OVERWRITE_P10K_PASSED" == "1" ]]; then
    log_error "--keep-p10k conflicts with --overwrite-p10k. Pass only one of them."
    exit 1
  fi
}

# ------------------------------------------------------------------------------
# Interactive Setup Menu
# ------------------------------------------------------------------------------
setup_interactive_input() {
  TTY_INPUT=""
  if [[ "$UNATTENDED" == "1" ]]; then
    return 0
  fi

  # /dev/tty can exist without a controlling terminal (for example, in CI).
  if ( : < /dev/tty ) 2>/dev/null; then
    TTY_INPUT="/dev/tty"
  elif [[ -t 0 ]]; then
    TTY_INPUT="/dev/stdin"
  fi
}

prompt_yes_no() {
  local variable="$1" prompt="$2" default="$3"
  local answer hint="y/N"
  [[ "$default" == "1" ]] && hint="Y/n"

  while true; do
    printf "${CYAN}${BOLD}[?]${RESET} %s [%s]: " "$prompt" "$hint"
    if ! read -r answer < "$TTY_INPUT"; then
      log_error "Terminal input closed; installation cancelled."
      exit 1
    fi
    answer="${answer//[[:space:]]/}"
    case "$answer" in
      '') printf -v "$variable" '%s' "$default"; return 0 ;;
      [yY]|[yY][eE][sS]) printf -v "$variable" '%s' 1; return 0 ;;
      [nN]|[nN][oO]) printf -v "$variable" '%s' 0; return 0 ;;
      *) log_warn "Please enter y or n." ;;
    esac
  done
}

select_download_source() {
  if [[ -n "$TTY_INPUT" ]] && [[ "$MIRROR_CONFIGURED" != "1" ]]; then
    log_step "Download source"
    log_info "Mirror: $GH_MIRROR_PREFIX (GitHub downloads only)."
    prompt_yes_no USE_MIRROR "Use a GitHub mirror for downloads in mainland China?" 0
  fi

  if [[ "$USE_MIRROR" == "1" ]]; then
    log_info "Mirror acceleration enabled (Proxy: $GH_MIRROR_PREFIX)."
  else
    log_info "Download source: GitHub (direct)."
  fi
}

interactive_menu() {
  if [[ -z "$TTY_INPUT" ]] || { [[ "$EXPLICIT_FLAGS_PASSED" == "1" ]] && [[ "$CUSTOM_INTERACTIVE" != "1" ]]; }; then
    return 0
  fi

  log_step "Installation setup"

  if [[ "$CUSTOM_INTERACTIVE" != "1" ]]; then
    printf " ${BOLD}Please select an installation profile:${RESET}\n"
    printf "  ${GREEN}[1]${RESET} ${BOLD}Plain${RESET}  : Powerlevel10k ASCII + All 3 Plugins (No Fonts; ${CYAN}Default${RESET})\n"
    printf "  ${GREEN}[2]${RESET} ${BOLD}Pretty${RESET} : Powerlevel10k Rainbow + All 3 Plugins (No Fonts by Default)\n"
    printf "  ${GREEN}[3]${RESET} ${BOLD}Custom${RESET} : Choose theme, plugins, and fonts individually\n"
    printf "\n"
    local choice=""
    while true; do
      printf "${CYAN}${BOLD}[?]${RESET} Enter choice [1-3] (Default: 1): "
      if ! read -r choice < "$TTY_INPUT"; then
        log_error "Terminal input closed; installation cancelled."
        exit 1
      fi
      choice="${choice//[[:space:]]/}"
      case "$choice" in
        ''|1|2|3) break ;;
        *) log_warn "Please enter 1, 2, or 3." ;;
      esac
    done

    case "$choice" in
      2)
        PRESET=pretty
        ENABLE_P10K=1
        ENABLE_AUTOSUGGESTIONS=1
        ENABLE_SYNTAX_HIGHLIGHTING=1
        ENABLE_COMPLETIONS=1
        log_info "Profile selected: Pretty (Powerlevel10k Rainbow + all plugins, no fonts by default)."
        return 0
        ;;
      3)
        CUSTOM_INTERACTIVE=1
        ;;
      ''|1)
        PRESET=plain
        ENABLE_P10K=1
        ENABLE_AUTOSUGGESTIONS=1
        ENABLE_SYNTAX_HIGHLIGHTING=1
        ENABLE_COMPLETIONS=1
        log_info "Profile selected: Plain (Powerlevel10k ASCII + all plugins, no fonts by default)."
        return 0
        ;;
    esac
  fi

  # Custom component selection
  printf "\n${CYAN}${BOLD}--- Custom Component Selection ---${RESET}\n\n"

  prompt_yes_no ENABLE_P10K "Install Powerlevel10k theme with the selected $PRESET preset?" 1
  prompt_yes_no ENABLE_AUTOSUGGESTIONS "Install zsh-autosuggestions (history suggestions)?" 1
  prompt_yes_no ENABLE_SYNTAX_HIGHLIGHTING "Install zsh-syntax-highlighting (real-time syntax colors)?" 1
  prompt_yes_no ENABLE_COMPLETIONS "Install zsh-completions (extended tab completion library)?" 1
  prompt_yes_no INSTALL_FONT "Download & install MesloLGS NF font family?" 0

  printf "\n"
}

# ------------------------------------------------------------------------------
# Helper Functions
# ------------------------------------------------------------------------------
proxy_url() {
  local target_url="$1"
  local prefix="${GH_MIRROR_PREFIX%/}"
  # Normalize existing remotes to avoid nesting the same proxy on repeated runs.
  target_url="${target_url#"$prefix/"}"
  if [[ "${USE_MIRROR}" == "1" ]] && [[ "$target_url" == https://github.com/* || "$target_url" == https://raw.githubusercontent.com/* ]]; then
    printf "%s/%s\n" "$prefix" "$target_url"
  else
    printf "%s\n" "$target_url"
  fi
}

retry_download() {
  local original_url="$1"
  shift
  local attempt switched=0 switch_source=0 next_source direct_url
  direct_url="${original_url#"${GH_MIRROR_PREFIX%/}/"}"

  while true; do
    for attempt in 1 2 3; do
      if "$@" "$(proxy_url "$original_url")"; then
        return 0
      fi
      log_warn "Download attempt $attempt/3 failed: $(proxy_url "$original_url")"
      [[ "$attempt" == "3" ]] || sleep 1
    done

    if [[ -z "$TTY_INPUT" || "$switched" == "1" ]] ||
       [[ "$direct_url" != https://github.com/* && "$direct_url" != https://raw.githubusercontent.com/* ]]; then
      return 1
    fi
    next_source="the mirror ($GH_MIRROR_PREFIX)"
    [[ "$USE_MIRROR" == "1" ]] && next_source="GitHub directly"
    prompt_yes_no switch_source "Download failed. Switch to $next_source for this and later downloads?" 0
    [[ "$switch_source" == "1" ]] || return 1
    USE_MIRROR=$((1 - USE_MIRROR))
    switched=1
  done
}

fetch_file() {
  local destination="$1" url="$2"
  curl -fsSL --connect-timeout 10 --max-time 120 "$url" -o "$destination"
}

download_file() {
  local url="$1" destination="$2" temporary
  temporary="$(mktemp "${destination}.download.XXXXXX")" || return 1
  TEMPORARY_PATHS+=("$temporary")
  if retry_download "$url" fetch_file "$temporary" && mv -f "$temporary" "$destination"; then
    return 0
  fi
  rm -f "$temporary"
  return 1
}

cleanup_temporary() {
  if [[ ${#TEMPORARY_PATHS[@]} -gt 0 ]]; then
    rm -rf -- "${TEMPORARY_PATHS[@]}"
  fi
}

backup_file() {
  local file="$1"
  LAST_BACKUP=""
  [[ -f "$file" ]] || return 0
  LAST_BACKUP="$(mktemp "${file}.bak.$(date +%Y%m%d_%H%M%S).XXXXXX")" || return 1
  if ! cp -p "$file" "$LAST_BACKUP"; then
    rm -f "$LAST_BACKUP"
    return 1
  fi
  log_info "Existing config backed up to: $LAST_BACKUP"
}

select_action() {
  [[ "$RESTORE_BACKUP" == "0" && -n "$TTY_INPUT" && "$EXPLICIT_FLAGS_PASSED" == "0" && "$CUSTOM_INTERACTIVE" == "0" ]] || return 0
  local backup choice
  for backup in "$HOME"/.zshrc.bak.* "$HOME"/.p10k.zsh.bak.*; do
    [[ -f "$backup" ]] || continue
    log_step "Choose an action"
    printf '  [1] Install / update (default)\n  [2] Restore a configuration backup\n'
    while true; do
      printf '[?] Enter choice [1-2] (Default: 1): '
      read -r choice < "$TTY_INPUT" || { log_error "Terminal input closed."; exit 1; }
      choice="${choice//[[:space:]]/}"
      case "$choice" in
        ''|1) return 0 ;;
        2) RESTORE_BACKUP=1; return 0 ;;
        *) log_warn "Please enter 1 or 2." ;;
      esac
    done
  done
}

restore_backup() {
  if [[ -z "$TTY_INPUT" ]]; then
    log_error "Backup restoration requires an interactive terminal."
    return 1
  fi
  local backups=() backup choice index selected="" target confirm=0 temporary
  for backup in "$HOME"/.zshrc.bak.* "$HOME"/.p10k.zsh.bak.*; do
    [[ -f "$backup" ]] && backups+=("$backup")
  done
  if [[ ${#backups[@]} == 0 ]]; then
    log_info "No .zshrc or .p10k.zsh backups found."
    return 0
  fi

  log_step "Restore a configuration backup"
  for ((index=0; index<${#backups[@]}; index++)); do
    printf '  [%s] %s\n' "$((index + 1))" "${backups[index]##*/}"
  done
  printf '  [0] Cancel\n'
  while [[ -z "$selected" ]]; do
    printf '[?] Select a backup (Default: cancel): '
    read -r choice < "$TTY_INPUT" || { log_error "Terminal input closed."; return 1; }
    choice="${choice//[[:space:]]/}"
    [[ -n "$choice" && "$choice" != 0 ]] || return 0
    for ((index=0; index<${#backups[@]}; index++)); do
      [[ "$choice" == "$((index + 1))" ]] && selected="${backups[index]}"
    done
    [[ -n "$selected" ]] || log_warn "Please enter a listed backup number or 0."
  done
  case "${selected##*/}" in
    .zshrc.bak.*) target="$HOME/.zshrc" ;;
    .p10k.zsh.bak.*) target="$HOME/.p10k.zsh" ;;
  esac
  prompt_yes_no confirm "Restore ${selected##*/} to $target? The current file will be backed up." 0
  [[ "$confirm" == "1" ]] || return 0
  backup_file "$target" || return 1
  temporary="$(mktemp "${target}.restore.XXXXXX")" || return 1
  TEMPORARY_PATHS+=("$temporary")
  if ! { cp -p "$selected" "$temporary" && mv -f "$temporary" "$target"; }; then
    rm -f "$temporary"
    return 1
  fi
  log_success "Restored $target. Open a new shell to use the restored configuration."
}

# ------------------------------------------------------------------------------
# System Detection & Dependency Preflight
# ------------------------------------------------------------------------------
detect_os() {
  local pkg_mgr="unknown"

  if [[ "$OSTYPE" == "darwin"* ]] || [[ "$(uname -s)" == "Darwin" ]]; then
    if command -v brew >/dev/null 2>&1; then
      pkg_mgr="brew"
    else
      pkg_mgr="none"
    fi
  elif [[ -f /etc/os-release ]]; then
    # shellcheck disable=SC1091
    source /etc/os-release
    case "${ID:-}" in
      ubuntu|debian|kali|raspbian|linuxmint|pop)
        pkg_mgr="apt"
        ;;
      arch|manjaro|endeavouros|artix|garuda)
        pkg_mgr="pacman"
        ;;
      fedora|rhel|centos|rocky|almalinux|amzn)
        if command -v dnf >/dev/null 2>&1; then
          pkg_mgr="dnf"
        else
          pkg_mgr="yum"
        fi
        ;;
      alpine)
        pkg_mgr="apk"
        ;;
      opensuse*|sles)
        pkg_mgr="zypper"
        ;;
      *)
        case "${ID_LIKE:-}" in
          *debian*|*ubuntu*)
            pkg_mgr="apt"
            ;;
          *arch*)
            pkg_mgr="pacman"
            ;;
          *rhel*|*fedora*|*centos*)
            if command -v dnf >/dev/null 2>&1; then
              pkg_mgr="dnf"
            else
              pkg_mgr="yum"
            fi
            ;;
          *)
            pkg_mgr="unknown"
            ;;
        esac
        ;;
    esac
  elif [[ -f /etc/arch-release ]]; then
    pkg_mgr="pacman"
  elif [[ -f /etc/debian_version ]]; then
    pkg_mgr="apt"
  elif [[ -f /etc/redhat-release ]]; then
    pkg_mgr="dnf"
  fi

  echo "$pkg_mgr"
}

dependency_install_hint() {
  local pkg_mgr="$1"
  local packages="$2"
  case "$pkg_mgr" in
    apt) printf 'sudo apt-get install %s' "$packages" ;;
    pacman) printf 'sudo pacman -S %s' "$packages" ;;
    dnf) printf 'sudo dnf install %s' "$packages" ;;
    yum) printf 'sudo yum install %s' "$packages" ;;
    apk) printf 'sudo apk add %s' "$packages" ;;
    zypper) printf 'sudo zypper install %s' "$packages" ;;
    brew) printf 'brew install %s' "$packages" ;;
    *) printf '' ;;
  esac
}

# Read-only preflight. This never installs anything and never elevates: a
# missing system dependency is the user or their administrator's decision.
check_dependencies() {
  log_step "Checking required dependencies (zsh, git, curl)..."

  local missing_deps=() dep
  for dep in zsh git curl; do
    command -v "$dep" >/dev/null 2>&1 || missing_deps+=("$dep")
  done

  if [[ ${#missing_deps[@]} -eq 0 ]]; then
    log_success "All required dependencies (zsh, git, curl) are available."
    return 0
  fi

  log_error "Missing required dependencies: ${missing_deps[*]}"
  local pkg_mgr hint
  pkg_mgr="$(detect_os)"
  hint="$(dependency_install_hint "$pkg_mgr" "${missing_deps[*]}")"
  if [[ -n "$hint" ]]; then
    log_error "Ask an administrator to install them, for example:"
    log_error "  $hint"
  else
    log_error "Install them with your system package manager, then run the installer again."
  fi
  log_error "Nothing has been installed or changed."
  return 1
}

# ------------------------------------------------------------------------------
# Read-only configuration and consent gates
# ------------------------------------------------------------------------------
check_configuration_targets() {
  if [[ -n "${ZDOTDIR+x}" ]]; then
    local normalized_zdotdir="$ZDOTDIR"
    while [[ "$normalized_zdotdir" == */ ]]; do
      normalized_zdotdir="${normalized_zdotdir%/}"
    done
    if [[ "$normalized_zdotdir" != "$HOME" ]]; then
      log_error "ZDOTDIR differs from HOME; non-default configuration directories are not supported."
      return 1
    fi
  fi
  if [[ -z "${ZSH_CUSTOM:-}" && -f "$HOME/.zshrc" ]] &&
     grep -Eq '^[[:space:]]*(export[[:space:]]+)?ZSH_CUSTOM=' "$HOME/.zshrc"; then
    log_error "Existing .zshrc sets ZSH_CUSTOM. Export that directory as ZSH_CUSTOM before running the installer."
    return 1
  fi

  CONFIG_TARGETS=("$HOME/.zshrc")
  [[ "$ENABLE_P10K" != "1" ]] || CONFIG_TARGETS+=("$HOME/.p10k.zsh")
  CONFIG_EXISTING=()
  local target
  for target in "${CONFIG_TARGETS[@]}"; do
    if [[ -L "$target" ]]; then
      log_error "Refusing to automatically take over symbolic link: $target"
      return 1
    elif [[ -e "$target" && ! -f "$target" ]]; then
      log_error "Configuration target is not a regular file: $target"
      return 1
    elif [[ -f "$target" ]]; then
      log_info "Existing configuration target: $target"
      CONFIG_EXISTING+=("$target")
    else
      log_info "Configuration target does not exist: $target"
    fi
  done
}

keeps_existing_p10k() {
  [[ "$1" == "$HOME/.p10k.zsh" && -f "$1" && "${OVERWRITE_P10K:-1}" == "0" ]]
}

authorize_configuration() {
  log_info "Configuration files to be created or modified:"
  local target action consent=0 existing=0
  for target in "${CONFIG_TARGETS[@]}"; do
    keeps_existing_p10k "$target" && continue
    action=create
    if [[ -f "$target" ]]; then
      action=modify
      existing=1
    fi
    printf '  %s: %s\n' "$action" "$target"
  done
  if [[ "$existing" == "0" ]]; then
    CONFIG_AUTHORIZED=1
    return 0
  fi

  log_info "This may install or update Oh My Zsh, Powerlevel10k and selected plugins, including repositories under ~/.oh-my-zsh."
  if [[ "$APPLY_PRESET" == "1" ]]; then
    log_info "Authorized by --apply-preset."
    CONFIG_AUTHORIZED=1
    return 0
  fi
  if [[ -n "$TTY_INPUT" && "$UNATTENDED" != "1" ]]; then
    prompt_yes_no consent "Apply the Quick-ZSH preset to the files listed above? A backup will be kept." 0
    if [[ "$consent" == "1" ]]; then
      CONFIG_AUTHORIZED=1
      return 0
    fi
    log_info "No configuration was applied."
    return 1
  fi
  log_error "Existing configuration requires --apply-preset or an interactive terminal."
  return 1
}

# ------------------------------------------------------------------------------
# Oh My Zsh Installation
# ------------------------------------------------------------------------------
install_oh_my_zsh() {
  log_step "Installing / Verifying Oh My Zsh..."
  local zsh_dir="${ZSH:-$HOME/.oh-my-zsh}"
  local new_install=0
  [[ -e "$zsh_dir" ]] || new_install=1
  clone_or_update "${REMOTE:-https://github.com/${REPO:-ohmyzsh/ohmyzsh}.git}" "$zsh_dir" "Oh My Zsh" "${BRANCH:-master}" || return 1
  if [[ "$new_install" == "1" ]]; then
    git -C "$zsh_dir" config oh-my-zsh.remote origin || return 1
    git -C "$zsh_dir" config oh-my-zsh.branch "${BRANCH:-master}" || return 1
  fi
}

# ------------------------------------------------------------------------------
# Powerlevel10k & Plugins Installation
# ------------------------------------------------------------------------------
clone_repository() {
  local staging="$1" branch="$2" url="$3"
  local options=(--depth=1)
  [[ -z "$branch" ]] || options+=(--branch "$branch")
  rm -rf "$staging/repository" || return 1
  # Clone into a private staging directory so failed attempts cannot damage an existing checkout.
  (umask go-w; git -c http.lowSpeedLimit=1 -c http.lowSpeedTime=30 clone "${options[@]}" "$url" "$staging/repository")
}

fetch_repository() {
  local directory="$1" remote="$2" original_url="$3" url="$4"
  git -C "$directory" -c http.lowSpeedLimit=1 -c http.lowSpeedTime=30 \
    -c "url.$url.insteadOf=$original_url" fetch --quiet "$remote"
}

clone_or_update() {
  local repo_url="$1"
  local dest_dir="$2"
  local desc="$3"

  local branch="${4:-}"

  if [[ -d "$dest_dir/.git" ]]; then
    log_info "Updating $desc..."
    local remote_url remote
    if branch="$(git -C "$dest_dir" symbolic-ref --quiet --short HEAD)" &&
       remote="$(git -C "$dest_dir" config --get "branch.$branch.remote")" &&
       remote_url="$(git -C "$dest_dir" remote get-url "$remote")"; then
      # Retry only the fetch; local merge conflicts should not trigger a source switch.
      if retry_download "$remote_url" fetch_repository "$dest_dir" "$remote" "$remote_url"; then
        if ! git -C "$dest_dir" merge --quiet --ff-only '@{upstream}'; then
          log_error "Could not fast-forward $desc; keeping existing version."
          return 1
        fi
      else
        log_error "Could not download updates for $desc; keeping existing version."
        return 1
      fi
    else
      log_error "No tracked remote branch for $desc; keeping existing version."
      return 1
    fi
  elif [[ -d "$dest_dir" ]]; then
    log_error "$desc directory exists but is not a Git checkout: $dest_dir"
    return 1
  else
    log_info "Installing $desc..."
    mkdir -p "$(dirname "$dest_dir")" || return 1
    local staging
    staging="$(mktemp -d "${dest_dir}.clone.XXXXXX")" || return 1
    TEMPORARY_PATHS+=("$staging")
    if ! retry_download "$repo_url" clone_repository "$staging" "$branch"; then
      rm -rf "$staging"
      log_error "Could not install $desc."
      return 1
    fi
    mv "$staging/repository" "$dest_dir" || return 1
    rmdir "$staging" || return 1
    log_success "$desc installed successfully."
  fi
}

install_themes_and_plugins() {
  log_step "Installing selected theme and plugins..."

  local zsh_custom="${ZSH_CUSTOM:-${ZSH:-$HOME/.oh-my-zsh}/custom}"
  mkdir -p "$zsh_custom/themes" "$zsh_custom/plugins"

  # Powerlevel10k Theme
  if [[ "$ENABLE_P10K" == "1" ]]; then
    clone_or_update \
      "https://github.com/romkatv/powerlevel10k.git" \
      "$zsh_custom/themes/powerlevel10k" \
      "Powerlevel10k Theme" || return 1
  else
    log_info "Powerlevel10k theme installation skipped."
  fi

  # Plugin: zsh-autosuggestions
  if [[ "$ENABLE_AUTOSUGGESTIONS" == "1" ]]; then
    clone_or_update \
      "https://github.com/zsh-users/zsh-autosuggestions.git" \
      "$zsh_custom/plugins/zsh-autosuggestions" \
      "zsh-autosuggestions" || return 1
  else
    log_info "zsh-autosuggestions plugin skipped."
  fi

  # Plugin: zsh-syntax-highlighting
  if [[ "$ENABLE_SYNTAX_HIGHLIGHTING" == "1" ]]; then
    clone_or_update \
      "https://github.com/zsh-users/zsh-syntax-highlighting.git" \
      "$zsh_custom/plugins/zsh-syntax-highlighting" \
      "zsh-syntax-highlighting" || return 1
  else
    log_info "zsh-syntax-highlighting plugin skipped."
  fi

  # Plugin: zsh-completions
  if [[ "$ENABLE_COMPLETIONS" == "1" ]]; then
    clone_or_update \
      "https://github.com/zsh-users/zsh-completions.git" \
      "$zsh_custom/plugins/zsh-completions" \
      "zsh-completions" || return 1
  else
    log_info "zsh-completions plugin skipped."
  fi
}

# ------------------------------------------------------------------------------
# Configuration File (~/.zshrc) Management
# ------------------------------------------------------------------------------
render_zshrc() {
  local destination="$1" zshrc="$HOME/.zshrc" zsh_dir="${ZSH:-$HOME/.oh-my-zsh}"
  local input="$zshrc" staging
  if [[ ! -f "$input" ]]; then
    input="$zsh_dir/templates/zshrc.zsh-template"
    [[ -f "$input" ]] || input=/dev/null
  fi
  staging="$(mktemp -d "${zshrc}.configure.XXXXXX")" || return 1
  TEMPORARY_PATHS+=("$staging")

  # Keep user plugin declarations intact, including comments and shell expressions.
  # Apply only our component choices just before Oh My Zsh loads those plugins.
  {
    printf '# >>> Quick-ZSH Components >>>\n'
    printf 'export ZSH=%q\n' "$zsh_dir"
    [[ -z "${ZSH_CUSTOM:-}" ]] || printf 'export ZSH_CUSTOM=%q\n' "$ZSH_CUSTOM"
    if [[ "$ENABLE_P10K" == "1" ]]; then
      printf 'ZSH_THEME="powerlevel10k/powerlevel10k"\n'
    else
      cat <<'EOF'
if [[ ${ZSH_THEME:-} == powerlevel10k/powerlevel10k ]]; then
  ZSH_THEME="robbyrussell"
fi
: "${ZSH_THEME=robbyrussell}"
EOF
    fi
    cat <<'EOF'
typeset -gaU plugins
plugins=("${(@)plugins:#(zsh-autosuggestions|zsh-syntax-highlighting|zsh-completions)}" git)
EOF
    [[ "$ENABLE_COMPLETIONS" == "1" ]] && printf 'plugins+=(zsh-completions)\n'
    [[ "$ENABLE_AUTOSUGGESTIONS" == "1" ]] && printf 'plugins+=(zsh-autosuggestions)\n'
    # Load syntax highlighting after other plugins that install ZLE widgets.
    [[ "$ENABLE_SYNTAX_HIGHLIGHTING" == "1" ]] && printf 'plugins+=(zsh-syntax-highlighting)\n'
    if [[ "$ENABLE_COMPLETIONS" == "1" ]]; then
      printf 'fpath+=("${ZSH_CUSTOM:-$ZSH/custom}/plugins/zsh-completions/src")\n'
    fi
    printf '# <<< Quick-ZSH Components <<<\n'
  } > "$staging/components" || return 1

  QUICK_ZSH_BLOCK="$staging/components" awk '
  function insert_components(  line) {
    while ((getline line < ENVIRON["QUICK_ZSH_BLOCK"]) > 0) print line
    close(ENVIRON["QUICK_ZSH_BLOCK"])
    inserted = 1
  }
  /^# >>> Quick-ZSH (Initialization|Components|Instant Prompt) >>>$/ { skipping = 1; next }
  /^# <<< Quick-ZSH (Initialization|Components|Instant Prompt) <<<$/ { skipping = 0; next }
  skipping { next }
  /^[[:space:]]*(source|[.])[[:space:]]+.*oh-my-zsh[.]sh/ {
    if (!inserted) insert_components()
  }
  { print }
  END {
    if (skipping) {
      print "Unclosed Quick-ZSH configuration block; original file was not changed." > "/dev/stderr"
      exit 1
    }
    if (!inserted) {
      insert_components()
      print "source \"$ZSH/oh-my-zsh.sh\""
    }
  }
  ' "$input" > "$staging/config" || return 1

  {
    if [[ "$ENABLE_P10K" == "1" && "$PRESET" == pretty ]] &&
       ! grep -Eq '^[[:space:]]*[^[:space:]#].*p10k-instant-prompt' "$staging/config"; then
      cat <<'EOF'
# >>> Quick-ZSH Instant Prompt >>>
# Keep initialization that requires terminal input above this block.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi
# <<< Quick-ZSH Instant Prompt <<<
EOF
    fi
    cat "$staging/config"
    if [[ "$ENABLE_P10K" == "1" ]] && ! grep -Eq '^[^#]*(source|[.])[[:space:]]+.*[.]p10k[.]zsh' "$staging/config"; then
      cat <<'EOF'
# >>> Quick-ZSH Initialization >>>
# To customize the prompt, run `p10k configure` or edit ~/.p10k.zsh.
[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh
# <<< Quick-ZSH Initialization <<<
EOF
    fi
  } > "$staging/result" || return 1

  if ! zsh -n "$staging/result"; then
    log_error "Generated configuration has a syntax error; $zshrc was not changed."
    return 1
  fi
  if [[ -f "$zshrc" ]]; then
    local mode
    mode="$(stat -c %a "$zshrc" 2>/dev/null || stat -f %Lp "$zshrc")" || return 1
    cp -p "$zshrc" "$destination" || return 1
    chmod u+w "$destination" || return 1
    if ! cat "$staging/result" > "$destination"; then
      chmod "$mode" "$destination" || true
      return 1
    fi
    chmod "$mode" "$destination" || return 1
  else
    cat "$staging/result" > "$destination" || return 1
  fi
  rm -rf "$staging" || return 1
  zsh -n "$destination" || { log_error "Invalid rendered configuration: $destination"; return 1; }
}

# ------------------------------------------------------------------------------
# Powerlevel10k Configuration (~/.p10k.zsh) Management
# ------------------------------------------------------------------------------
stage_p10k() {
  local destination="$1" script_dir="" source_name
  case "$PRESET" in
    plain) source_name=.p10k-plain.zsh ;;
    pretty) source_name=.p10k.zsh ;;
    *) log_error "Unknown preset: $PRESET"; return 1 ;;
  esac
  if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    script_dir="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || return 1
  fi
  if [[ -n "$script_dir" && -f "$script_dir/$source_name" ]]; then
    cp "$script_dir/$source_name" "$destination" || return 1
  elif ! download_file "https://raw.githubusercontent.com/donald-trump86/Quick-ZSH/main/$source_name" "$destination"; then
    log_error "Could not fetch $PRESET preset; configuration was not applied."
    return 1
  fi
  zsh -n "$destination" || { log_error "Invalid $PRESET preset; configuration was not applied."; return 1; }
}

discard_configuration_candidates() {
  if [[ ${#CONFIG_CANDIDATES[@]} -gt 0 ]]; then
    rm -f -- "${CONFIG_CANDIDATES[@]}"
  fi
}

prepare_configuration() {
  if [[ "$CONFIG_AUTHORIZED" != "1" ]]; then
    log_error "Configuration was not authorized."
    return 1
  fi
  CONFIG_CANDIDATES=()
  CONFIG_BACKUPS=()
  CONFIG_WRITTEN=()
  CONFIG_STATUS=not-applied
  CUSTOM_APPEARANCE=0
  local target candidate
  local planned=("${CONFIG_TARGETS[@]}")
  CONFIG_TARGETS=()
  for target in "${planned[@]}"; do
    if keeps_existing_p10k "$target"; then
      CUSTOM_APPEARANCE=1
      log_info "Keeping existing custom appearance: $target"
      continue
    fi
    # Allocate beside the destination so each individual replacement is atomic.
    candidate="$(mktemp "${target}.candidate.XXXXXX")" || { discard_configuration_candidates; return 1; }
    TEMPORARY_PATHS+=("$candidate")
    CONFIG_TARGETS+=("$target")
    CONFIG_CANDIDATES+=("$candidate")
    if [[ "$target" == "$HOME/.zshrc" ]]; then
      render_zshrc "$candidate" || { log_error "Configuration candidate failed; targets unchanged."; discard_configuration_candidates; return 1; }
    else
      stage_p10k "$candidate" || { log_error "Preset candidate failed; targets unchanged."; discard_configuration_candidates; return 1; }
    fi
    if [[ -f "$target" ]]; then
      local mode
      mode="$(stat -c %a "$target" 2>/dev/null || stat -f %Lp "$target")" && chmod "$mode" "$candidate" || {
        log_error "Could not preserve permissions for $target; targets unchanged."
        discard_configuration_candidates
        return 1
      }
    fi
  done
  for candidate in "${CONFIG_CANDIDATES[@]}"; do
    zsh -n "$candidate" || { log_error "Invalid configuration candidate: $candidate; targets unchanged."; discard_configuration_candidates; return 1; }
  done
  CONFIG_STATUS=staged
}

apply_configuration() {
  if [[ "$CONFIG_AUTHORIZED" != 1 || "$CONFIG_STATUS" != staged ]]; then
    log_error "No authorized, validated configuration to apply."
    return 1
  fi
  CONFIG_BACKUPS=()
  CONFIG_WRITTEN=()
  local target index backup candidate
  for ((index=0; index<${#CONFIG_TARGETS[@]}; index++)); do
    target="${CONFIG_TARGETS[index]}"
    if [[ -L "$target" || ( -e "$target" && ! -f "$target" ) ]]; then
      log_error "Target is no longer a regular file: $target"
      CONFIG_STATUS=failed
      return 1
    fi
    backup=""
    if [[ -f "$target" ]]; then
      if ! backup_file "$target"; then
        log_error "Could not back up $target; no configuration was replaced."
        CONFIG_STATUS=failed
        return 1
      fi
      backup="$LAST_BACKUP"
    fi
    CONFIG_BACKUPS+=("$backup")
  done
  for ((index=0; index<${#CONFIG_TARGETS[@]}; index++)); do
    target="${CONFIG_TARGETS[index]}"
    candidate="${CONFIG_CANDIDATES[index]}"
    if [[ -L "$target" || ( -e "$target" && ! -f "$target" ) ]] || ! mv -f "$candidate" "$target"; then
      CONFIG_STATUS=failed
      log_error "Configuration replacement failed for $target."
      local written missing
      if [[ ${#CONFIG_WRITTEN[@]} -gt 0 ]]; then
        for written in "${CONFIG_WRITTEN[@]}"; do log_error "Written: $written"; done
      fi
      for ((missing=0; missing<${#CONFIG_TARGETS[@]}; missing++)); do
        target="${CONFIG_TARGETS[missing]}"
        if [[ ${CONFIG_WRITTEN[*]:-} != *"$target"* ]]; then log_error "Not written: $target"; fi
        backup="${CONFIG_BACKUPS[missing]}"
        [[ -z "$backup" ]] || log_error "Restore $target from $backup if needed."
      done
      return 1
    fi
    CONFIG_WRITTEN+=("$target")
  done
  CONFIG_STATUS=applied
}

# ------------------------------------------------------------------------------
# Fonts Installation (MesloLGS NF)
# ------------------------------------------------------------------------------
install_fonts() {
  if [[ "$INSTALL_FONT" != "1" ]]; then
    FONT_STATUS=skipped
    log_info "MesloLGS NF fonts installation skipped."
    return 0
  fi

  FONT_STATUS=failed
  log_step "Downloading and installing MesloLGS NF fonts..."

  local font_dir
  if [[ "$OSTYPE" == "darwin"* ]] || [[ "$(uname -s)" == "Darwin" ]]; then
    font_dir="$HOME/Library/Fonts"
  else
    font_dir="$HOME/.local/share/fonts"
  fi

  mkdir -p "$font_dir" || { log_error "Could not create font directory: $font_dir"; return 1; }

  local font_files=(
    "MesloLGS NF Regular.ttf"
    "MesloLGS NF Bold.ttf"
    "MesloLGS NF Italic.ttf"
    "MesloLGS NF Bold Italic.ttf"
  )

  local base_url="https://raw.githubusercontent.com/romkatv/powerlevel10k-media/master"

  for font in "${font_files[@]}"; do
    local encoded_font="${font// /%20}"
    local raw_url="${base_url}/${encoded_font}"
    local dest_path="${font_dir}/${font}"
    local candidate
    candidate="$(mktemp "${dest_path}.candidate.XXXXXX")" || return 1
    TEMPORARY_PATHS+=("$candidate")

    log_info "Downloading ${font}..."
    if ! download_file "$raw_url" "$candidate"; then
      log_error "Font download failed: $font"
      rm -f "$candidate"
      return 1
    fi
    if [[ ! -s "$candidate" ]] ||
       [[ "$(od -An -tx1 -N4 "$candidate" | tr -d ' \n')" != "00010000" ]]; then
      log_error "Font download is not a TrueType file: $font"
      rm -f "$candidate"
      return 1
    fi
    mv -f "$candidate" "$dest_path" || { log_error "Could not install font: $dest_path"; return 1; }
  done

  # Refresh font cache on Linux if fc-cache exists
  if command -v fc-cache >/dev/null 2>&1; then
    log_info "Updating system font cache with fc-cache..."
    fc-cache -f "$font_dir" >/dev/null 2>&1 || true
  fi

  FONT_STATUS=installed
  log_success "MesloLGS NF fonts installed in $font_dir."
}

# ------------------------------------------------------------------------------
# Optional current-user login shell change
# ------------------------------------------------------------------------------
shell_is_allowed() {
  [[ -r /etc/shells ]] && grep -Fxq -- "$1" /etc/shells
}

change_default_shell() {
  if [[ "$CHSH_REQUESTED" != 1 ]]; then
    SHELL_CHANGE_STATUS=unchanged
    return 0
  fi

  SHELL_CHANGE_STATUS=failed
  local zsh_bin username account current_shell
  zsh_bin="$(command -v zsh)" || { log_error 'Zsh is unavailable; login shell not switched.'; return 1; }
  [[ "$zsh_bin" == /* && -x "$zsh_bin" ]] || { log_error 'Zsh is not an executable path; login shell not switched.'; return 1; }
  username="$(id -un)" || { log_error 'Cannot identify the current user; login shell not switched.'; return 1; }
  account="$(getent passwd "$username" 2>/dev/null || id -P "$username" 2>/dev/null)" || { log_error 'Cannot read the current user login shell; change it manually.'; return 1; }
  current_shell="${account##*:}"
  [[ -n "$current_shell" ]] || { log_error 'Current login shell is unknown; change it manually.'; return 1; }
  if [[ "$current_shell" == "$zsh_bin" ]]; then
    SHELL_CHANGE_STATUS=already-zsh
    log_info 'Current user already has Zsh as the login shell.'
    return 0
  fi
  if [[ "$UNATTENDED" == 1 || -z "$TTY_INPUT" ]]; then
    log_error 'Login shell not switched: unattended or no terminal; run chsh manually after installation.'
    return 1
  fi
  if ! shell_is_allowed "$zsh_bin"; then
    log_error "Login shell not switched: $zsh_bin is not listed in /etc/shells; ask an administrator to allow it."
    return 1
  fi
  if ! command -v chsh >/dev/null 2>&1; then
    log_error 'Login shell not switched: chsh is unavailable; ask an administrator for help.'
    return 1
  fi
  if ! chsh -s "$zsh_bin"; then
    log_error 'Login shell not switched: chsh failed (possibly refused by PAM or account policy).'
    return 1
  fi
  SHELL_CHANGE_STATUS=changed
  log_success 'Current user login shell changed to Zsh; log in again to use it.'
}

# ------------------------------------------------------------------------------
# Summary Output
# ------------------------------------------------------------------------------
print_summary() {
  printf "\n"
  if [[ "$CONFIG_STATUS" == applied && "$COMPONENT_STATUS" == installed && ( "$INSTALL_FONT" != 1 || "$FONT_STATUS" == installed ) ]]; then
    if [[ "$CHSH_REQUESTED" == 1 && "$SHELL_CHANGE_STATUS" == failed ]]; then
      printf 'Quick-ZSH environment installed; login shell not switched.\n'
    else
      printf "${GREEN}${BOLD}Quick-ZSH Installation Complete!${RESET}\n"
    fi
  else
    printf 'Quick-ZSH installation incomplete: configuration %s, components %s.\n' "$CONFIG_STATUS" "$COMPONENT_STATUS"
    printf 'Components may already have been updated; inspect the messages above before retrying.\n'
  fi
  printf "\n"
  if [[ "$COMPONENT_STATUS" == installed ]]; then
    printf " ${BOLD}Installed components:${RESET}\n"
  printf "  ${GREEN}[OK]${RESET} Zsh (Shell)\n"
  printf "  ${GREEN}[OK]${RESET} Oh My Zsh framework\n"
  if [[ "$ENABLE_P10K" == "1" ]]; then
    printf "  ${GREEN}[OK]${RESET} Powerlevel10k theme\n"
  else
    printf "  ${DIM}[SKIP]${RESET} Powerlevel10k theme (Skipped, using default theme)\n"
  fi
  if [[ "$ENABLE_AUTOSUGGESTIONS" == "1" ]]; then
    printf "  ${GREEN}[OK]${RESET} zsh-autosuggestions (history suggestions)\n"
  else
    printf "  ${DIM}[SKIP]${RESET} zsh-autosuggestions (Skipped)\n"
  fi
  if [[ "$ENABLE_SYNTAX_HIGHLIGHTING" == "1" ]]; then
    printf "  ${GREEN}[OK]${RESET} zsh-syntax-highlighting (syntax highlighting)\n"
  else
    printf "  ${DIM}[SKIP]${RESET} zsh-syntax-highlighting (Skipped)\n"
  fi
  if [[ "$ENABLE_COMPLETIONS" == "1" ]]; then
    printf "  ${GREEN}[OK]${RESET} zsh-completions (enhanced completions)\n"
  else
    printf "  ${DIM}[SKIP]${RESET} zsh-completions (Skipped)\n"
  fi
  if [[ "$INSTALL_FONT" == "1" && "$FONT_STATUS" == installed ]]; then
    printf "  ${GREEN}[OK]${RESET} MesloLGS NF Fonts\n"
  elif [[ "$INSTALL_FONT" == "1" ]]; then
    printf "  [NOT COMPLETE] MesloLGS NF Fonts\n"
  else
    printf "  ${DIM}[SKIP]${RESET} MesloLGS NF Fonts (Skipped)\n"
  fi
  fi
  printf "\n"
  printf " ${BOLD}Next Steps & Tips:${RESET}\n"
  case "$SHELL_CHANGE_STATUS" in
    changed) printf '  The login shell changed to Zsh; log in again to use it.\n' ;;
    already-zsh) printf '  The login shell is already Zsh.\n' ;;
    *)
      printf '  The login shell was not changed. Run zsh to start it manually.\n'
      printf '  To change it yourself after checking with your administrator: chsh -s "$(command -v zsh)"\n'
      ;;
  esac
  if [[ "$ENABLE_P10K" == "1" && "$CONFIG_STATUS" == applied ]]; then
    printf "  1. To re-configure Powerlevel10k styles at any time, run:\n"
    printf "     ${CYAN}${BOLD}p10k configure${RESET}\n\n"
  fi
  if [[ "$FONT_STATUS" == installed ]]; then
    printf "  2. Set your terminal font to ${BOLD}MesloLGS NF${RESET} to ensure all icons display correctly.\n\n"
  elif [[ "$FONT_STATUS" == failed ]]; then
    printf '  Requested font installation failed or is incomplete; retry before selecting the font.\n'
  fi
  if [[ "$CONFIG_STATUS" == applied ]]; then
    printf ' Configuration written:\n'
  elif [[ "${#CONFIG_WRITTEN[@]}" -gt 0 ]]; then
    printf ' Configuration partially written:\n'
  else
    printf ' No configuration files were applied.\n'
  fi
  local target backup index
  if [[ ${#CONFIG_WRITTEN[@]} -gt 0 ]]; then
    for target in "${CONFIG_WRITTEN[@]}"; do printf '  written: %s\n' "$target"; done
  fi
  for ((index=0; index<${#CONFIG_TARGETS[@]}; index++)); do
    backup="${CONFIG_BACKUPS[index]:-}"
    [[ -z "$backup" ]] || printf '  backup: %s -> %s\n' "${CONFIG_TARGETS[index]}" "$backup"
  done
  if [[ "$CUSTOM_APPEARANCE" == 1 ]]; then
    printf ' Existing custom appearance retained; standard appearance was not applied.\n'
  elif [[ "$CONFIG_STATUS" == applied && "$ENABLE_P10K" == 1 ]]; then
    printf ' %s standard appearance applied.\n' "$PRESET"
  fi
  [[ "$CONFIG_STATUS" == applied && "$COMPONENT_STATUS" == installed && ( "$INSTALL_FONT" != 1 || "$FONT_STATUS" == installed ) && ( "$CHSH_REQUESTED" != 1 || "$SHELL_CHANGE_STATUS" == changed || "$SHELL_CHANGE_STATUS" == already-zsh ) ]]
}

# ------------------------------------------------------------------------------
# Main Execution Entry
# ------------------------------------------------------------------------------
main() {
  parse_args "$@"
  trap cleanup_temporary EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  print_banner
  setup_interactive_input
  select_action
  if [[ "$RESTORE_BACKUP" == "1" ]]; then
    restore_backup
    return
  fi
  select_download_source
  interactive_menu
  if ! check_dependencies; then
    log_error "Installation stopped before any change was made."
    return 1
  fi
  if ! check_configuration_targets; then
    log_error "Installation stopped before any change was made."
    return 1
  fi
  if ! authorize_configuration; then
    log_error "Installation stopped before any change was made."
    return 1
  fi
  if ! install_oh_my_zsh || ! install_themes_and_plugins; then
    COMPONENT_STATUS=failed
    log_error "Component installation/update failed; existing configuration was not changed."
    print_summary || true
    return 1
  fi
  COMPONENT_STATUS=installed
  if ! prepare_configuration || ! apply_configuration; then
    print_summary || true
    return 1
  fi
  if ! install_fonts; then
    print_summary || true
    return 1
  fi
  if ! change_default_shell; then
    print_summary || true
    return 1
  fi
  print_summary
}

main "$@"
