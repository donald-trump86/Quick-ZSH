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
Usage: bash tests/installer-contracts.sh <group>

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
  source <(sed '$d' "$INSTALLER")
}

# Per-case isolation: fresh temp HOME, trace log, and a clean permission
# environment. A permission exported by the caller must never leak into a case.
new_case() {
  CASE_NAME="$1"
  CASE_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/quick-zsh-case.XXXXXX")"
  CASE_HOME="$CASE_ROOT/home"
  TRACE="$CASE_ROOT/trace"
  mkdir -p "$CASE_HOME"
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
  ( cd "$REPO_ROOT" && bash -c 'source <(sed "\$d" install.sh); parse_args "$@"; printf "%s|%s|%s\n" "$PRESET" "$APPLY_PRESET" "$CHSH_REQUESTED"' "$@" )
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
  expect_fail --plugins=autosuggestions,bogus
  expect_fail --chsh --skip-chsh
  expect_fail --skip-chsh --chsh
  expect_fail --keep-p10k --overwrite-p10k
  expect_fail --overwrite-p10k --keep-p10k
  expect_ok --apply-preset --keep-p10k

  # A permission inherited from the environment must not survive the script's
  # own initialisation. Inject it before the installer is sourced.
  local out
  out="$( cd "$REPO_ROOT" && env APPLY_PRESET=1 CHSH_REQUESTED=1 bash -c 'source <(sed "\$d" install.sh); parse_args; printf "%s|%s\n" "$APPLY_PRESET" "$CHSH_REQUESTED"' )"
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
  if main --unattended --chsh; then
    printf 'unsupported --chsh request succeeded\n' >&2
    return 1
  fi
  assert_no_gate_mutations || { printf 'shell request reached a side effect\n' >&2; return 1; }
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

# --- dispatch --------------------------------------------------------------

run_gate() {
  run_case test_default_flags
  run_case test_bash_c_arguments
  run_case test_unknown_and_conflicting_options
  run_case test_missing_dependencies
  run_case test_target_edges
  run_case test_authorization_before_mutations
  run_case test_consent_target_summary
}

main() {
  local group="${1:-}"
  if [[ "${1:-}" == "__case__" ]]; then
    new_case "$2"
    load_installer
    "case_$2"
    return 0
  fi

  case "$group" in
    gate)
      run_gate
      ;;
    config|appearance|shell|all)
      printf 'group "%s" is not implemented yet.\n' "$group" >&2
      exit 1
      ;;
    *)
      usage
      exit 1
      ;;
  esac

  if [[ "$FAILED" == "1" ]]; then
    exit 1
  fi
}

main "$@"
