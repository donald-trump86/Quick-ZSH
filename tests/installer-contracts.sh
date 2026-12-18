#!/usr/bin/env bash
# Quick-ZSH installer contract checks.
# Zero-framework: plain bash, assert-based, one subprocess per case.
# Groups: gate | config | appearance | shell | all
set -euo pipefail

REPO_ROOT="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALLER="$REPO_ROOT/install.sh"
FAILED=0

usage() {
  cat >&2 <<'EOF'
Usage: bash tests/installer-contracts.sh <group> [group ...]

Groups:
  gate         Argument parsing, dependency preflight, and consent gating
  config       Configuration staging, backups, and failure status
  appearance   Plain vs pretty preset selection and reload safety
  shell        Explicit login shell switching
  all          Every group above
EOF
}

# Load installer helpers without running main(). install.sh ends with
# `main "$@"`, so the last line is stripped; this is the existing CI idiom.
load_installer() {
  # shellcheck disable=SC1090
  source "$LOADER_FILE"
}

# Per-case isolation: fresh temp HOME, trace log, and a clean permission
# environment. A permission exported by the caller must never leak into a case.
new_case() {
  CASE_NAME="$1"
  CASE_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/quick-zsh-case.XXXXXX")"
  CASE_HOME="$CASE_ROOT/home"
  TRACE="$CASE_ROOT/trace"
  mkdir -p "$CASE_HOME"
  # Bash 3.2's source command does not read process substitution output.
  LOADER_FILE="$CASE_ROOT/installer-under-test.sh"
  sed '$d' "$INSTALLER" > "$LOADER_FILE"
  : > "$TRACE"
  # $HOME is redirected here, once, so a case can never reach the real home.
  export HOME="$CASE_HOME"
  export CASE_NAME CASE_ROOT CASE_HOME TRACE
  unset APPLY_PRESET CHSH_REQUESTED PRESET CONFIG_AUTHORIZED SKIP_CHSH UNATTENDED
}

run_case() {
  local name="$1"
  if bash "$0" __case__ "$name"; then
    printf 'ok    %s\n' "$name"
  else
    printf 'FAIL  %s\n' "$name"
    FAILED=1
  fi
}

# --- assertions shared by cases -------------------------------------------

expect_ok() {
  if ! ( parse_args "$@" ) >/dev/null 2>&1; then
    printf 'expected success but failed: %s\n' "$*" >&2
    return 1
  fi
}

expect_fail() {
  if ( parse_args "$@" ) >/dev/null 2>&1; then
    printf 'expected failure but succeeded: %s\n' "$*" >&2
    return 1
  fi
}

# Exercise remote invocation shapes: parse_args itself handles flag-shaped $0.
probe_remote_shape() {
  ( cd "$REPO_ROOT" && bash -c 'source "$1"; shift; parse_args "$@"; printf "%s|%s|%s\n" "$PRESET" "$APPLY_PRESET" "$CHSH_REQUESTED"' "$1" "$LOADER_FILE" "${@:2}" )
}

# --- gate cases ------------------------------------------------------------

case_test_default_flags() {
  parse_args --unattended
  [[ "$PRESET" == plain ]]
  [[ "$APPLY_PRESET" == 0 ]]
  [[ "$CHSH_REQUESTED" == 0 ]]
  [[ "$CONFIG_AUTHORIZED" == 0 ]]
  [[ "$INSTALL_FONT" == 0 ]]
}

case_test_bash_c_arguments() {
  local out
  out="$(probe_remote_shape -- --preset=pretty --apply-preset)"
  [[ "$out" == "pretty|1|0" ]] || { printf 'shape1 got: %s\n' "$out" >&2; return 1; }

  out="$(probe_remote_shape --chsh)"
  [[ "$out" == "plain|0|1" ]] || { printf 'shape2 got: %s\n' "$out" >&2; return 1; }

  out="$(probe_remote_shape --preset=pretty --apply-preset)"
  [[ "$out" == "pretty|1|0" ]] || { printf 'flag-as-0 shape got: %s\n' "$out" >&2; return 1; }

  if out="$(probe_remote_shape --nope 2>&1)"; then
    printf 'unknown remote option succeeded: %s\n' "$out" >&2
    return 1
  fi
  [[ "$out" == *"Unknown option: --nope"* ]] || { printf 'unknown remote option output: %s\n' "$out" >&2; return 1; }
}

case_test_unknown_and_conflicting_options() {
  expect_fail --preset=bogus
  expect_fail --nope
  expect_fail --plugins=
  expect_fail --plugins=autosuggestions,bogus
  expect_fail --chsh --skip-chsh
  expect_fail --skip-chsh --chsh
  expect_fail --keep-p10k --overwrite-p10k
  expect_fail --overwrite-p10k --keep-p10k
  expect_ok --apply-preset --keep-p10k

  # A permission inherited from the environment must not survive the script's
  # own initialisation. Inject it before the installer is sourced.
  local out
  out="$( cd "$REPO_ROOT" && env APPLY_PRESET=1 CHSH_REQUESTED=1 bash -c 'source "$1"; parse_args; printf "%s|%s\n" "$APPLY_PRESET" "$CHSH_REQUESTED"' _ "$LOADER_FILE" )"
  [[ "$out" == "0|0" ]] || { printf 'inherited permissions leaked: %s\n' "$out" >&2; return 1; }
}

# --- dependency preflight case ---------------------------------------------

# Every command that would install a package or escalate privileges. Each one is
# replaced by a stub in the fixture PATH that records the call in TRACE and
# fails, so an accidental install attempt is impossible to miss.
PRIVILEGED_COMMANDS=(apt-get dnf yum pacman apk zypper brew sudo doas)

# Build a hermetic PATH directory. Real binaries are symlinked; the privileged
# commands become recording stubs. zsh/git/curl are never linked here, so they
# are absent from the fixture unless a case adds them on purpose.
make_path_fixture() {
  local dir="$1"
  mkdir -p "$dir"
  local tool real
  for tool in bash uname id cat; do
    real="$(command -v "$tool" 2>/dev/null || true)"
    [[ -n "$real" ]] && ln -sf "$real" "$dir/$tool"
  done
  for tool in "${PRIVILEGED_COMMANDS[@]}"; do
    printf '#!/bin/sh\nprintf "%%s\\n" "%s" >> "$TRACE"\nexit 1\n' "$tool" > "$dir/$tool"
    chmod +x "$dir/$tool"
  done
}

# Presence of zsh/git/curl is simulated with inert stubs: the preflight only
# resolves them with `command -v`, so a stub proves presence without depending on
# what the CI image happens to ship.
add_present_command() {
  printf '#!/bin/sh\nexit 0\n' > "$1"
  chmod +x "$1"
}

