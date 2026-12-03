#!/usr/bin/env python3
"""Measure one ordinary launch on a disposable benchmark host."""
import argparse
import errno
import hashlib
import json
import os
from pathlib import Path
import pty
import secrets
import select
import shlex
import subprocess
import sys
import tempfile
import time

VM = ["nixarchy", "vm"]


def has_response(transcript, expected):
    return expected in transcript.replace(b"\r", b"").split(b"\n")[:-1]


def probe_command(template, challenge):
    prefix = 'test "$(id -un)" = dev'
    if template == "hyprland":
        prefix += (
            ' && export XDG_RUNTIME_DIR=/run/user/$(id -u)'
            ' && set -- "$XDG_RUNTIME_DIR"/wayland-[0-9]'
            ' && test -S "$1" && export WAYLAND_DISPLAY="${1##*/}"'
            ' && frame=$(mktemp) && grim -o Virtual-1 -t ppm "$frame" 2>/dev/null'
            ' && awk \'NR == 1 { valid = $0 == "P6" }'
            ' NR == 2 { size = $1 > 0 && $2 > 0 } END { exit !(valid && size) }\' "$frame"'
            ' && rm -f "$frame"'
        )
    return f"{prefix} && printf %s {shlex.quote(challenge)} | sha256sum | cut -d ' ' -f 1\n"


def measure(args, vm, timing, transcript_path):
    challenge = secrets.token_hex(16)
    expected = hashlib.sha256(challenge.encode()).hexdigest().encode()
    command = probe_command(args.template, challenge).encode()
    parent, guest = pty.openpty()
    env = dict(os.environ, NIXARCHY_VM_TIMING_FILE=str(timing))
    started = time.monotonic_ns()
    runner = subprocess.Popen(
        [*VM, "run", vm], stdin=guest, stdout=guest, stderr=guest, env=env
    )
    os.close(guest)
    received = b""
    measurement = None
    next_probe = time.monotonic()
    deadline = next_probe + args.timeout
    try:
        with transcript_path.open("wb") as log:
            while time.monotonic() < deadline:
                if runner.poll() is not None:
                    raise RuntimeError(f"runner exited early with {runner.returncode}")
                now = time.monotonic()
                if now >= next_probe:
                    os.write(parent, command)
                    next_probe = now + args.poll
                readable, _, _ = select.select([parent], [], [], max(0, next_probe - now))
                if readable:
                    try:
                        chunk = os.read(parent, 65536)
                    except OSError as error:
                        if error.errno == errno.EIO:
                            raise RuntimeError("guest console closed") from error
                        raise
                    log.write(chunk)
                    received += chunk
                    if has_response(received, expected):
                        if measurement is not None:
                            return measurement
                        ready = time.monotonic_ns()
                        before, after, route = timing.read_text().split()
                        before, after = int(before), int(after)
                        expected_route = "registered" if args.arm == "on" else "build"
                        if route != expected_route or not started <= before <= after <= ready:
                            raise RuntimeError("unexpected runner path or invalid timing")
                        state = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state"))
                        resolved = (state / "nixarchy/microvm" / vm / "current").resolve(strict=True)
                        measurement = {"lookup_ns": after - before, "ready_ns": ready - started,
                                       "runner": str(resolved), "route": route}
                        # Keep the logind shutdown precondition outside the timing interval.
                        challenge = secrets.token_hex(16)
                        expected = hashlib.sha256(challenge.encode()).hexdigest().encode()
                        command = (
                            'sudo journalctl -b -u systemd-logind --no-pager -q -o cat'
                            ' -g "Watching system buttons on .*[(]Power Button[)]"'
                            ' | grep -F "Power Button" >/dev/null && '
                            + probe_command("shell", challenge)
                        ).encode()
                        deadline = time.monotonic() + 180
            phase = "guest readiness" if measurement is None else "guest power button"
            raise RuntimeError(f"{phase} probe timed out")
    finally:
        primary_error = sys.exception()
        try:
            stop = subprocess.run([*VM, "stop", vm], capture_output=True, text=True, timeout=180)
            if stop.returncode != 0:
                raise RuntimeError(f"stop failed for {vm}: {stop.stderr.strip()}")
            runner.wait(timeout=10)
        except (OSError, RuntimeError, subprocess.SubprocessError) as cleanup_error:
            if primary_error is None:
                raise
            primary_error.add_note(f"cleanup: {cleanup_error}")
        finally:
            os.close(parent)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    sample = commands.add_parser("sample")
    sample.add_argument("--template", required=True, choices=["shell", "hyprland"])
    sample.add_argument("--arm", required=True, choices=["off", "on"])
    sample.add_argument("--cache", required=True, choices=["cold", "warm"])
    sample.add_argument("--timeout", type=float, default=420)
    sample.add_argument("--poll", type=float, default=1)
    commands.add_parser("self-test")
    args = parser.parse_args()
    if args.command == "self-test":
        expected = b"current-probe"
        assert not has_response(b"printf current-probe\r\n", expected)
        assert not has_response(b"old-probe\r\ncurrent-probe", expected)
        assert has_response(b"old-probe\r\ncurrent-probe\r\n", expected)
        return 0
    if not 0 < args.poll <= args.timeout:
        parser.error("--poll and --timeout must be positive and ordered")
    if not Path("/etc/nixarchy/microvm-readiness-test-host").is_file():
        parser.error("run this benchmark inside its disposable test host")
    directory = Path(tempfile.mkdtemp(prefix="microvm-readiness-"))
    timing = directory / "timing"
    timing.touch(mode=0o600)
    vm = "readiness-" + secrets.token_hex(6)
    result = {"template": args.template, "arm": args.arm, "cache": args.cache,
              "transcript": str(directory / "serial.log")}
    created = False
    try:
        subprocess.run([*VM, "create", vm, "--template", args.template], check=True,
                       stdout=subprocess.DEVNULL, timeout=10)
        created = True
        result.update(measure(args, vm, timing, directory / "serial.log"))
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError) as error:
        result["error"] = str(error)
        if notes := getattr(error, "__notes__", None):
            result["cleanup_errors"] = notes
    finally:
        if created:
            try:
                subprocess.run([*VM, "rm", vm], check=True, stdout=subprocess.DEVNULL, timeout=10)
            except subprocess.SubprocessError as error:
                result.setdefault("error", str(error))
    print(json.dumps(result, sort_keys=True))
    return int("error" in result)


if __name__ == "__main__":
    raise SystemExit(main())
