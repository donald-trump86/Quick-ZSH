#!/usr/bin/env python3
"""Exercise real interactive Zsh and rendered prompts in an isolated HOME.

SSH_CONNECTION exercises the prompt's SSH branch; it is not a real SSH test.
"""

import os
import pty
import pwd
import re
import select
import shlex
import signal
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ESCAPE = re.compile(r"\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07]*(?:\x07|\x1b\\)|\([A-Za-z0-9])")
MISSING = re.compile(r"no such file|not found|command not found|permission denied", re.I)


def visible(data):
    text = ESCAPE.sub("", data.decode("utf-8", "replace"))
    return text.replace("\r", "\n").replace("\x08", "")


class Shell:
    def __init__(self, ssh=False):
        self.ssh = ssh
        self.counter = 0
        self.output = ""
        self.prompt = ""
        self.pid = None
        self.fd = None

    def __enter__(self):
        pid, fd = pty.fork()
        if pid == 0:
            env = os.environ.copy()
            env.update(TERM="xterm-256color", LANG="C.UTF-8", LC_ALL="C.UTF-8", P10K_DISABLE_GITSTATUS="")
            env.pop("ZDOTDIR", None)
            if self.ssh:
                env["SSH_CONNECTION"] = "192.0.2.1 50000 192.0.2.2 22"
            else:
                env.pop("SSH_CONNECTION", None)
                env.pop("SSH_CLIENT", None)
                env.pop("SSH_TTY", None)
            os.execvpe("zsh", ["zsh", "-i"], env)
        self.pid, self.fd = pid, fd
        try:
            self.run(":", timeout=35)  # include cold Oh My Zsh/P10k startup
        except BaseException:
            self.__exit__(*sys.exc_info())
            raise
        return self

    def __exit__(self, *_):
        if self.fd is not None:
            try:
                os.write(self.fd, b"exit\n")
            except OSError:
                pass
            os.close(self.fd)
            self.fd = None
        if self.pid is not None:
            try:
                os.killpg(self.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            deadline = time.monotonic() + 2
            while time.monotonic() < deadline:
                try:
                    if os.waitpid(self.pid, os.WNOHANG)[0]:
                        break
                except ChildProcessError:
                    break
                time.sleep(0.05)
            else:
                try:
                    os.killpg(self.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                try:
                    os.waitpid(self.pid, 0)
                except ChildProcessError:
                    pass
            self.pid = None

    def collect(self, found=None, marker=None, timeout=20):
        deadline = time.monotonic() + timeout
        quiet_since = None
        chunks = bytearray()
        while time.monotonic() < deadline:
            readable, _, _ = select.select([self.fd], [], [], min(0.25, max(0, deadline - time.monotonic())))
            if readable:
                try:
                    chunk = os.read(self.fd, 65536)
                except OSError as exc:
                    raise AssertionError(f"zsh PTY closed prematurely: {visible(chunks)[-1000:]}") from exc
                if not chunk:
                    raise AssertionError(f"zsh exited prematurely: {visible(chunks)[-1000:]}")
                chunks.extend(chunk)
                if len(chunks) > 262144:
                    raise AssertionError("zsh output exceeded 256 KiB")
                quiet_since = None
            text = visible(chunks)
            if found is not None:
                ok = found(text)
            elif marker is None:
                ok = True
            else:
                ok = any(line.strip() == marker for line in text.splitlines())
            if ok:
                if quiet_since is None:
                    quiet_since = time.monotonic()
                if time.monotonic() - quiet_since >= 0.7:
                    if MISSING.search(text):
                        raise AssertionError(f"zsh startup/command error: {text[-1500:]}")
                    return text
        raise AssertionError(f"zsh prompt timed out: {visible(chunks)[-1500:]}")

    def run(self, command, timeout=20):
        self.counter += 1
        marker = f"__QZ_END_{self.counter}__"
        os.write(self.fd, (command + "; print -r -- '" + marker + "'\n").encode())
        # Split on the *printed* marker line only. The terminal echoes the typed
        # command, which contains the same marker, so a naive split would keep
        # the echo and the emptiness check below could never fire.
        printed = re.compile(rf"(?m)^{re.escape(marker)}\s*$")
        text = self.collect(lambda body: printed.search(body) is not None, timeout)
        # The terminal echoes the typed command, and the command's own output
        # lands before the printed marker while the redrawn prompt lands after.
        # Keep both: probes assert on stdout, rendering asserts on the prompt.
        self.output = printed.split(text)[0]
        self.prompt = printed.split(text)[-1]
        if not self.prompt.strip():
            raise AssertionError(f"Empty rendered prompt after {command}")
        return self.output + self.prompt

    def fail(self):
        # A distinctive status code: the temp paths in this test contain random
        # digits, so a one-digit status would match them by chance.
        os.write(self.fd, b"(exit 4242)\n")
        return self.collect(lambda text: True, timeout=12)

    def wait_until(self, expression, timeout, description):
        """Poll a Zsh expression until true. Bounded, and loud on timeout."""
        try:
            self.run(f"while ! {expression}; do sleep 1; done", timeout=timeout)
        except AssertionError as exc:
            raise AssertionError(
                f"Timed out after {timeout}s waiting for {description}: {exc}"
            ) from exc


def git(*args, cwd):
    subprocess.run(["git", *args], cwd=cwd, check=True, stdout=subprocess.DEVNULL,
                   stderr=subprocess.PIPE, timeout=15)


def assert_ascii(prompt, label):
    if not prompt.isascii():
        raise AssertionError(f"Non-ASCII generated marker in Plain {label}: {prompt!r}")


def main(mode):
    if mode not in ("plain", "pretty"):
        raise ValueError("Usage: prompt-pty.py plain|pretty")
    home = Path(os.environ["HOME"])
    if not (home / ".zshrc").is_file() or not (home / ".p10k.zsh").is_file():
        raise AssertionError("Requires installer-created configuration in an isolated HOME")
    with tempfile.TemporaryDirectory(prefix="quick-zsh-pty-", dir=home) as directory:
        base = Path(directory)
        ordinary = base / "ordinary"
        ordinary.mkdir()
        repository = base / "clean-repo"
        repository.mkdir()
        git("init", "-q", "-b", "plainbranch", cwd=repository)
        git("config", "user.email", "ci@example.invalid", cwd=repository)
        git("config", "user.name", "CI", cwd=repository)
        (repository / "tracked.txt").write_text("original\n")
        git("add", "tracked.txt", cwd=repository)
        git("commit", "-qm", "fixture", cwd=repository)
        unicode_dir = base / "项目-目录"
        unicode_dir.mkdir()
        git("init", "-q", "-b", "分支-ß", cwd=unicode_dir)
        git("config", "user.email", "ci@example.invalid", cwd=unicode_dir)
        git("config", "user.name", "CI", cwd=unicode_dir)
        (unicode_dir / "tracked.txt").write_text("original\n")
        git("add", "tracked.txt", cwd=unicode_dir)
        git("commit", "-qm", "fixture", cwd=unicode_dir)

        with Shell() as shell:
            # `_comps` is an array populated by compinit, not a function; the
            # meaningful check is that the completion system is initialised and
            # that zsh-completions' fpath entry from .zshrc is present.
            loaded = shell.run(
                'print -r -- "__QZ_LOAD__:${+functions[p10k]}:${+widgets[autosuggest-accept]}'
                ':${+functions[_zsh_highlight]}:${+functions[compdef]}:${+_comps}'
                ':$(( ${fpath[(Ie)${ZSH_CUSTOM:-$ZSH/custom}/plugins/zsh-completions/src]} > 0 ))"'
            )
            if "__QZ_LOAD__:1:1:1:1:1:1" not in loaded:
                raise AssertionError(f"Theme/plugins/ZLE/completion not loaded: {loaded!r}")
            # P10k renders the vcs segment from its gitstatus daemon, which
            # installs a precompiled binary on the very first prompt. Wait for
            # the daemon to be live before asserting on branch text, otherwise
            # a slow first download looks like a missing vcs segment.
            shell.wait_until(
                "(( $+GITSTATUS_DAEMON_PID_POWERLEVEL9K ))",
                timeout=240,
                description="P10k gitstatus daemon to start",
            )
            ordinary_prompt = shell.run("cd -- " + shlex.quote(str(ordinary)))
            if "ordinary" not in ordinary_prompt:
                raise AssertionError(f"Directory not rendered: {ordinary_prompt!r}")
            clean = shell.run("cd -- " + shlex.quote(str(repository)))
            for _ in range(12):
                if "plainbranch" in clean:
                    break
                clean = shell.run(":")  # P10k gitstatus may finish asynchronously
            if "plainbranch" not in clean:
                raise AssertionError(f"Clean Git branch not rendered: {clean!r}")
            (repository / "tracked.txt").write_text("changed\n")
            dirty = shell.run(":")
            for _ in range(12):
                if "plainbranch" in dirty and dirty != clean and re.search(r"[!*+?]", dirty):
                    break
                dirty = shell.run(":")
            if "plainbranch" not in dirty or dirty == clean or not re.search(r"[!*+?]", dirty):
                raise AssertionError(f"Dirty Git status not rendered: clean={clean!r}, dirty={dirty!r}")
            error = shell.fail()
            if not re.search(r"(?<!\d)4242(?!\d)", error):
                raise AssertionError(f"Failed command status absent from rendered prompt: {error!r}")
            unicode_prompt = shell.run("cd -- " + shlex.quote(str(unicode_dir)))
            for _ in range(12):
                if "项目-目录" in unicode_prompt and "分支-ß" in unicode_prompt:
                    break
                unicode_prompt = shell.run(":")
            if "项目-目录" not in unicode_prompt or "分支-ß" not in unicode_prompt:
                raise AssertionError(f"Unicode path/branch not preserved: {unicode_prompt!r}")
            if mode == "plain":
                for label, prompt in (("directory", ordinary_prompt), ("clean Git", clean),
                                      ("dirty Git", dirty), ("failed status", error)):
                    assert_ascii(prompt, label)

        with Shell(ssh=True) as shell:
            identity = shell.run("cd -- " + shlex.quote(str(ordinary)))
            user = pwd.getpwuid(os.getuid()).pw_name
            host = socket.gethostname().split(".")[0]
            if user not in identity or "@" not in identity or host not in identity:
                raise AssertionError(f"Simulated SSH identity absent: {identity!r}")
            if mode == "plain":
                assert_ascii(identity, "simulated SSH identity")
    print(f"{mode} real-Zsh PTY prompts passed (SSH_CONNECTION simulated; real SSH unverified)")


if __name__ == "__main__":
    try:
        main(sys.argv[1] if len(sys.argv) == 2 else "")
    except (AssertionError, OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired, ValueError) as exc:
        sys.exit(f"PTY integration failed: {exc}")