case_test_missing_dependencies() {
  # --- zsh and git hidden, curl present: expect a non-zero, read-only refusal
  local bin="$CASE_ROOT/bin-missing"
  make_path_fixture "$bin"
  add_present_command "$bin/curl"

  local out status line missing_line
  status=0
  out="$(PATH="$bin" check_dependencies 2>&1)" || status=$?

  if [[ "$status" -eq 0 ]]; then
    printf 'expected non-zero exit with zsh and git missing, got 0\noutput:\n%s\n' "$out" >&2
    return 1
  fi

  missing_line=""
  while IFS= read -r line; do
    if [[ "$line" == *[Mm]issing* ]]; then
      missing_line="$line"
      break
    fi
  done <<< "$out"
  if [[ -z "$missing_line" ]]; then
    printf 'no missing-dependency line in output:\n%s\n' "$out" >&2
    return 1
  fi
  for line in zsh git; do
    if [[ "$missing_line" != *"$line"* ]]; then
      printf 'missing list never names %s: %s\n' "$line" "$missing_line" >&2
      return 1
    fi
  done

  # No package manager, no sudo, no doas may have run.
  if [[ -s "$TRACE" ]]; then
    printf 'privileged commands were invoked: %s\n' "$(cat "$TRACE")" >&2
    return 1
  fi
  local privileged
  for privileged in "${PRIVILEGED_COMMANDS[@]}"; do
    if grep -q -- "$privileged" "$TRACE"; then
      printf '%s was invoked\n' "$privileged" >&2
      return 1
    fi
  done

  # Nothing may have been written under $HOME.
  if compgen -G "$HOME/.zshrc.bak.*" >/dev/null 2>&1; then
    printf 'a .zshrc backup was created under %s\n' "$HOME" >&2
    return 1
  fi
  if [[ -e "$HOME/.oh-my-zsh" ]]; then
    printf 'Oh My Zsh was created under %s\n' "$HOME" >&2
    return 1
  fi

  # --- zsh, git and curl all present: expect success and still no side effect
  bin="$CASE_ROOT/bin-present"
  make_path_fixture "$bin"
  add_present_command "$bin/zsh"
  add_present_command "$bin/git"
  add_present_command "$bin/curl"

  status=0
  out="$(PATH="$bin" check_dependencies 2>&1)" || status=$?
  if [[ "$status" -ne 0 ]]; then
    printf 'expected success with all dependencies present, got %s\noutput:\n%s\n' "$status" "$out" >&2
    return 1
  fi
  if [[ -s "$TRACE" ]]; then
    printf 'privileged commands were invoked: %s\n' "$(cat "$TRACE")" >&2
    return 1
  fi
}

# --- configuration target and consent gates ---------------------------------

# Any call here proves the gate was passed before it should have been. These
# stubs also make the main() check safe without downloads or shell changes.
install_side_effect_stubs() {
  install_oh_my_zsh() { printf '%s\n' install_oh_my_zsh >> "$TRACE"; return 1; }
  install_themes_and_plugins() { printf '%s\n' install_themes_and_plugins >> "$TRACE"; return 1; }
  install_fonts() { printf '%s\n' install_fonts >> "$TRACE"; return 1; }
  configure_zshrc() { printf '%s\n' configure_zshrc >> "$TRACE"; return 1; }
  configure_p10k() { printf '%s\n' configure_p10k >> "$TRACE"; return 1; }
  change_default_shell() { printf '%s\n' change_default_shell >> "$TRACE"; return 1; }
  enter_zsh_shell() { printf '%s\n' enter_zsh_shell >> "$TRACE"; return 1; }
}

assert_no_gate_mutations() {
  [[ ! -s "$TRACE" ]] || return 1
  ! compgen -G "$HOME/.zshrc.bak.*" >/dev/null || return 1
  ! compgen -G "$HOME/.p10k.zsh.bak.*" >/dev/null || return 1
  [[ ! -e "$HOME/.oh-my-zsh" ]] || return 1
  [[ ! -e "$HOME/.local/share/fonts" ]] || return 1
}

case_test_target_edges() {
  install_side_effect_stubs
  local shape before after
  for shape in dangling live directory zdotdir; do
    rm -rf "$HOME/.zshrc"
    unset ZDOTDIR
    printf 'original\n' > "$CASE_ROOT/original"
    case "$shape" in
      dangling) ln -s "$CASE_ROOT/nope" "$HOME/.zshrc" ;;
      live) ln -s "$CASE_ROOT/original" "$HOME/.zshrc" ;;
      directory) mkdir "$HOME/.zshrc" ;;
      zdotdir) export ZDOTDIR="$CASE_ROOT/other" ;;
    esac
    before="$(ls -la "$HOME")"
    APPLY_PRESET=1
    if check_configuration_targets; then
      printf 'accepted forbidden target: %s\n' "$shape" >&2
      return 1
    fi
    after="$(ls -la "$HOME")"
    [[ "$before" == "$after" ]] || { printf 'target probe altered HOME: %s\n' "$shape" >&2; return 1; }
    [[ "$(< "$CASE_ROOT/original")" == original ]]
    assert_no_gate_mutations
  done

  unset ZDOTDIR
  APPLY_PRESET=0
  export ZDOTDIR="$HOME//"
  check_configuration_targets
  unset ZDOTDIR
  rm -rf "$HOME/.zshrc"
  check_configuration_targets
  [[ "${#CONFIG_EXISTING[@]}" -eq 0 ]]
  : > "$HOME/.zshrc"
  check_configuration_targets
  [[ "${#CONFIG_EXISTING[@]}" -eq 1 && "${CONFIG_EXISTING[0]}" == "$HOME/.zshrc" ]]
  [[ ! -s "$HOME/.zshrc" ]]
  assert_no_gate_mutations
}

case_test_authorization_before_mutations() {
  install_side_effect_stubs
  check_dependencies() { return 0; }
  printf 'export MARKER=original\n' > "$HOME/.zshrc"
  cp "$HOME/.zshrc" "$CASE_ROOT/expected.zshrc"
  if main --unattended --all; then
    printf 'unattended existing config was accepted without consent\n' >&2
    return 1
  fi
  cmp "$CASE_ROOT/expected.zshrc" "$HOME/.zshrc"
  assert_no_gate_mutations || { printf 'side effects before authorization\n' >&2; return 1; }

  local answer
  UNATTENDED=0
  APPLY_PRESET=0
  check_configuration_targets
  for answer in n '' y; do
    printf '%s\n' "$answer" > "$CASE_ROOT/answer"
    TTY_INPUT="$CASE_ROOT/answer"
    CONFIG_AUTHORIZED=0
    if [[ "$answer" == y ]]; then
      authorize_configuration
      [[ "$CONFIG_AUTHORIZED" == 1 ]]
    else
      if authorize_configuration; then
        printf 'consent accepted for answer: <%s>\n' "$answer" >&2
        return 1
      fi
      [[ "$CONFIG_AUTHORIZED" == 0 ]]
    fi
    cmp "$CASE_ROOT/expected.zshrc" "$HOME/.zshrc"
    assert_no_gate_mutations
  done

  APPLY_PRESET=1
  CONFIG_AUTHORIZED=0
  authorize_configuration
  [[ "$CONFIG_AUTHORIZED" == 1 ]]
  cmp "$CASE_ROOT/expected.zshrc" "$HOME/.zshrc"
  assert_no_gate_mutations

  rm "$HOME/.zshrc"
  check_configuration_targets
  CONFIG_AUTHORIZED=0
  APPLY_PRESET=0
  authorize_configuration
  [[ "$CONFIG_AUTHORIZED" == 1 ]]
  assert_no_gate_mutations
}

case_test_zsh_custom_from_config() {
  install_side_effect_stubs
  printf 'export ZSH_CUSTOM=$HOME/.config/omz-custom\n' > "$HOME/.zshrc"
  cp "$HOME/.zshrc" "$CASE_ROOT/expected.zshrc"
  unset ZSH_CUSTOM

  if check_configuration_targets >/dev/null 2>&1; then
    printf 'accepted ZSH_CUSTOM set only by .zshrc\n' >&2
    return 1
  fi
  cmp "$CASE_ROOT/expected.zshrc" "$HOME/.zshrc"
  assert_no_gate_mutations

  export ZSH_CUSTOM="$CASE_ROOT/omz-custom"
  check_configuration_targets
  render_zshrc "$CASE_ROOT/rendered"
  grep -F 'export ZSH_CUSTOM=' "$CASE_ROOT/rendered" >/dev/null
  grep -F "$ZSH_CUSTOM" "$CASE_ROOT/rendered" >/dev/null
}

