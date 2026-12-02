"""Exercise the packaged CLI using only disposable VM state and dummy bytes."""

import fcntl
import json
import os
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path

cli = sys.argv[1]


def wait_for(condition):
    deadline = time.monotonic() + 10
    while not condition():
        assert time.monotonic() < deadline, "transaction did not reach barrier"
        time.sleep(0.01)


def holds_files(pid, *paths):
    # Descend through the CLI shell to detect the helper's acquired descriptors.
    for fd in Path(f"/proc/{pid}/fd").glob("*"):
        try:
            if fd.readlink() == paths[0] and all(
                any(other.exists() and other.samefile(path) for other in fd.parent.glob("*"))
                for path in paths[1:]
            ):
                return True
        except FileNotFoundError:
            pass
    children = Path(f"/proc/{pid}/task/{pid}/children")
    return children.exists() and any(holds_files(child, *paths) for child in children.read_text().split())


def exercise(root):
    env = dict(os.environ, HOME=str(root), XDG_STATE_HOME=str(root / "state"))
    env["BASH_FUNC_systemctl%%"] = "() { echo inactive; }"
    state = root / "state/nixarchy/microvm"
    vm = state / "first"
    storage = vm / "secrets"
    value = storage / "TOKEN"
    payload = b"  dummy-\xff\n\n"

    def run(*args, data=b"", ok=True, umask=-1):
        result = subprocess.run([cli, *args], env=env, input=data, capture_output=True,
                                timeout=10, umask=umask)
        assert payload not in result.stdout + result.stderr
        assert (result.returncode == 0) == ok, (args[:2], result.returncode)
        return result.stdout

    def put(data, name="TOKEN", ok=True):
        run("secret", "import", "first", name, "--stdin", data=data, ok=ok)

    @contextmanager
    def start(*args):
        with subprocess.Popen([cli, *args], env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, start_new_session=True) as proc:
            try:
                yield proc
            finally:
                if proc.poll() is None:
                    os.killpg(proc.pid, signal.SIGKILL)

    run("create", "first")
    run("create", "second")
    for bad in ["", "9A", "A/B", "../TOKEN", "É", "TOKEN\n"]:
        put(payload, bad, ok=False)
    assert not (state / ".config-locks").exists()
    assert run("secret", "list", "first") == b""
    run("secret", "import", "second", "TOKEN", "--stdin", data=b"other dummy")
    put(b"old")
    with value.open("rb") as old:
        put(payload)
        assert old.read() == b"old", "replacement overwrote the original inode"
    run("secret", "import", "first", "EMPTY", "--stdin", umask=0o777)
    put(b"x" * 65536 + b"\0", ok=False)
    assert value.read_bytes() == payload and (storage / "EMPTY").read_bytes() == b""
    assert stat.S_IMODE(value.stat().st_mode) == 0o600
    assert stat.S_IMODE(storage.stat().st_mode) == 0o700
    assert run("secret", "list", "first") == b"EMPTY\nTOKEN\n"
    listing = {row["name"]: row["secrets"] for row in json.loads(run("list", "--json"))}
    assert listing == {"first": ["EMPTY", "TOKEN"], "second": ["TOKEN"]}
    assert b"secrets=EMPTY,TOKEN" in run("list")

    with start("secret", "import", "first", "TOKEN", "--stdin") as writer:
        wait_for(lambda: any(vm.glob(".secret-*")))
        os.killpg(writer.pid, signal.SIGTERM)
        writer.communicate(timeout=10)
        assert writer.returncode != 0
        wait_for(lambda: not list(vm.glob(".secret-*")))
    assert value.read_bytes() == payload

    outside = root / "outside"
    outside.mkdir(mode=0o700)
    sentinel = outside / "TOKEN"
    sentinel.write_bytes(b"sentinel")
    sentinel.chmod(0o600)

    for path, unsafe, safe in [(state.parent, 0o777, 0o755), (vm, 0o775, 0o755),
                               (storage, 0o755, 0o700), (value, 0o644, 0o600)]:
        path.chmod(unsafe)
        put(b"bad", ok=False)
        path.chmod(safe)
    for selected, target in [(storage, outside), (value, sentinel)]:
        with start("secret", "import", "first", "TOKEN", "--stdin") as writer:
            wait_for(lambda: any(vm.glob(".secret-*")))
            saved = vm / ".saved"
            selected.rename(saved)
            selected.symlink_to(target)
            writer.communicate(b"bad", timeout=10)
            assert writer.returncode != 0, "import accepted a swapped path"
            run("secret", "clear", "first", ok=False)
            run("rm", "first", ok=False)
            selected.unlink()
            saved.rename(selected)
        assert sentinel.read_bytes() == b"sentinel" and value.read_bytes() == payload
        assert not list(vm.glob(".secret-*"))

    run("secret", "clear", "first")
    assert run("secret", "list", "first") == b""
    put(payload)
    config_lock = state / ".config-locks/first"
    with config_lock.open("rb") as lock:
        identity = os.fstat(lock.fileno())
        fcntl.flock(lock, fcntl.LOCK_EX)
        with start("secret", "import", "first", "TOKEN", "--stdin") as waiter:
            wait_for(lambda: holds_files(waiter.pid, config_lock, vm))
            # Model a remover that won the lock. Do not rely on flock waiter ordering.
            shutil.rmtree(vm)
            run("create", "first")
            waiter.stdin.write(b"stale")
            waiter.stdin.close()
            fcntl.flock(lock, fcntl.LOCK_UN)
            assert waiter.wait(timeout=10) != 0, "waiter followed a removed VM"
        assert os.path.samestat(identity, config_lock.stat())
    assert run("secret", "list", "first") == b""
    put(payload)
    run("rm", "first")
    assert not vm.exists()
    assert (state / "second/secrets/TOKEN").read_bytes() == b"other dummy"


with tempfile.TemporaryDirectory() as tmp:
    exercise(Path(tmp))
print("MicroVM stdin import, listing, clear and removal races passed")
