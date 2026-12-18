# Quick-ZSH

Quickly set up a familiar Zsh environment when moving between machines or logging into a new server. By default, Quick-ZSH never elevates privileges, takes over existing configuration, or changes your login shell. Intended for Linux and macOS users with dependencies already installed; macOS and openSUSE installer paths remain unverified in CI.

[![CI](https://github.com/donald-trump86/Quick-ZSH/actions/workflows/ci.yml/badge.svg)](https://github.com/donald-trump86/Quick-ZSH/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Linux%20%7C%20macOS-lightgrey.svg)](https://github.com/donald-trump86/Quick-ZSH)

**English** | [简体中文](README.md)

## Contents

- [Quick start](#quick-start)
- [Interactive setup](#interactive-setup)
- [Migrating from earlier versions](#migrating-from-earlier-versions)
- [Download failures](#download-failures)
- [Options and environment variables](#options-and-environment-variables)
- [Components](#components)
- [Supported systems](#supported-systems)
- [Configuration and backups](#configuration-and-backups)
- [FAQ](#faq)
- [Repository structure and checks](#repository-structure-and-checks)
- [License](#license)

## Quick start

**Before running:** Bash plus preinstalled `zsh`, `git`, and `curl` are required. If any are missing, the installer reports them and exits with administrator installation guidance; it never installs system packages or invokes `sudo`/`doas`. Network access is required for downloads. Upstream component versions are not pinned, so installations on different dates may differ.

**Changes:** After authorization, it downloads or updates user-owned Oh My Zsh, Powerlevel10k, and selected plugin repositories, and writes `~/.zshrc` and (when the theme is enabled) `~/.p10k.zsh`; fonts are optional. Existing configuration needs explicit consent, and previously installed component repositories may be updated. **No automatic** font install, login-shell change, entry into Zsh, takeover of special config paths, or whole-system rollback.

Run these three **separate cases** from a local checkout; do not omit consent for existing configuration:

```bash
# Blank standard HOME: Plain by default; login shell unchanged
bash install.sh --unattended
# Existing configuration: explicitly consent to backup and application
bash install.sh --unattended --apply-preset
# Existing configuration: consent and explicitly choose Pretty; fonts separate
bash install.sh --unattended --apply-preset --preset=pretty
```

Plain uses an ASCII prompt and needs no Nerd Font. Pretty preserves the Rainbow style, but selecting it **does not** install fonts. For SSH, configure the font on the local machine running your terminal; `--with-font` / `INSTALL_FONT=1` only installs on the machine running the script and is independent of preset selection.

Alternatively, run the remote script interactively (existing configuration is listed and consent requested, default no):

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/donald-trump86/Quick-ZSH/main/install.sh)"
```

The installer asks whether to use a mirror for mainland China, then lets you choose Plain, Pretty, or Custom. When configuration backups exist, it first offers installation or restoration. To choose interactively from a local checkout, run:

```bash
bash install.sh
```

If `raw.githubusercontent.com` is unreachable, fetch the installer through the mirror, also without flags:

```bash
bash -c "$(curl -fsSL https://ghfast.top/https://raw.githubusercontent.com/donald-trump86/Quick-ZSH/main/install.sh)"
```

Answer `y` at the mirror prompt to use it for subsequent GitHub downloads. The selection only affects later downloads; it cannot change the URL used to fetch the installer itself.

Run as the ordinary user whose Zsh environment you want to configure. The remote command needs `curl` even before the installer can check all three dependencies; if any are missing, arrange for an administrator to install them first.

## Interactive setup

Choose a download source first. Press Enter to use GitHub directly:

```text
Use a GitHub mirror for downloads in mainland China? [y/N]:
```

The mirror uses the GitHub proxy prefix in `GH_MIRROR_PREFIX`, which defaults to `https://ghfast.top/`. It applies to Oh My Zsh, themes, plugins, remote presets, and fonts. System package repositories are not modified.

Then select a profile:

| Option | Theme and plugins | Fonts |
| --- | --- | --- |
| `1` Plain (default) | Powerlevel10k ASCII + all three plugins | Skip by default; optional independently |
| `2` Pretty | Powerlevel10k Rainbow + all three plugins | Skip by default; optional independently |
| `3` Custom | Choose individually | Choose individually |

Custom setup enables the theme and plugins by default. In custom mode the font is decided **only** by the answer to that question: it is installed when you answer `y`. Both `--with-font` and `INSTALL_FONT` from the environment are overwritten by the custom menu; only the interactive Plain/Pretty choices retain an environment value that was already set. Invalid input prompts again, and closed input cancels installation. If any target configuration exists, the installer first lists targets and possible component updates and asks for permission (default no); refusal exits nonzero before downloads.

Existing options remain available for scripts and CI:

- Explicit `USE_MIRROR=0`, `USE_MIRROR=1`, or `--mirror` skips the download source question.
- Component flags skip the profile menu but still allow interactive mirror selection. `--custom` explicitly opens component selection.
- `--unattended` or no usable terminal skips all setup menus and never automatically enters Zsh. Defaults: direct downloads, Plain, theme and all plugins enabled, fonts skipped. Existing configuration without `--apply-preset` fails nonzero.
- Component environment variables supply initial values; interactive profiles or custom choices override them. Use `--unattended` for automation.

## Migrating from earlier versions

Six default changes to note:

1. System dependencies are no longer installed automatically. Have `zsh`, `git`, and `curl` installed first.
2. The installer no longer changes your login shell or enters Zsh automatically. Run `zsh` afterward; only explicit `--chsh` with an interactive terminal attempts `chsh`, without escalation or editing `/etc/shells`. Unattended requests cannot wait for a password and a failed change is reported with a nonzero exit.
3. Old unattended commands no longer apply to existing configuration without consent. Review the targets and add `--apply-preset`, or explicitly agree at the interactive prompt. `--yes`, `--all`, `--preset`, and `--overwrite-p10k` do not grant consent.
4. Plain replaces the previous decorated default. Choose Pretty via `--preset=pretty` and fonts separately via `--with-font` / `INSTALL_FONT=1`; `--all` selects fonts but does not change Plain to Pretty.
5. `--skip-chsh` / `--no-chsh` remain accepted, but are no longer needed for safe defaults and conflict with `--chsh`.
6. Unknown options now fail rather than silently ignoring typos.

## Download failures

File downloads and repository clones or updates for Oh My Zsh, themes, and plugins are attempted up to 3 times on the current source. If they still fail, interactive setup offers to switch between direct access and the mirror; Enter keeps the current source. Accepting the switch applies it to the current resource and subsequent downloads. Each resource can switch once. Unattended mode retries the configured source without switching or waiting for input.

File downloads use a 10-second connection timeout and a 120-second total timeout per attempt. Git aborts transfers that remain below 1 byte per second for 30 seconds. The installer does not install system packages.

Downloads and clones are staged in temporary locations and moved into place only after success. Failed downloads do not replace existing fonts or presets with partial files. Failed repository updates keep the existing version; failed downloads of new required components stop installation. Git updates retry only fetching remote data; a failed fast-forward merge preserves local changes and reports a warning.

## Options and environment variables

Run these examples from a local checkout:

```bash
# Blank standard HOME: default Plain and plugins; no fonts or login shell change
bash install.sh --unattended

# Existing configuration: explicitly consent to backup and Plain
bash install.sh --unattended --apply-preset

# Existing configuration: explicitly consent and choose Pretty; fonts separate
bash install.sh --unattended --apply-preset --preset=pretty

# All components (including fonts), still Plain; add --apply-preset if configs exist
bash install.sh --unattended --all

# Select plugins and skip Powerlevel10k and fonts
bash install.sh --no-p10k --plugins=autosuggestions,syntax-highlighting --no-font

# Select the mirror explicitly for automation
USE_MIRROR=1 bash install.sh --unattended

# Open individual component selection directly
bash install.sh --custom

# Restore a configuration backup and exit
bash install.sh --restore

# Existing config: consent and retain an existing custom .p10k.zsh (not standard appearance)
bash install.sh --unattended --apply-preset --keep-p10k
```

For remote execution, use `--` between the Bash command string and installer arguments. **The example grants permission to change existing configuration; inspect the script source and changes first:**

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/donald-trump86/Quick-ZSH/main/install.sh)" -- --unattended --apply-preset
```

| Option | Environment variable | Default / behavior |
| --- | --- | --- |
| `-m`, `--mirror` | `USE_MIRROR=0/1` | Ask interactively; direct downloads without a terminal |
| `-a`, `--all` | — | Enable theme, plugins, and fonts; does not change Plain or grant consent |
| `-c`, `--custom` | — | Choose components individually |
| `-u`, `-y`, `--yes`, `--unattended` | `UNATTENDED=1` | Skip menus; does not grant consent or enter Zsh |
| `--preset=plain` / `--preset=pretty` | — | Choose appearance, default Plain; does not grant consent |
| `--apply-preset` | — | Explicitly authorize backup and applying chosen configuration to existing targets; no environment variable can grant this permission |
| `--chsh` | — | Explicitly request a login-shell change for the current user; interactive terminal required |
| `--skip-chsh` / `--no-chsh` | `SKIP_CHSH=1` | Compatibility option; no change by default; conflicts with `--chsh` |
| `--restore` | — | Interactively restore a single configuration backup without installing |
| `--overwrite-p10k` / `--keep-p10k` | `OVERWRITE_P10K=1/0` | After consent, replace / keep existing `.p10k.zsh`; applying chosen preset is default, retaining custom appearance requires explicit keep |
| `--with-p10k` / `--no-p10k` | `ENABLE_P10K=1/0` | Theme enabled by default; disabled uses an OMZ theme |
| `--with-autosuggestions` / `--no-autosuggestions` | `ENABLE_AUTOSUGGESTIONS=1/0` | History suggestions enabled by default |
| `--with-syntax-highlighting` / `--no-syntax-highlighting` | `ENABLE_SYNTAX_HIGHLIGHTING=1/0` | Syntax highlighting enabled by default |
| `--with-completions` / `--no-completions` | `ENABLE_COMPLETIONS=1/0` | Extended completions enabled by default |
| `--plugins=<list>` | — | Comma-separated: `autosuggestions,syntax-highlighting,completions`; also accepts `all` / `none`; an empty list is an error |
| `-f`, `--with-font` / `--no-font` | `INSTALL_FONT=1/0` | Defaults to `0`; independent of preset and only installs on the machine running the script |
| — | `GH_MIRROR_PREFIX` | Proxy prefix; default `https://ghfast.top/` |
| — | `ZSH_CUSTOM` | Custom Oh My Zsh plugins/themes directory; if the existing `~/.zshrc` sets it, export that directory before running the installer |
| — | `NO_COLOR=1` | Disable colored installer output |
| `-h`, `--help` | — | Show all options and aliases |

`--unattended`, `--all`, and `--preset=pretty` do not override the existing-configuration consent gate. `--chsh` never waits for a password unattended or edits the system shell allowlist. Unknown flags fail before installation.

## Components

| Component | Purpose |
| --- | --- |
| [Zsh](https://www.zsh.org/) | Interactive shell; required |
| [Oh My Zsh](https://github.com/ohmyzsh/ohmyzsh) | Theme and plugin framework; required |
| [Powerlevel10k](https://github.com/romkatv/powerlevel10k) | Optional theme with default ASCII Plain and optional Rainbow Pretty presets |
| [zsh-autosuggestions](https://github.com/zsh-users/zsh-autosuggestions) | Suggestions based on command history |
| [zsh-syntax-highlighting](https://github.com/zsh-users/zsh-syntax-highlighting) | Command syntax highlighting |
| [zsh-completions](https://github.com/zsh-users/zsh-completions) | Additional Tab completion definitions |
| [MesloLGS NF](https://github.com/romkatv/powerlevel10k-media) | Terminal font with Nerd Font glyphs |

## Supported systems

| System | Prepare before running |
| --- | --- |
| macOS | Preinstall Bash, Zsh, Git, curl; Homebrew is not required by the installer |
| Ubuntu / Debian / Kali / Linux Mint | Preinstall Bash, Zsh, Git, curl |
| Arch Linux / Manjaro / EndeavourOS | Preinstall Bash, Zsh, Git, curl |
| Fedora / RHEL / CentOS / Rocky / AlmaLinux | Preinstall Bash, Zsh, Git, curl |
| Alpine Linux | Preinstall Bash in addition to Zsh, Git, curl |
| openSUSE / SLES | Preinstall Bash, Zsh, Git, curl |

The installer never invokes a package manager; missing dependencies produce administrator guidance. CI includes Ubuntu, Debian, Arch Linux, Fedora, and Alpine containers; whether new contract checks passed depends on the current CI run. The macOS and openSUSE installer branches are not in the CI matrix and remain unverified.

## Configuration and backups

Only after consent for existing targets does the installer download or update component repositories, prepare configuration, and write targets; repeated runs still require consent. It creates separate `.bak.YYYYMMDD_HHMMSS.XXXXXX` file backups before modifying an existing `~/.zshrc` or replacing `~/.p10k.zsh`. The suffix prevents same-second collisions. The restore list matches `~/.zshrc.bak.*` and `~/.p10k.zsh.bak.*`, so older dot-suffixed backups are still recognized; a suffix-less `.zshrc.bak` is not listed. These file-level backups are **not** whole-system rollback and do not undo repository updates or guarantee atomic replacement across both files. If part of an installation fails, inspect its status and restore affected files individually.

Existing plugin declarations, comments, aliases, and other user configuration are retained. A managed component block before Oh My Zsh initialization merges the built-in `git` and selected plugins into your list and removes duplicates. For example, `docker` and `kubectl` remain enabled if you already have `plugins=(git docker kubectl)`. Disabling autosuggestions only removes `zsh-autosuggestions` from the final loaded list. `--plugins=none` disables the three optional plugins provided by this project while retaining custom plugins. Disabling a component does not delete downloaded directories.

Enabling Powerlevel10k applies the selected Plain or Pretty preset. If `~/.p10k.zsh` already exists, the whole installation first requires explicit consent; once authorized, the selected preset is applied by default and the previous file is backed up. Use `--keep-p10k` (or `OVERWRITE_P10K=0`) to retain the existing file instead: the result is then a custom appearance and is not reported as a standard preset. `--overwrite-p10k` alone does not authorize modifying an existing `~/.zshrc`. If the preset file does not exist, it is created. Targets that are symbolic links (including broken links), directories or other non-regular files, as well as a `ZDOTDIR` that differs from `HOME`, are refused and nothing is installed; `--apply-preset` does not override this. The installer also refuses to start if the existing `~/.zshrc` sets `ZSH_CUSTOM` while that variable is not exported in the environment. Existing user configuration, system startup files, or user code may still change the final appearance, so the actual effect of arbitrary custom code is not guaranteed.

Run `bash install.sh` and choose `Restore a configuration backup` from the action menu shown when backups exist, or run:

```bash
bash install.sh --restore
```

Select a `.zshrc` or `.p10k.zsh` backup, then confirm to restore the corresponding file. Enter or `0` cancels selection. The current file is backed up before restoration, so you can also undo a restore. Each operation restores one file and exits without installing components, downloading resources, or changing the login shell. Restoration requires a terminal and cannot be combined with `--unattended`. Open a new shell afterward.

You can also inspect and restore backups manually:

```bash
ls -la ~/.zshrc.bak.* ~/.p10k.zsh.bak.*
# Replace the filename below with an actual backup filename
cp ~/.zshrc.bak.YYYYMMDD_HHMMSS.XXXXXX ~/.zshrc
```

## FAQ

**Missing icons or square glyphs?**

After installing MesloLGS NF, select `MesloLGS NF` in your terminal settings. For SSH sessions, install the font on the local computer running the terminal.

**How can I change the Powerlevel10k style?**

Run `p10k configure` inside Zsh, or edit `~/.p10k.zsh`.

**Can I install without administrator privileges?**

If `zsh`, `git`, and `curl` are already available, run it as your own user; the installer never uses `sudo` or `doas` and does not change your login shell. Ask an administrator to install any missing system dependencies first.

**Why did the installer not switch to Zsh?**

No mode ever switches the login shell automatically; start Zsh by running `zsh`. Only an explicit `--chsh` requests changing your login shell, and it is attempted only with an interactive terminal, only when the target Zsh is listed in `/etc/shells`, and only when system account policy allows it, without elevation. Otherwise the failure is reported and the installed environment and the login-shell result are shown separately. You can also run `chsh -s "$(command -v zsh)"` yourself and log in again.

## Repository structure and checks

```text
install.sh                Installer, interactive selection, downloads, and configuration
.p10k.zsh                 Powerlevel10k Pretty preset
.p10k-plain.zsh           Powerlevel10k Plain preset (default, no special font)
tests/installer-contracts.sh  Argument, consent, configuration, and appearance contracts
tests/installer-integration.sh  Ordinary-user, real-installation checks (Linux CI only)
tests/prompt-pty.py       Real interactive Zsh prompt checks (PTY)
README.md / README_EN.md  Chinese and English documentation
.github/workflows/ci.yml  ShellCheck and Linux container installation checks
.editorconfig             Editor formatting conventions
LICENSE                   MIT license
```

Local static checks:

```bash
bash -n install.sh
bash -n tests/installer-contracts.sh
bash tests/installer-contracts.sh all
zsh -n .p10k.zsh
zsh -n .p10k-plain.zsh
shellcheck --severity=warning install.sh tests/installer-contracts.sh tests/installer-integration.sh
```

The contract suite also supports the Bash 3.2 bundled with macOS; run `PATH=/bin:/usr/bin bash tests/installer-contracts.sh all` to verify.

`tests/installer-integration.sh` requires an ordinary user and a usable PTY, so it runs only in
the Linux CI; it and this repository's CI results count as verified only after actual execution.

## License

[MIT](LICENSE).