case_test_consent_target_summary() {
  install_side_effect_stubs
  CASE_HOME="$CASE_ROOT/home with spaces"
  mkdir -p "$CASE_HOME"
  export HOME="$CASE_HOME"
  printf 'original zshrc\n' > "$HOME/.zshrc"
  printf 'original p10k\n' > "$HOME/.p10k.zsh"
  cp "$HOME/.zshrc" "$CASE_ROOT/expected.zshrc"
  cp "$HOME/.p10k.zsh" "$CASE_ROOT/expected.p10k"
  ENABLE_P10K=1
  UNATTENDED=0
  APPLY_PRESET=0
  printf 'n\n' > "$CASE_ROOT/answer"
  TTY_INPUT="$CASE_ROOT/answer"

  check_configuration_targets >/dev/null
  local out
  if out="$(authorize_configuration 2>&1)"; then
    printf 'refusal accepted despite existing targets\n' >&2
    return 1
  fi
  [[ "$out" == *"  modify: $HOME/.zshrc"* && "$out" == *"  modify: $HOME/.p10k.zsh"* ]] || {
    printf 'missing existing targets from consent summary: %s\n' "$out" >&2
    return 1
  }
  cmp "$CASE_ROOT/expected.zshrc" "$HOME/.zshrc"
  cmp "$CASE_ROOT/expected.p10k" "$HOME/.p10k.zsh"
  assert_no_gate_mutations

  rm "$HOME/.zshrc"
  check_configuration_targets >/dev/null
  [[ "${#CONFIG_TARGETS[@]}" -eq 2 && "${#CONFIG_EXISTING[@]}" -eq 1 ]]
  : > "$CASE_ROOT/answer" # EOF must refuse consent.
  if out="$(authorize_configuration 2>&1)"; then
    printf 'EOF accepted despite existing p10k target\n' >&2
    return 1
  fi
  [[ "$out" == *"  create: $HOME/.zshrc"* && "$out" == *"  modify: $HOME/.p10k.zsh"* ]] || {
    printf 'missing P10k-only targets from consent summary: %s\n' "$out" >&2
    return 1
  }
  [[ "$out" == *"Terminal input closed; installation cancelled."* ]]
  [[ ! -e "$HOME/.zshrc" ]]
  cmp "$CASE_ROOT/expected.p10k" "$HOME/.p10k.zsh"
  assert_no_gate_mutations
}

# --- configuration staging and failure cases -------------------------------

config_fixture() {
  printf 'plugins=(git docker)\nalias myalias="echo kept"\nsource "$ZSH/oh-my-zsh.sh"\n' > "$HOME/.zshrc"
  printf 'original p10k\n' > "$HOME/.p10k.zsh"
  cp "$HOME/.zshrc" "$CASE_ROOT/expected.zshrc"
  cp "$HOME/.p10k.zsh" "$CASE_ROOT/expected.p10k"
  check_configuration_targets >/dev/null
  APPLY_PRESET=1
  authorize_configuration >/dev/null
  COMPONENT_STATUS=installed
  stage_p10k() { printf 'typeset -g POWERLEVEL9K_MODE=ascii\n' > "$1"; }
}

assert_config_unchanged() {
  cmp "$CASE_ROOT/expected.zshrc" "$HOME/.zshrc"
  cmp "$CASE_ROOT/expected.p10k" "$HOME/.p10k.zsh"
}

case_test_invalid_candidate_preserves_targets() {
  config_fixture
  declare -F prepare_configuration >/dev/null
  CONFIG_AUTHORIZED=0
  if prepare_configuration; then return 1; fi
  CONFIG_AUTHORIZED=1
  stage_p10k() { printf 'if broken\n' > "$1"; }
  if prepare_configuration && apply_configuration; then return 1; fi
  assert_config_unchanged
  ! compgen -G "$HOME/.zshrc.candidate.*" >/dev/null
  ! compgen -G "$HOME/.p10k.zsh.candidate.*" >/dev/null
  ! compgen -G "$HOME/.zshrc.bak.*" >/dev/null
  ! compgen -G "$HOME/.p10k.zsh.bak.*" >/dev/null
}

case_test_backup_failure_stops_all_writes() {
  config_fixture
  prepare_configuration
  backup_file() {
    [[ "$1" != "$HOME/.p10k.zsh" ]] || return 1
    LAST_BACKUP="$(mktemp "${1}.bak.XXXXXX")"
    cp -p "$1" "$LAST_BACKUP"
  }
  if apply_configuration; then return 1; fi
  assert_config_unchanged
  [[ "${#CONFIG_WRITTEN[@]}" -eq 0 ]]
}

case_test_partial_commit_reports_state() {
  config_fixture
  prepare_configuration
  mv() { [[ "${*: -1}" != "$HOME/.p10k.zsh" ]] || return 1; command mv "$@"; }
  local out
  if out="$(apply_configuration 2>&1)"; then return 1; fi
  ! cmp -s "$CASE_ROOT/expected.zshrc" "$HOME/.zshrc"
  cmp "$CASE_ROOT/expected.p10k" "$HOME/.p10k.zsh"
  local zshrc_backups=("$HOME"/.zshrc.bak.*) p10k_backups=("$HOME"/.p10k.zsh.bak.*)
  [[ "${#zshrc_backups[@]}" -eq 1 && -f "${zshrc_backups[0]}" ]]
  [[ "${#p10k_backups[@]}" -eq 1 && -f "${p10k_backups[0]}" ]]
  cmp "$CASE_ROOT/expected.zshrc" "${zshrc_backups[0]}"
  cmp "$CASE_ROOT/expected.p10k" "${p10k_backups[0]}"
  [[ "$out" == *"[ERROR] Written: $HOME/.zshrc"$'\n'* ]]
  [[ "$out" == *"[ERROR] Not written: $HOME/.p10k.zsh"$'\n'* ]]
  [[ "$out" == *"Restore $HOME/.zshrc from ${zshrc_backups[0]} if needed."* ]]
  [[ "$out" == *"Restore $HOME/.p10k.zsh from ${p10k_backups[0]} if needed."* ]]
}

case_test_authorized_repeat_is_idempotent() {
  config_fixture
  prepare_configuration
  apply_configuration
  check_configuration_targets >/dev/null
  authorize_configuration >/dev/null
  prepare_configuration
  apply_configuration
  [[ "$(grep -c '^# >>> Quick-ZSH Components >>>' "$HOME/.zshrc")" == 1 ]]
  grep -q 'docker' "$HOME/.zshrc"
  grep -q 'myalias' "$HOME/.zshrc"
  zsh -n "$HOME/.zshrc"
  zsh -n "$HOME/.p10k.zsh"
}

