# Quick-ZSH

面向经常换机或登录新服务器的开发者：快速配置熟悉的 Zsh 环境，默认不擅自提权、不接管已有配置、不切换登录 Shell。适用于已备好依赖的 Linux 或 macOS 用户环境；macOS 与 openSUSE 的安装流程尚未经 CI 验证。

[![CI](https://github.com/donald-trump86/Quick-ZSH/actions/workflows/ci.yml/badge.svg)](https://github.com/donald-trump86/Quick-ZSH/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Linux%20%7C%20macOS-lightgrey.svg)](https://github.com/donald-trump86/Quick-ZSH)

[English](README_EN.md) | **简体中文**

## 目录

- [快速开始](#快速开始)
- [交互式安装](#交互式安装)
- [从旧版本迁移](#从旧版本迁移)
- [下载失败处理](#下载失败处理)
- [参数与环境变量](#参数与环境变量)
- [组件](#组件)
- [支持的系统](#支持的系统)
- [配置与备份](#配置与备份)
- [常见问题](#常见问题)
- [仓库结构与检查](#仓库结构与检查)
- [许可证](#许可证)

## 快速开始

**前提**：运行脚本需要 Bash，且 `zsh`、`git`、`curl` 必须已安装；缺少时只列出缺项及管理员安装建议，然后退出。脚本不会调用 `sudo`／`doas`，不会安装系统包。网络下载需要能访问相应仓库，不锁定上游组件版本：不同日期安装的版本与行为可能不同。

**会做什么**：经许可下载或更新用户目录中的 Oh My Zsh、Powerlevel10k 与所选插件，并在 `~/.zshrc`、启用主题时的 `~/.p10k.zsh` 写入配置；可选安装本机字体。已有目标配置必须明确授权；授权后组件仓库也可能更新。**不会做什么**：默认不装字体、不更换登录 Shell、不自动进入 Zsh、不接管特殊路径，也不提供整机回滚。

从本地仓库使用以下三个**不同场景**的命令（已有配置的授权不能省略）：

```bash
# 空白标准 HOME：默认 Plain，不自动切换 Shell
bash install.sh --unattended
# 已有配置：明确同意备份并应用
bash install.sh --unattended --apply-preset
# 已有配置：明确同意应用并选择 Pretty；字体另选
bash install.sh --unattended --apply-preset --preset=pretty
```

Plain 使用 ASCII 提示符，不需要 Nerd Font 等特殊字体；Pretty 保留 Rainbow 外观，但选择 Pretty **不会**安装字体。SSH 客户端要显示 Pretty 图标，需在运行终端的本地电脑设置字体；`--with-font` / `INSTALL_FONT=1` 仅在运行脚本的机器安装字体，独立于预设。

也可在终端交互运行远程脚本（遇到已有配置会先列出目标，询问是否应用，默认否）：

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/donald-trump86/Quick-ZSH/main/install.sh)"
```

脚本会询问是否使用国内镜像，再让你选择 Plain、Pretty 或自定义；检测到配置备份时，会先提供安装或恢复入口。已有本地仓库且希望交互选择时，运行：

```bash
bash install.sh
```

如果无法访问 `raw.githubusercontent.com`，可以通过镜像获取脚本，同样无需添加参数：

```bash
bash -c "$(curl -fsSL https://ghfast.top/https://raw.githubusercontent.com/donald-trump86/Quick-ZSH/main/install.sh)"
```

下载脚本后，在提示中输入 `y`，后续 GitHub 下载也会使用镜像。运行中的选择只能影响后续下载，无法改变获取安装脚本时使用的地址。

请以需要配置 Zsh 的普通用户运行。远程命令还需要事先安装 `curl` 才能下载脚本；安装器随后预检全部三个依赖，缺少任何一项都不会开始安装。

## 交互式安装

首先选择下载源，回车默认直连 GitHub：

```text
Use a GitHub mirror for downloads in mainland China? [y/N]:
```

镜像使用 `GH_MIRROR_PREFIX` 指定的 GitHub 代理前缀，默认是 `https://ghfast.top/`，用于 Oh My Zsh、主题、插件、远程预设和字体的下载。系统包管理器的软件源不会被修改。

随后选择安装方案：

| 选项 | 主题与插件 | 字体 |
| --- | --- | --- |
| `1` Plain（默认） | Powerlevel10k ASCII + 全部三个插件 | 默认跳过；可独立选择 |
| `2` Pretty | Powerlevel10k Rainbow + 全部三个插件 | 默认跳过；可独立选择 |
| `3` Custom | 逐项选择 | 逐项选择 |

自定义模式中，主题和插件默认启用。字体在自定义模式中**只由该问题的回答决定**：回答 `y` 才安装。`--with-font` 与环境中的 `INSTALL_FONT` 都会在自定义菜单中被覆盖；只有交互菜单的 Plain／Pretty 选项会保留已设置的环境值。输入无效选项会重新提问，输入中断会终止安装。若已有任一目标配置，继续前会列出目标及可能更新的组件，询问是否应用；回车默认拒绝，拒绝时不下载且退出非零。

已有的参数仍可用于脚本和 CI：

- 显式设置 `USE_MIRROR=0`、`USE_MIRROR=1` 或 `--mirror` 时，不再询问下载源。
- 指定组件参数时跳过安装方案菜单，但仍可交互选择镜像；`--custom` 可强制进入组件选择。
- `--unattended` 或没有可用终端时跳过所有安装菜单，也不会自动进入 Zsh。未指定选项时默认直连、Plain、启用主题和全部插件、跳过字体；已有配置但未传 `--apply-preset` 时非零退出。
- 组件环境变量提供初始值；交互式方案或自定义选择会覆盖这些值。自动化场景请使用 `--unattended`。

## 从旧版本迁移

升级时注意六项默认变化：

1. 不再自动安装系统依赖：先由用户或管理员安装 `zsh`、`git`、`curl`。
2. 不再默认更换登录 Shell 或自动进入 Zsh：安装后自行运行 `zsh`；仅显式传 `--chsh` 且有交互终端时才尝试调用 `chsh`，不提权、不修改 `/etc/shells`。无人值守请求不能等待密码，切换失败会报告且返回非零。
3. 已有配置时，旧的无人值守命令不再自动应用：审阅修改范围后增加 `--apply-preset`，或在交互提示中明确同意；`--yes`、`--all`、`--preset`、`--overwrite-p10k` 均不是配置授权。
4. 默认外观由美化路线改为 Plain；Pretty 使用 `--preset=pretty`，字体另用 `--with-font` / `INSTALL_FONT=1` 主动选择。`--all` 选中字体但不切换到 Pretty。
5. `--skip-chsh` / `--no-chsh` 保留兼容，但安全默认无需再加；不得与 `--chsh` 同时使用。
6. 未知参数现在会报错退出，不再忽略拼写错误。

## 下载失败处理

文件下载、Oh My Zsh、主题和插件的克隆或更新，会在当前下载源上最多尝试 3 次。仍然失败时，交互模式会询问是否切换直连 / 镜像；回车默认不切换。同意后，新下载源会用于当前资源及后续下载，每个资源最多切源一次。无人值守模式按指定源重试，不会自动切源或等待输入。

文件下载设置 10 秒连接超时和 120 秒单次总超时；Git 在传输速度持续 30 秒低于每秒 1 字节时终止尝试。安装器不安装系统包。

下载和克隆先写入临时位置，成功后再放到目标路径。失败不会用半成品覆盖现有字体或预设；已有仓库更新失败时保留当前版本，新增必需组件下载失败时终止安装。Git 更新只重试获取远程数据，本地无法快进合并时会保留本地修改并提示。

## 参数与环境变量

在本地仓库中运行以下示例：

```bash
# 空白标准 HOME：默认 Plain 和全部插件，不装字体、不更换登录 Shell
bash install.sh --unattended

# 已有配置：明确授权备份并应用 Plain
bash install.sh --unattended --apply-preset

# 已有配置：明确授权并选择 Pretty；字体仍需另选
bash install.sh --unattended --apply-preset --preset=pretty

# 显式安装全部组件（包含字体，但外观仍是 Plain；已有配置还需 --apply-preset）
bash install.sh --unattended --all

# 仅安装指定插件，跳过 Powerlevel10k 和字体
bash install.sh --no-p10k --plugins=autosuggestions,syntax-highlighting --no-font

# 显式选择镜像，适合自动化环境
USE_MIRROR=1 bash install.sh --unattended

# 直接进入组件自选
bash install.sh --custom

# 直接进入备份恢复，完成后退出
bash install.sh --restore

# 已有配置：授权后保留旧的自定义 .p10k.zsh（不保证标准外观）
bash install.sh --unattended --apply-preset --keep-p10k
```

远程执行时，使用 `--` 分隔 Bash 的命令字符串和安装器参数；**下例明确授权修改已有配置，请先检查脚本来源与修改范围**：

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/donald-trump86/Quick-ZSH/main/install.sh)" -- --unattended --apply-preset
```

| 参数 | 环境变量 | 默认行为 / 说明 |
| --- | --- | --- |
| `-m`, `--mirror` | `USE_MIRROR=0/1` | 交互询问；无终端时默认直连 |
| `-a`, `--all` | — | 启用主题、全部插件和字体；不更改 Plain 预设、不授权覆盖 |
| `-c`, `--custom` | — | 逐项选择组件 |
| `-u`, `-y`, `--yes`, `--unattended` | `UNATTENDED=1` | 跳过菜单；不授权覆盖，也不自动进入 Zsh |
| `--preset=plain` / `--preset=pretty` | — | 选择外观；默认 Plain；不授权覆盖 |
| `--apply-preset` | — | 明确授权备份并应用所选配置，包括已有目标；旧环境变量不能替代授权 |
| `--chsh` | — | 仅主动请求时在交互终端尝试切换当前用户登录 Shell |
| `--skip-chsh` / `--no-chsh` | `SKIP_CHSH=1` | 兼容参数；默认本就不切换；与 `--chsh` 冲突 |
| `--restore` | — | 交互式选择并恢复单个配置文件备份，不执行安装 |
| `--overwrite-p10k` / `--keep-p10k` | `OVERWRITE_P10K=1/0` | 授权后替换 / 保留现有 `.p10k.zsh`；默认应用预设，保留自定义外观需显式 `--keep-p10k` 或 `OVERWRITE_P10K=0` |
| `--with-p10k` / `--no-p10k` | `ENABLE_P10K=1/0` | 默认启用 Powerlevel10k；关闭则使用 OMZ 主题 |
| `--with-autosuggestions` / `--no-autosuggestions` | `ENABLE_AUTOSUGGESTIONS=1/0` | 默认启用历史建议 |
| `--with-syntax-highlighting` / `--no-syntax-highlighting` | `ENABLE_SYNTAX_HIGHLIGHTING=1/0` | 默认启用语法高亮 |
| `--with-completions` / `--no-completions` | `ENABLE_COMPLETIONS=1/0` | 默认启用扩展补全 |
| `--plugins=<list>` | — | 逗号分隔：`autosuggestions,syntax-highlighting,completions`，也支持 `all` / `none`；空列表会报错 |
| `-f`, `--with-font` / `--no-font` | `INSTALL_FONT=1/0` | 默认 `0`；独立于 Plain / Pretty；只安装到运行脚本的机器 |
| — | `GH_MIRROR_PREFIX` | 代理前缀，默认 `https://ghfast.top/` |
| — | `ZSH_CUSTOM` | 自定义 Oh My Zsh 的 plugins/themes 安装目录；若现有 `~/.zshrc` 自行设置它，需先在环境里导出该目录再运行安装器 |
| — | `NO_COLOR=1` | 关闭安装器的彩色输出 |
| `-h`, `--help` | — | 查看完整选项及别名 |

`--unattended`、`--all` 和 `--preset=pretty` 都不能绕过已有配置授权；`--chsh` 无人值守时不能等待密码或强行修改系统允许列表。未知参数会在安装前报错。

## 组件

| 组件 | 用途 |
| --- | --- |
| [Zsh](https://www.zsh.org/) | 交互式 Shell，必装 |
| [Oh My Zsh](https://github.com/ohmyzsh/ohmyzsh) | 主题与插件框架，必装 |
| [Powerlevel10k](https://github.com/romkatv/powerlevel10k) | 可选主题，默认 ASCII Plain，另有 Rainbow Pretty 预设 |
| [zsh-autosuggestions](https://github.com/zsh-users/zsh-autosuggestions) | 根据历史命令提供输入建议 |
| [zsh-syntax-highlighting](https://github.com/zsh-users/zsh-syntax-highlighting) | 命令语法高亮 |
| [zsh-completions](https://github.com/zsh-users/zsh-completions) | 扩展 Tab 补全定义 |
| [MesloLGS NF](https://github.com/romkatv/powerlevel10k-media) | 终端字体，包含 Nerd Font 字形 |

## 支持的系统

| 系统 | 运行前准备 |
| --- | --- |
| macOS | 预装 Bash、Zsh、Git、curl；不要求 Homebrew |
| Ubuntu / Debian / Kali / Linux Mint | 预装 Bash、Zsh、Git、curl |
| Arch Linux / Manjaro / EndeavourOS | 预装 Bash、Zsh、Git、curl |
| Fedora / RHEL / CentOS / Rocky / AlmaLinux | 预装 Bash、Zsh、Git、curl |
| Alpine Linux | 运行前还须预装 Bash，并准备 Zsh、Git、curl |
| openSUSE / SLES | 预装 Bash、Zsh、Git、curl |

安装器不调用包管理器；缺少依赖时只提供由管理员执行的安装建议。CI 包含 Ubuntu、Debian、Arch Linux、Fedora、Alpine 容器；具体新契约是否已验证取决于当前 CI 运行结果。macOS 和 openSUSE 安装分支不在当前 CI 矩阵，尚未验证，不应视为已通过。

## 配置与备份

仅在通过已有配置授权后，脚本才会下载或更新组件仓库、生成候选配置并写入目标；每次重复运行仍须授权。修改现有 `~/.zshrc` 或替换 `~/.p10k.zsh` 前会分别创建 `.bak.YYYYMMDD_HHMMSS.XXXXXX` 文件级备份；随机后缀避免同一秒内覆盖。恢复列表按 `~/.zshrc.bak.*` 与 `~/.p10k.zsh.bak.*` 匹配，因此带点后缀的旧备份也能识别；不带后缀的 `.zshrc.bak` 不会被列出。备份与恢复**不是**整机回滚，也不能撤销组件仓库更新或保证两个配置文件同时原子替换；部分失败时按输出逐项检查并恢复。

原有的插件声明、注释、别名和其他用户配置会保留。脚本在 Oh My Zsh 初始化前插入自己的组件区块，将内置 `git` 和本次选中的插件合并到原列表并去重。例如，已有 `plugins=(git docker kubectl)` 时，`docker` 和 `kubectl` 会保留；禁用自动建议时，仅从最终加载列表中移除 `zsh-autosuggestions`。`--plugins=none` 只禁用本项目提供的三个可选插件，不清空用户自定义插件。禁用组件不会删除已下载目录。

启用 Powerlevel10k 时默认应用所选 Plain / Pretty 预设。已有 `~/.p10k.zsh` 时，先要求整个安装的明确授权；授权后默认备份并应用所选预设。使用 `--keep-p10k` 或显式 `OVERWRITE_P10K=0` 会保留已有文件，结果属于自定义外观，不能宣称已应用标准预设。`--overwrite-p10k` 自身并不授权修改已有 `.zshrc`；若预设文件不存在则会创建。检测到目标为符号链接（含失效链接）、目录或其他非普通文件，以及 `ZDOTDIR` 与 `HOME` 不同时，安装器会拒绝接管且不会开始安装；即使提供 `--apply-preset` 也不绕过。若现有 `.zshrc` 设置 `ZSH_CUSTOM` 而环境里没有导出该变量，安装器也会在开始前拒绝继续。现有用户配置、系统级启动文件仍可能覆盖最终外观，不保证任意自定义代码的实际效果。

运行 `bash install.sh`，在检测到备份后的操作菜单中选择 `Restore a configuration backup`，或直接执行：

```bash
bash install.sh --restore
```

选择列表中的 `.zshrc` 或 `.p10k.zsh` 备份，确认后恢复对应文件；回车或选择 `0` 可取消。恢复前会再备份当前文件，因此也能撤回这次恢复。恢复操作一次处理一个文件，不安装组件、不下载资源、不修改默认 Shell；需要可用终端，不能与 `--unattended` 一起使用。恢复后请打开新的 Shell。

也可以手动查看和恢复：

```bash
ls -la ~/.zshrc.bak.* ~/.p10k.zsh.bak.*
# 将下面的文件名替换为实际备份文件名
cp ~/.zshrc.bak.YYYYMMDD_HHMMSS.XXXXXX ~/.zshrc
```

## 常见问题

**字体显示为方块或缺少图标？**

安装 MesloLGS NF 后，还需要在终端软件中将字体设为 `MesloLGS NF`。通过 SSH 使用远程服务器时，字体需要安装在运行终端的本地电脑上。

**如何调整 Powerlevel10k 样式？**

进入 Zsh 后运行 `p10k configure`，或编辑 `~/.p10k.zsh`。

**没有管理员权限可以使用吗？**

可以。预装 Bash、`zsh`、`git`、`curl` 后以当前用户运行即可；安装器不使用 `sudo` 或 `doas`，不自动更换登录 Shell。缺失系统依赖时请管理员先安装。

**安装后没有切换到 Zsh？**

所有模式都不会自动进入 Zsh；可在终端运行 `zsh`。只有显式传 `--chsh` 才请求更换当前用户的登录 Shell，且仅在有交互终端、目标 Zsh 已列入 `/etc/shells` 且系统账户政策允许时尝试，不提权；否则报告失败，安装过的环境与登录 Shell 结果分别显示。也可自行运行 `chsh -s "$(command -v zsh)"`，并重新登录。

## 仓库结构与检查

```text
install.sh                安装入口、交互选择、下载与配置逻辑
.p10k.zsh                 Powerlevel10k Pretty 预设
.p10k-plain.zsh           Powerlevel10k Plain 预设（默认，无需特殊字体）
tests/installer-contracts.sh  参数、授权、配置与外观契约测试
tests/installer-integration.sh  普通用户、真实安装集成检查（仅 Linux CI）
tests/prompt-pty.py       真实交互式 Zsh 提示符检查（PTY）
README.md / README_EN.md  中英文使用说明
.github/workflows/ci.yml  ShellCheck 与 Linux 容器安装检查
.editorconfig             编辑器格式约定
LICENSE                   MIT 许可证
```

本地静态检查：

```bash
bash -n install.sh
bash -n tests/installer-contracts.sh
bash tests/installer-contracts.sh all
zsh -n .p10k.zsh
zsh -n .p10k-plain.zsh
shellcheck --severity=warning install.sh tests/installer-contracts.sh tests/installer-integration.sh
```

契约测试同时兼容 macOS 自带的 Bash 3.2，可用 `PATH=/bin:/usr/bin bash tests/installer-contracts.sh all` 验证。

`tests/installer-integration.sh` 需要普通用户与可用 PTY，只能在 Linux CI 中运行；
它与本仓库的 CI 结果都需实际执行后才能视为通过。

## 许可证

[MIT](LICENSE)。
