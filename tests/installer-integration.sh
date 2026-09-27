#!/usr/bin/env bash
# Real, non-root Linux integration. Run only inside an expendable user/container.
set -euo pipefail

[[ $(id -u) -ne 0 ]] || { echo 'Integration must run as an ordinary user' >&2; exit 1; }
for group in $(id -Gn); do
  [[ "$group" != sudo ]] || { echo 'Integration user must not have sudo membership' >&2; exit 1; }
done
for program in zsh git curl python3 timeout; do
  command -v "$program" >/dev/null || { echo "Missing preinstalled $program" >&2; exit 1; }
done

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
case_dir="$(mktemp -d "${TMPDIR:-/tmp}/quick-zsh-integration.XXXXXXXX")"
trap 'rm -rf -- "$case_dir"' EXIT
export HOME="$case_dir/home"
mkdir -m 700 "$HOME"
unset ZDOTDIR ZSH ZSH_CUSTOM REMOTE REPO BRANCH GH_MIRROR_PREFIX USE_MIRROR INSTALL_FONT OVERWRITE_P10K APPLY_PRESET CHSH_REQUESTED

install() {
  local label="$1"
  shift
  if ! timeout 300 bash "$repo_dir/install.sh" --unattended "$@" > "$case_dir/$label.log" 2>&1; then
    echo "Installer failed during $label (log follows):" >&2
    tail -n 60 "$case_dir/$label.log" >&2
    return 1
  fi
}

install plain
[[ -f "$HOME/.zshrc" && -f "$HOME/.p10k.zsh" ]]
[[ ! -e "$HOME/.local/share/fonts" ]]
[[ -d "$HOME/.oh-my-zsh/custom/themes/powerlevel10k" ]]
for plugin in zsh-autosuggestions zsh-syntax-highlighting zsh-completions; do
  [[ -d "$HOME/.oh-my-zsh/custom/plugins/$plugin" ]]
done
cmp "$repo_dir/.p10k-plain.zsh" "$HOME/.p10k.zsh"
python3 "$repo_dir/tests/prompt-pty.py" plain

cp "$HOME/.zshrc" "$case_dir/original.zshrc"
cp "$HOME/.p10k.zsh" "$case_dir/original.p10k.zsh"
if timeout 30 bash "$repo_dir/install.sh" --unattended > "$case_dir/rejected.log" 2>&1; then
  echo 'Unconsented repeat unexpectedly succeeded' >&2
  exit 1
fi
# Assert the refusal came from the consent gate. Without this, an unrelated
# early failure (dependency precheck, odd target path, network error) would
# also exit non-zero and leave the files untouched, passing vacuously.
grep -q 'requires --apply-preset' "$case_dir/rejected.log" || {
  echo 'Unconsented repeat did not fail at the consent gate:' >&2
  tail -n 20 "$case_dir/rejected.log" >&2
  exit 1
}
cmp "$case_dir/original.zshrc" "$HOME/.zshrc"
cmp "$case_dir/original.p10k.zsh" "$HOME/.p10k.zsh"

install pretty --apply-preset --preset=pretty
cmp "$repo_dir/.p10k.zsh" "$HOME/.p10k.zsh"
[[ ! -e "$HOME/.local/share/fonts" ]]
python3 "$repo_dir/tests/prompt-pty.py" pretty

printf '\n# CI custom appearance retained\n' >> "$HOME/.p10k.zsh"
cp "$HOME/.p10k.zsh" "$case_dir/custom.p10k.zsh"
install keep --apply-preset --preset=plain --keep-p10k
cmp "$case_dir/custom.p10k.zsh" "$HOME/.p10k.zsh"
python3 "$repo_dir/tests/prompt-pty.py" pretty

install fonts --apply-preset --preset=pretty --with-font
for font in 'MesloLGS NF Regular.ttf' 'MesloLGS NF Bold.ttf' 'MesloLGS NF Italic.ttf' 'MesloLGS NF Bold Italic.ttf'; do
  [[ -s "$HOME/.local/share/fonts/$font" ]]
done
install switch-back --apply-preset --preset=plain --overwrite-p10k
cmp "$repo_dir/.p10k-plain.zsh" "$HOME/.p10k.zsh"
python3 "$repo_dir/tests/prompt-pty.py" plain
printf 'Ordinary-user installer/PTY integration passed (SSH identity simulated, not a real SSH session).\n'