case_test_keep_p10k_scope() {
  config_fixture
  OVERWRITE_P10K=0
  KEEP_P10K_PASSED=1
  local consent_summary
  consent_summary="$(authorize_configuration 2>&1)"
  [[ "$consent_summary" == *"  modify: $HOME/.zshrc"* ]]
  [[ "$consent_summary" != *"$HOME/.p10k.zsh"* ]]
  prepare_configuration
  [[ "${#CONFIG_TARGETS[@]}" -eq 1 ]]
  apply_configuration
  cmp "$CASE_ROOT/expected.p10k" "$HOME/.p10k.zsh"
  local out
  out="$(print_summary)"
  [[ "$out" == *"custom appearance"* && "$out" != *"standard appearance applied"* ]]
  rm "$HOME/.p10k.zsh"
  check_configuration_targets >/dev/null
  prepare_configuration
  [[ "${#CONFIG_TARGETS[@]}" -eq 2 ]]
  apply_configuration
  [[ -f "$HOME/.p10k.zsh" ]]

  rm "$HOME/.zshrc"
  APPLY_PRESET=0
  UNATTENDED=1
  TTY_INPUT=""
  CONFIG_AUTHORIZED=0
  check_configuration_targets >/dev/null
  authorize_configuration > "$CASE_ROOT/consent.out" 2>&1
  out="$(< "$CASE_ROOT/consent.out")"
  [[ "$CONFIG_AUTHORIZED" == 1 && "$out" == *"  create: $HOME/.zshrc"* ]]
  [[ "$out" != *"$HOME/.p10k.zsh"* ]]
}

case_test_existing_non_git_component_fails() {
  mkdir "$HOME/.oh-my-zsh"
  check_dependencies() { return 0; }
  retry_download() { printf 'unexpected download\n' >> "$TRACE"; return 1; }
  local out
  if out="$(main --unattended --apply-preset --no-p10k --plugins=none 2>&1)"; then
    printf 'empty non-Git Oh My Zsh directory was accepted\n' >&2
    return 1
  fi
  [[ "$out" == *"Oh My Zsh"* && "$out" == *"installation incomplete"* && "$out" != *"Installation Complete"* ]]
  [[ ! -s "$TRACE" && -z "$(ls -A "$HOME/.oh-my-zsh")" ]]
  [[ ! -e "$HOME/.zshrc" && ! -e "$HOME/.p10k.zsh" ]]
}

case_test_read_only_zshrc_mode_preserved() {
  config_fixture
  chmod 0400 "$HOME/.zshrc"
  prepare_configuration
  [[ "$(stat -c %a "$HOME/.zshrc" 2>/dev/null || stat -f %Lp "$HOME/.zshrc")" == 400 ]]
  [[ "$(stat -c %a "${CONFIG_CANDIDATES[0]}" 2>/dev/null || stat -f %Lp "${CONFIG_CANDIDATES[0]}")" == 400 ]]
  apply_configuration
  [[ "$(stat -c %a "$HOME/.zshrc" 2>/dev/null || stat -f %Lp "$HOME/.zshrc")" == 400 ]]
  grep -q 'myalias' "$HOME/.zshrc"
  local backup="${CONFIG_BACKUPS[0]}"
  [[ -f "$backup" && "$(stat -c %a "$backup" 2>/dev/null || stat -f %Lp "$backup")" == 400 ]]
  cmp "$CASE_ROOT/expected.zshrc" "$backup"
}

case_test_existing_p10k_mode_preserved() {
  config_fixture
  chmod 0644 "$HOME/.p10k.zsh"
  prepare_configuration
  [[ "$(stat -c %a "${CONFIG_CANDIDATES[1]}" 2>/dev/null || stat -f %Lp "${CONFIG_CANDIDATES[1]}")" == 644 ]]
  apply_configuration
  [[ "$(stat -c %a "$HOME/.p10k.zsh" 2>/dev/null || stat -f %Lp "$HOME/.p10k.zsh")" == 644 ]]
  grep -q POWERLEVEL9K_MODE=ascii "$HOME/.p10k.zsh"
  [[ "$(stat -c %a "${CONFIG_BACKUPS[1]}" 2>/dev/null || stat -f %Lp "${CONFIG_BACKUPS[1]}")" == 644 ]]
  cmp "$CASE_ROOT/expected.p10k" "${CONFIG_BACKUPS[1]}"
}

case_test_font_status_and_summary() {
  CONFIG_STATUS=applied
  COMPONENT_STATUS=installed
  CONFIG_TARGETS=("$HOME/.zshrc")
  CONFIG_BACKUPS=("")
  INSTALL_FONT=1
  fc-cache() { return 0; }
  download_file() { printf '\000\001\000\000font fixture\n' > "$2"; }
  install_fonts
  [[ "$FONT_STATUS" == installed ]]
  local out
  out="$(print_summary)"
  [[ "$out" == *"Installation Complete"* && "$out" == *"[OK] MesloLGS NF Fonts"* ]]
  download_file() { return 1; }
  if install_fonts; then return 1; fi
  [[ "$FONT_STATUS" == failed ]]
  if out="$(print_summary)"; then return 1; fi
  [[ "$out" == *"installation incomplete"* && "$out" == *"[NOT COMPLETE] MesloLGS NF Fonts"* && "$out" != *"Installation Complete"* ]]
  [[ "$COMPONENT_STATUS" == installed && "$CONFIG_STATUS" == applied ]]

  # Exercise the real main failure path without installing components or fonts.
  check_dependencies() { return 0; }
  install_oh_my_zsh() { return 0; }
  install_themes_and_plugins() { return 0; }
  prepare_configuration() { CONFIG_STATUS=staged; return 0; }
  apply_configuration() { CONFIG_STATUS=applied; return 0; }
  if out="$(main --unattended --with-font --no-p10k --plugins=none 2>&1)"; then return 1; fi
  [[ "$out" == *"configuration applied, components installed"* && "$out" == *"[NOT COMPLETE] MesloLGS NF Fonts"* && "$out" != *"Installation Complete"* ]]
}

case_test_font_content_validation() {
  INSTALL_FONT=1
  OSTYPE=linux-gnu
  uname() { printf 'Linux\n'; }
  local font_dir="$HOME/.local/share/fonts"
  local font_path="$font_dir/MesloLGS NF Regular.ttf"
  mkdir -p "$font_dir"
  printf 'original font\n' > "$font_path"
  cp "$font_path" "$CASE_ROOT/expected.font"
  download_file() { printf '<html>not a font</html>\n' > "$2"; }
  if install_fonts; then
    printf 'accepted an HTML response as a font\n' >&2
    return 1
  fi
  [[ "$FONT_STATUS" == failed ]]
  cmp "$CASE_ROOT/expected.font" "$font_path"
  ! compgen -G "$font_dir/*.candidate.*" >/dev/null

  download_file() { printf '\000\001\000\000font fixture\n' > "$2"; }
  install_fonts
  [[ "$FONT_STATUS" == installed ]]
  [[ "$(od -An -tx1 -N4 "$font_path" | tr -d ' \n')" == 00010000 ]]
}

case_test_download_failure_status() {
  config_fixture
  local out
  download_file() { printf '%s\n' download >> "$TRACE"; return 1; }
  # Force a remote preset source without touching the real network.
  stage_p10k() { download_file https://invalid.example/preset "$1"; }
  check_dependencies() { return 0; }
  install_oh_my_zsh() { return 0; }
  install_themes_and_plugins() { return 0; }
  local status=0
  out="$(main --unattended --apply-preset --overwrite-p10k --plugins=none 2>&1)" || status=$?
  [[ "$status" -ne 0 ]]
  [[ "$out" == *"installation incomplete: configuration not-applied, components installed."* ]]
  [[ "$out" == *"No configuration files were applied."* && "$out" != *"Installation Complete"* ]]
  [[ -s "$TRACE" ]]
  assert_config_unchanged
  retry_download() { return 1; }
  if clone_or_update remote "$CASE_ROOT/missing" fixture; then return 1; fi
  mkdir -p "$CASE_ROOT/existing/.git"
  git() {
    case "$*" in
      *symbolic-ref*) printf 'main\n' ;;
      *config*) printf 'origin\n' ;;
      *get-url*) printf 'https://example.invalid/repo\n' ;;
      *merge*) return 1 ;;
    esac
  }
  if clone_or_update remote "$CASE_ROOT/existing" fixture; then return 1; fi
  retry_download() { return 0; }
  if clone_or_update remote "$CASE_ROOT/existing" fixture; then return 1; fi
}

