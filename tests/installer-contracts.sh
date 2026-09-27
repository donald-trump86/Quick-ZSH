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

# Exercise the two documented remote invocation shapes. In the first, $0 is
# "--"; in the second, $0 is the flag itself and there are no positional args.
probe_remote_shape() {
  ( cd "$REPO_ROOT" && bash -c 'source <(sed "\$d" install.sh); parse_args "$0" "$@"; printf "%s|%s|%s\n" "$PRESET" "$APPLY_PRESET" "$CHSH_REQUESTED"' "$@" )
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

# --- dispatch --------------------------------------------------------------

run_gate() {
  run_case test_default_flags
  run_case test_bash_c_arguments
  run_case test_unknown_and_conflicting_options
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