case_test_retry_switch_source() {
  local attempts=0 urls="$CASE_ROOT/urls" prompts="$CASE_ROOT/prompts"
  GH_MIRROR_PREFIX="https://mirror.invalid/"
  TTY_INPUT="$CASE_ROOT/answer"
  sleep() { :; }
  prompt_yes_no() {
    [[ "$1" == switch_source ]] || return 1
    printf '%s\n' "$1" >> "$prompts"
    printf -v "$1" '%s' 1
  }
  probe_switch() {
    attempts=$((attempts + 1))
    printf '%s\n' "$1" >> "$urls"
    [[ "$attempts" -gt 3 ]]
  }

  USE_MIRROR=0
  retry_download https://github.com/example/fixture probe_switch
  [[ "$attempts" == 4 && "$USE_MIRROR" == 1 ]]
  [[ "$(< "$urls")" == $'https://github.com/example/fixture\nhttps://github.com/example/fixture\nhttps://github.com/example/fixture\nhttps://mirror.invalid/https://github.com/example/fixture' ]]
  [[ "$(< "$prompts")" == switch_source ]]

  attempts=0
  : > "$urls"
  : > "$prompts"
  USE_MIRROR=1
  retry_download https://github.com/example/fixture probe_switch
  [[ "$attempts" == 4 && "$USE_MIRROR" == 0 ]]
  [[ "$(sed -n '1p' "$urls")" == "https://mirror.invalid/https://github.com/example/fixture" ]]
  [[ "$(sed -n '4p' "$urls")" == "https://github.com/example/fixture" ]]
  [[ "$(< "$prompts")" == switch_source ]]

  attempts=0
  : > "$urls"
  : > "$prompts"
  USE_MIRROR=0
  probe_switch() {
    attempts=$((attempts + 1))
    printf '%s\n' "$1" >> "$urls"
    return 1
  }
  if retry_download https://github.com/example/fixture probe_switch; then
    printf 'exhausted switch retry unexpectedly succeeded\n' >&2
    return 1
  fi
  [[ "$attempts" == 6 && "$(wc -l < "$prompts" | tr -d ' ')" == 1 ]]
  [[ "$USE_MIRROR" == 1 ]]
  [[ "$(sed -n '4p' "$urls")" == "https://mirror.invalid/https://github.com/example/fixture" ]]
}

# --- appearance cases ------------------------------------------------------

case_test_default_and_pretty_menu() {
  TTY_INPUT="$CASE_ROOT/answer"
  printf '\n' > "$TTY_INPUT"
  interactive_menu >/dev/null
  [[ "$PRESET" == plain && "$INSTALL_FONT" == 0 ]]
  printf '2\n' > "$TTY_INPUT"
  interactive_menu >/dev/null
  [[ "$PRESET" == pretty && "$INSTALL_FONT" == 0 ]]
  [[ "$ENABLE_P10K" == 1 && "$ENABLE_AUTOSUGGESTIONS" == 1 &&
     "$ENABLE_SYNTAX_HIGHLIGHTING" == 1 && "$ENABLE_COMPLETIONS" == 1 ]]
  printf '3\n' > "$TTY_INPUT"
  prompt_yes_no() {
    [[ "$1" != INSTALL_FONT || "$3" == 0 ]] || return 1
    printf -v "$1" '%s' "$3"
  }
  interactive_menu >/dev/null
  [[ "$INSTALL_FONT" == 0 ]]
  # An explicit appearance must survive the interactive menu's default choice.
  CUSTOM_INTERACTIVE=0
  printf '\n' > "$TTY_INPUT"
  parse_args --preset=pretty
  interactive_menu >/dev/null
  [[ "$PRESET" == pretty && "$INSTALL_FONT" == 0 ]]
  ( parse_args --preset=pretty --unattended; [[ "$PRESET" == pretty ]] )
  # --all opts into fonts, not into a font-dependent prompt.
  ( PRESET=plain; parse_args --all; [[ "$PRESET" == plain && "$INSTALL_FONT" == 1 ]] )
}

case_test_environment_font_menu() {
  # Load defaults from a fresh environment, then exercise both profile choices
  # without running main() or touching anything outside the isolated HOME.
  local choice
  for choice in 1 2; do
    printf '%s\n' "$choice" > "$CASE_ROOT/answer"
    env INSTALL_FONT=1 HOME="$CASE_HOME" bash -euo pipefail -c '
      source "$1"
      parse_args
      TTY_INPUT="$2"
      interactive_menu >/dev/null
      [[ "$INSTALL_FONT" == 1 ]]
      if [[ "$3" == 1 ]]; then
        [[ "$PRESET" == plain ]]
      else
        [[ "$PRESET" == pretty ]]
      fi
    ' -- "$LOADER_FILE" "$CASE_ROOT/answer" "$choice"
  done
  [[ -z "$(ls -A "$CASE_HOME")" ]]
}

case_test_preset_sources() {
  local checkout="$CASE_ROOT/checkout" target="$CASE_ROOT/preset" preset
  mkdir -p "$checkout"
  sed '$d' "$INSTALLER" > "$checkout/install.sh"
  cp "$REPO_ROOT/.p10k.zsh" "$checkout/.p10k.zsh"
  cp "$REPO_ROOT/.p10k-plain.zsh" "$checkout/.p10k-plain.zsh"
  # Source from a real local checkout path, not load_installer's /dev/fd path.
  for preset in plain pretty; do
    ( source "$checkout/install.sh"; PRESET="$preset"; stage_p10k "$target" )
    if [[ "$preset" == plain ]]; then
      cmp "$checkout/.p10k-plain.zsh" "$target"
    else
      cmp "$checkout/.p10k.zsh" "$target"
    fi
  done
  # A remotely executed installer cannot see sibling files. Intercept the
  # existing downloader to check URL selection and failure propagation offline.
  download_file() { printf '%s\n' "$1" >> "$TRACE"; return 1; }
  for preset in plain pretty; do
    PRESET="$preset"
    if stage_p10k "$target"; then return 1; fi
  done
  [[ "$(< "$TRACE")" == $'https://raw.githubusercontent.com/donald-trump86/Quick-ZSH/main/.p10k-plain.zsh\nhttps://raw.githubusercontent.com/donald-trump86/Quick-ZSH/main/.p10k.zsh' ]]
  download_file() { cp "$REPO_ROOT/${1##*/}" "$2"; }
  for preset in plain pretty; do
    PRESET="$preset"
    stage_p10k "$target"
    if [[ "$preset" == plain ]]; then
      cmp "$REPO_ROOT/.p10k-plain.zsh" "$target"
    else
      cmp "$REPO_ROOT/.p10k.zsh" "$target"
    fi
  done
}

case_test_common_config_identical() {
  # Existing user-owned instant prompt snippets and aliases survive both modes;
  # only the generated component block must match across appearances.
  printf 'plugins=(git docker)\nalias mine=kept\n# user p10k-instant-prompt snippet\n' > "$HOME/.zshrc"
  local plain="$CASE_ROOT/plain.zshrc" pretty="$CASE_ROOT/pretty.zshrc"
  PRESET=plain render_zshrc "$plain"
  PRESET=pretty render_zshrc "$pretty"
  grep -q 'Quick-ZSH Instant Prompt' "$pretty"
  grep -q 'plugins+=(zsh-syntax-highlighting)' "$plain"
  grep -q 'alias mine=kept' "$plain"
  grep -q 'alias mine=kept' "$pretty"
  rm "$HOME/.zshrc"
  PRESET=plain render_zshrc "$plain"
  ! grep -q 'Quick-ZSH Instant Prompt' "$plain"
  PRESET=pretty render_zshrc "$pretty"
  grep -q 'Quick-ZSH Instant Prompt' "$pretty"
  # Fresh files necessarily differ: Pretty retains its instant-prompt block,
  # while Plain must not inject one. The shared component block is identical.
  ! cmp -s "$plain" "$pretty"
  sed -n '/^# >>> Quick-ZSH Components >>>$/,/^# <<< Quick-ZSH Components <<<$/p' "$plain" > "$CASE_ROOT/plain-components"
  sed -n '/^# >>> Quick-ZSH Components >>>$/,/^# <<< Quick-ZSH Components <<<$/p' "$pretty" > "$CASE_ROOT/pretty-components"
  cmp "$CASE_ROOT/plain-components" "$CASE_ROOT/pretty-components"
  CONFIG_STATUS=applied
  CONFIG_TARGETS=()
  CONFIG_BACKUPS=()
  CONFIG_WRITTEN=()
  COMPONENT_STATUS=installed
  INSTALL_FONT=0
  ENABLE_P10K=1
  CUSTOM_APPEARANCE=0
  local out
  PRESET=plain
  out="$(print_summary)"
  [[ "$out" == *"plain standard appearance applied."* ]]
  PRESET=pretty
  out="$(print_summary)"
  [[ "$out" == *"pretty standard appearance applied."* ]]
  CUSTOM_APPEARANCE=1
  out="$(print_summary)"
  [[ "$out" == *"custom appearance retained"* && "$out" != *"standard appearance applied"* ]]
}

case_test_disabled_plugins_are_removed() {
  local initial='plugins=(git docker zsh-autosuggestions zsh-syntax-highlighting zsh-completions)'
  printf '%s\n' "$initial" > "$HOME/.zshrc"
  ENABLE_AUTOSUGGESTIONS=0
  ENABLE_SYNTAX_HIGHLIGHTING=0
  ENABLE_COMPLETIONS=0
  render_zshrc "$CASE_ROOT/rendered.zshrc"
  sed -n '/^# >>> Quick-ZSH Components >>>$/,/^# <<< Quick-ZSH Components <<<$/p' \
    "$CASE_ROOT/rendered.zshrc" > "$CASE_ROOT/components"
  zsh -fc '
    plugins=(git docker zsh-autosuggestions zsh-syntax-highlighting zsh-completions)
    source "$1"
    [[ "${(j: :)plugins}" == "git docker" ]]
  ' -- "$CASE_ROOT/components"
}

case_test_plain_preset_is_ascii() {
  local file="$REPO_ROOT/.p10k-plain.zsh"
  [[ -f "$file" ]]
  grep -Eq '^[[:space:]]*typeset -g POWERLEVEL9K_MODE=ascii$' "$file"
  grep -Eq "^[[:space:]]*typeset -g POWERLEVEL9K_VCS_SHORTEN_DELIMITER='\.\.'$" "$file"
  [[ "$(grep -Ec '\\[uU][[:xdigit:]]{4,8}' "$file" || :)" == 0 ]]
  [[ "$(LC_ALL=C tr -cd '\200-\377' < "$file" | wc -c | tr -d '[:space:]')" == 0 ]]
  zsh -n "$file"
}

case_test_plain_preset_local_ascii_expansions() {
  # Offline Task 3 check of the actual local preset, not upstream icons or a
  # complete prompt render (those require the Task 5 integration environment).
  zsh -fc '
    set -e
    source "$1"
    [[ $POWERLEVEL9K_MODE == ascii && $POWERLEVEL9K_ICON_PADDING == none ]]
    [[ $POWERLEVEL9K_LEFT_PROMPT_ELEMENTS == "context dir vcs newline prompt_char" ]]
    [[ $POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS == status ]]
    [[ $POWERLEVEL9K_VCS_SHORTEN_DELIMITER == .. ]]
    # Must stay unset: P10k renders an empty vcs segment in that mode, which
    # would hide the Git branch the Plain preset is required to show.
    [[ $POWERLEVEL9K_VCS_DISABLE_GITSTATUS_FORMATTING != true ]]
    [[ $POWERLEVEL9K_INSTANT_PROMPT == off ]]
    local name side part state vi expected rendered
    for side in LEFT RIGHT; do
      name=POWERLEVEL9K_${side}_SEGMENT_SEPARATOR
      [[ -z ${(P)name} ]]
      name=POWERLEVEL9K_${side}_SUBSEGMENT_SEPARATOR
      [[ ${(P)name} == "|" ]]
      for part in FIRST LAST; do
        for state in START END; do
          name=POWERLEVEL9K_${side}_PROMPT_${part}_SEGMENT_${state}_SYMBOL
          [[ -z ${(P)name} ]]
        done
      done
    done
    for part in FIRST NEWLINE LAST; do
      for side in PREFIX SUFFIX; do
        name=POWERLEVEL9K_MULTILINE_${part}_PROMPT_${side}
        [[ -z ${(P)name} ]]
      done
    done
    for state in OK ERROR; do
      name=POWERLEVEL9K_STATUS_${state}_VISUAL_IDENTIFIER_EXPANSION
      [[ -z ${(P)name} ]]
      for vi in VIINS VICMD VIVIS VIOWR; do
        case "$vi" in
          VIINS) expected=\> ;; VICMD) expected=\< ;;
          VIVIS) expected=V ;; VIOWR) expected=\^ ;;
        esac
        name=POWERLEVEL9K_PROMPT_CHAR_${state}_${vi}_CONTENT_EXPANSION
        [[ ${(P)name} == "$expected" ]]
        rendered=$(print -nP -- "${(P)name}")
        [[ -z $(print -rn -- "$rendered" | LC_ALL=C tr -cd "\\200-\\377") ]]
      done
    done
    rendered=$(print -nP -- "$POWERLEVEL9K_VCS_SHORTEN_DELIMITER")
    [[ -z $(print -rn -- "$rendered" | LC_ALL=C tr -cd "\\200-\\377") ]]
  ' -- "$REPO_ROOT/.p10k-plain.zsh"
}

case_test_preset_reload() {
  zsh -fc '
    set -e
    plugins=(git docker zsh-autosuggestions zsh-syntax-highlighting zsh-completions)
    HISTFILE="$HOME/.zsh_history"
    HISTSIZE=1234 SAVEHIST=456
    setopt append_history hist_ignore_dups
    bindkey -e
    bindkey "^X^Q" accept-line
    shared_snapshot() {
      bindkey -L > "$2/$1-bindkey"
      setopt > "$2/$1-options"
      typeset -p plugins HISTFILE HISTSIZE SAVEHIST > "$2/$1-config"
    }
    shared_unchanged() {
      local part
      shared_snapshot "$1" "$2"
      for part in bindkey options config; do
        cmp "$2/before-$part" "$2/$1-$part"
      done
    }
    shared_snapshot before "$3"
    source "$1"
    shared_unchanged pretty-first "$3"
    integer reloads=0
    p10k() { [[ $1 == reload ]] && (( ++reloads )); }
    typeset -g POWERLEVEL9K_STALE_MARKER=dirty
    typeset -g DEFAULT_USER=dirty
    source "$2"
    shared_unchanged plain-first "$3"
    [[ -z ${POWERLEVEL9K_STALE_MARKER+x} && -z ${DEFAULT_USER+x} ]]
    [[ $POWERLEVEL9K_MODE == ascii && $POWERLEVEL9K_VCS_SHORTEN_DELIMITER == .. ]]
    [[ $POWERLEVEL9K_LEFT_PROMPT_ELEMENTS == "context dir vcs newline prompt_char" ]]
    [[ $POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS == status ]]
    [[ $POWERLEVEL9K_INSTANT_PROMPT == off && $POWERLEVEL9K_VCS_DISABLE_GITSTATUS_FORMATTING != true ]]
    [[ $POWERLEVEL9K_STATUS_OK_VISUAL_IDENTIFIER_EXPANSION == "" && $POWERLEVEL9K_STATUS_ERROR_VISUAL_IDENTIFIER_EXPANSION == "" ]]
    [[ $POWERLEVEL9K_PROMPT_CHAR_OK_VIINS_CONTENT_EXPANSION == ">" && $POWERLEVEL9K_PROMPT_CHAR_ERROR_VICMD_CONTENT_EXPANSION == "<" ]]
    [[ $POWERLEVEL9K_PROMPT_CHAR_OK_VIVIS_CONTENT_EXPANSION == V && $POWERLEVEL9K_PROMPT_CHAR_ERROR_VIOWR_CONTENT_EXPANSION == "^" ]]
    [[ $POWERLEVEL9K_CONFIG_FILE == ${2:a} ]]
    typeset -pm "POWERLEVEL9K_*" > "$3/first"
    source "$2"
    shared_unchanged plain-again "$3"
    typeset -pm "POWERLEVEL9K_*" > "$3/second"
    cmp "$3/first" "$3/second"
    source "$1"
    shared_unchanged pretty-again "$3"
    [[ $POWERLEVEL9K_MODE == nerdfont-v3 && $POWERLEVEL9K_CONFIG_FILE == ${1:a} ]]
    [[ -z ${POWERLEVEL9K_VCS_SHORTEN_DELIMITER+x} && -z ${POWERLEVEL9K_STALE_MARKER+x} ]]
    (( reloads == 3 ))
  ' -- "$REPO_ROOT/.p10k.zsh" "$REPO_ROOT/.p10k-plain.zsh" "$CASE_ROOT"
}

run_appearance() {
  run_case test_default_and_pretty_menu
  run_case test_environment_font_menu
  run_case test_preset_sources
  run_case test_common_config_identical
  run_case test_disabled_plugins_are_removed
  run_case test_plain_preset_is_ascii
  run_case test_plain_preset_local_ascii_expansions
  run_case test_preset_reload
}

# --- explicit login shell switching ---------------------------------------

shell_fixture() {
  mkdir -p "$CASE_ROOT/bin"
  printf '#!/bin/sh\nexit 0\n' > "$CASE_ROOT/bin/zsh"
  printf '#!/bin/sh\nprintf "chsh:%%s\\n" "$*" >> "$TRACE"\nexit 1\n' > "$CASE_ROOT/bin/chsh"
  chmod +x "$CASE_ROOT/bin/zsh" "$CASE_ROOT/bin/chsh"
  ln -s "$(builtin command -v cat)" "$CASE_ROOT/bin/cat"
  ln -s "$(builtin command -v rm)" "$CASE_ROOT/bin/rm"
  PATH="$CASE_ROOT/bin"
  SHELL_TEST_LOGIN=/bin/bash
  SHELL_ALLOWED=1
  SHELL_TEST_CHSH_EXIT=0
  SHELL_CHSH_MISSING=0
  PROBES="$CASE_ROOT/probes"
  : > "$PROBES"
  # All account queries, allow-list checks, shell changes, and privilege
  # escalation are replaced in this case; no real chsh can ever be called.
  command() {
    printf 'command:%s\n' "$*" >> "$PROBES"
    if [[ "$*" == '-v chsh' && "$SHELL_CHSH_MISSING" == 1 ]]; then return 1; fi
    builtin command "$@"
  }
  id() { printf 'id:%s\n' "$*" >> "$PROBES"; [[ "$*" == -un ]] && printf 'fixture\n'; }
  getent() {
    printf 'getent:%s\n' "$*" >> "$PROBES"
    [[ "$*" == 'passwd fixture' ]] && printf 'fixture:x:1000:1000::/home/fixture:%s\n' "$SHELL_TEST_LOGIN"
  }
  shell_is_allowed() {
    printf 'allow:%s\n' "$*" >> "$PROBES"
    [[ "$*" == "$CASE_ROOT/bin/zsh" && "$SHELL_ALLOWED" == 1 ]]
  }
  chsh() {
    printf 'chsh:%s\n' "$*" >> "$TRACE"
    [[ "$SHELL_TEST_CHSH_EXIT" == 0 ]]
  }
  sudo() { printf 'sudo:%s\n' "$*" >> "$TRACE"; return 1; }
  doas() { printf 'doas:%s\n' "$*" >> "$TRACE"; return 1; }
}

assert_no_privileged_shell_change() {
  [[ "$(< "$TRACE")" != *sudo:* && "$(< "$TRACE")" != *doas:* ]]
  [[ "$(< "$TRACE")" != *'/etc/shells'* ]]
}

case_test_shell_login_path_match() {
  shell_fixture
  CHSH_REQUESTED=1
  SHELL_TEST_LOGIN="$CASE_ROOT/bin/zsh"
  change_default_shell > "$CASE_ROOT/output" 2>&1
  [[ "$SHELL_CHANGE_STATUS" == already-zsh && ! -s "$TRACE" ]]

  SHELL_TEST_LOGIN=/usr/bin/zsh
  TTY_INPUT="$CASE_ROOT/terminal"
  change_default_shell > "$CASE_ROOT/output" 2>&1
  [[ "$SHELL_CHANGE_STATUS" == changed ]]
  [[ "$(< "$TRACE")" == "chsh:-s $CASE_ROOT/bin/zsh" ]]
  [[ "$(< "$CASE_ROOT/output")" != *'already has Zsh'* ]]
  assert_no_privileged_shell_change
}

case_test_shell_switch_outcomes() {
  shell_fixture
  CHSH_REQUESTED=0
  change_default_shell
  [[ "$SHELL_CHANGE_STATUS" == unchanged && ! -s "$TRACE" && ! -s "$PROBES" ]]

  CHSH_REQUESTED=1
  SHELL_TEST_LOGIN="$CASE_ROOT/bin/zsh"
  change_default_shell
  [[ "$SHELL_CHANGE_STATUS" == already-zsh && ! -s "$TRACE" ]]
  [[ "$(< "$PROBES")" != *allow:* ]]

  SHELL_TEST_LOGIN=/bin/bash
  : > "$TRACE"
  : > "$PROBES"
  SHELL_ALLOWED=0
  TTY_INPUT="$CASE_ROOT/terminal"
  UNATTENDED=0
  if change_default_shell > "$CASE_ROOT/output" 2>&1; then return 1; fi
  [[ "$SHELL_CHANGE_STATUS" == failed && ! -s "$TRACE" ]]
  [[ "$(< "$PROBES")" == *allow:* && "$(< "$CASE_ROOT/output")" == *'/etc/shells'* ]]

  SHELL_ALLOWED=1
  SHELL_CHSH_MISSING=1
  : > "$PROBES"
  if change_default_shell > "$CASE_ROOT/output" 2>&1; then return 1; fi
  [[ "$SHELL_CHANGE_STATUS" == failed && ! -s "$TRACE" ]]
  [[ "$(< "$CASE_ROOT/output")" == *chsh* ]]

  SHELL_CHSH_MISSING=0
  : > "$PROBES"
  change_default_shell
  [[ "$SHELL_CHANGE_STATUS" == changed ]]
  [[ "$(< "$TRACE")" == "chsh:-s $CASE_ROOT/bin/zsh" ]]
  assert_no_privileged_shell_change

  : > "$TRACE"
  SHELL_TEST_CHSH_EXIT=1
  if change_default_shell > "$CASE_ROOT/output" 2>&1; then return 1; fi
  [[ "$SHELL_CHANGE_STATUS" == failed ]]
  [[ "$(< "$TRACE")" == "chsh:-s $CASE_ROOT/bin/zsh" ]]
  [[ "$(< "$CASE_ROOT/output")" == *'chsh failed'* ]]
  assert_no_privileged_shell_change

  for mode in unattended no-terminal; do
    : > "$TRACE"
    : > "$PROBES"
    TTY_INPUT="$CASE_ROOT/terminal"
    UNATTENDED=0
    if [[ "$mode" == unattended ]]; then UNATTENDED=1; else TTY_INPUT=""; fi
    if change_default_shell > "$CASE_ROOT/output" 2>&1; then return 1; fi
    [[ "$SHELL_CHANGE_STATUS" == failed && ! -s "$TRACE" ]]
    [[ "$(< "$CASE_ROOT/output")" == *'manually'* ]]
    assert_no_privileged_shell_change
  done
}

case_test_shell_main_summary() {
  shell_fixture
  check_dependencies() { return 0; }
  setup_interactive_input() { TTY_INPUT="$CASE_ROOT/terminal"; }
  select_download_source() { :; }
  install_oh_my_zsh() { return 0; }
  install_themes_and_plugins() { return 0; }
  prepare_configuration() { CONFIG_STATUS=staged; return 0; }
  apply_configuration() {
    printf 'installed\n' > "$HOME/.zshrc"
    CONFIG_WRITTEN=("$HOME/.zshrc")
    CONFIG_STATUS=applied
  }
  SHELL_TEST_CHSH_EXIT=1
  local status=0
  main --chsh --no-p10k --plugins=none > "$CASE_ROOT/output" 2>&1 || status=$?
  trap 'cleanup_temporary; rm -rf -- "$CASE_ROOT"' EXIT
  [[ "$status" -ne 0 ]]
  [[ "$COMPONENT_STATUS" == installed && "$CONFIG_STATUS" == applied && "$SHELL_CHANGE_STATUS" == failed ]]
  [[ "$(< "$CASE_ROOT/output")" == *'environment installed'* && "$(< "$CASE_ROOT/output")" == *'login shell not switched'* ]]
  [[ "$(< "$CASE_ROOT/output")" == *'chsh -s'* && -f "$HOME/.zshrc" ]]
  [[ "$(< "$TRACE")" == "chsh:-s $CASE_ROOT/bin/zsh" ]]
  assert_no_privileged_shell_change

  SHELL_TEST_CHSH_EXIT=0
  : > "$TRACE"
  status=0
  main --chsh --unattended --apply-preset --no-p10k --plugins=none > "$CASE_ROOT/output" 2>&1 || status=$?
  trap 'cleanup_temporary; rm -rf -- "$CASE_ROOT"' EXIT
  [[ "$status" -ne 0 ]]
  [[ "$CONFIG_STATUS" == applied && "$COMPONENT_STATUS" == installed && "$SHELL_CHANGE_STATUS" == failed ]]
  [[ "$(< "$CASE_ROOT/output")" == *'environment installed'* && "$(< "$CASE_ROOT/output")" == *'login shell not switched'* ]]
  [[ ! -s "$TRACE" ]]
  assert_no_privileged_shell_change

  UNATTENDED=0
  : > "$TRACE"
  status=0
  main --chsh --apply-preset --no-p10k --plugins=none > "$CASE_ROOT/output" 2>&1 || status=$?
  trap 'cleanup_temporary; rm -rf -- "$CASE_ROOT"' EXIT
  [[ "$status" -eq 0 && "$SHELL_CHANGE_STATUS" == changed && "$CONFIG_STATUS" == applied ]]
  [[ "$(< "$CASE_ROOT/output")" == *'login shell changed'* ]]
  [[ "$(< "$TRACE")" == "chsh:-s $CASE_ROOT/bin/zsh" ]]
  assert_no_privileged_shell_change

  SHELL_TEST_LOGIN="$CASE_ROOT/bin/zsh"
  : > "$TRACE"
  status=0
  main --chsh --apply-preset --no-p10k --plugins=none > "$CASE_ROOT/output" 2>&1 || status=$?
  trap 'cleanup_temporary; rm -rf -- "$CASE_ROOT"' EXIT
  [[ "$status" -eq 0 && "$SHELL_CHANGE_STATUS" == already-zsh && "$CONFIG_STATUS" == applied ]]
  [[ "$(< "$CASE_ROOT/output")" == *'login shell is already Zsh'* && ! -s "$TRACE" ]]
}

run_shell() {
  run_case test_shell_login_path_match
  run_case test_shell_switch_outcomes
  run_case test_shell_main_summary
}

# --- dispatch --------------------------------------------------------------

run_config() {
  run_case test_invalid_candidate_preserves_targets
  run_case test_backup_failure_stops_all_writes
  run_case test_partial_commit_reports_state
  run_case test_authorized_repeat_is_idempotent
  run_case test_keep_p10k_scope
  run_case test_existing_non_git_component_fails
  run_case test_read_only_zshrc_mode_preserved
  run_case test_existing_p10k_mode_preserved
  run_case test_font_status_and_summary
  run_case test_font_content_validation
  run_case test_download_failure_status
  run_case test_retry_switch_source
}

run_gate() {
  run_case test_default_flags
  run_case test_bash_c_arguments
  run_case test_unknown_and_conflicting_options
  run_case test_missing_dependencies
  run_case test_target_edges
  run_case test_zsh_custom_from_config
  run_case test_authorization_before_mutations
  run_case test_consent_target_summary
}

main() {
  local group
  if [[ "${1:-}" == "__case__" ]]; then
    new_case "$2"
    load_installer
    trap 'cleanup_temporary; rm -rf -- "$CASE_ROOT"' EXIT
    "case_$2"
    return 0
  fi

  [[ $# -gt 0 ]] || { usage; exit 1; }
  for group in "$@"; do
    case "$group" in
      gate) run_gate ;;
      config) run_config ;;
      appearance) run_appearance ;;
      shell) run_shell ;;
      all) run_gate; run_config; run_appearance; run_shell ;;
      *) usage; exit 1 ;;
    esac
  done

  if [[ "$FAILED" == "1" ]]; then
    exit 1
  fi
}

main "$@"
