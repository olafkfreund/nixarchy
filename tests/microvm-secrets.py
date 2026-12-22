"""Exercise the packaged CLI using only disposable VM state and dummy bytes."""

import fcntl
import json
import os
import re
import shlex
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
        except (FileNotFoundError, PermissionError):
            pass
    try:
        children = Path(f"/proc/{pid}/task/{pid}/children").read_text().split()
    except FileNotFoundError:  # the process exited between the walk and this read (#2207)
        return False
    return any(holds_files(child, *paths) for child in children)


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
    def check_listings(first):
        assert run("secret", "list", "first").decode().splitlines() == first
        expected = {"first": first, "second": ["TOKEN"]}
        rows = json.loads(run("list", "--json"))
        assert {row["name"]: row["secrets"] for row in rows} == expected
        lines = run("list").decode().splitlines()[1:]
        assert {line.split()[0]: line.split(" secrets=")[1].split(",") for line in lines} == expected

    with start("secret", "import", "first", "PENDING", "--stdin") as writer:
        wait_for(lambda: any(vm.glob(".secret-*")))
        check_listings(["EMPTY", "TOKEN"])
        writer.communicate(b"dummy", timeout=10)
        assert writer.returncode == 0
    check_listings(["EMPTY", "PENDING", "TOKEN"])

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

    name_lock = state / ".config-locks/first.names"
    with name_lock.open("rb") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        with start("secret", "clear", "first") as clearer:
            wait_for(lambda: holds_files(clearer.pid, name_lock, vm))
            assert sorted(os.listdir(storage)) == ["EMPTY", "PENDING", "TOKEN"]
            fcntl.flock(lock, fcntl.LOCK_UN)
            assert clearer.wait(timeout=10) == 0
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
    with name_lock.open("rb") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        with start("secret", "list", "first") as reader:
            wait_for(lambda: holds_files(reader.pid, name_lock, vm))
            shutil.rmtree(vm)
            run("create", "first")
            storage.mkdir(mode=0o700)
            (storage / "REPLACEMENT").touch(mode=0o600)
            fcntl.flock(lock, fcntl.LOCK_UN)
            output, _ = reader.communicate(timeout=10)
            assert reader.returncode != 0 and not output, "stale reader accepted a recreated VM"
        fcntl.flock(lock, fcntl.LOCK_SH)
        with start("rm", "first") as remover:
            wait_for(lambda: holds_files(remover.pid, name_lock, vm))
            assert (storage / "REPLACEMENT").is_file()
            fcntl.flock(lock, fcntl.LOCK_UN)
            assert remover.wait(timeout=10) == 0
        assert os.path.samestat(os.fstat(lock.fileno()), name_lock.stat())
    assert not vm.exists()
    assert (state / "second/secrets/TOKEN").read_bytes() == b"other dummy"


def providers(root, packaged_cli):
    # Keep the packaged dispatch and supply a disposable host trust anchor.
    # Production has no environment or command-line override for policy or trusted uid.
    shell = Path(packaged_cli).read_text()
    helper = re.search(r" -I (\S*microvm-secrets\.py) ", shell)[1]
    driver = root / "fixture.py"
    driver.write_text(
        "import runpy, os\n"
        f"main = runpy.run_path({helper!r})['main']\n"
        f"main.__globals__.update(HOST_ROOT={str(root)!r}, HOST_UID=os.getuid())\n"
        "if os.environ.get('NIXARCHY_TEST_OP_SETGID') == '1':\n"
        "    original_fstat = os.fstat\n"
        "    def fstat(fd):\n"
        "        info = original_fstat(fd)\n"
        f"        if os.readlink(f'/proc/self/fd/{{fd}}') == {str(root / 'op')!r}:\n"
        "            return os.stat_result((info.st_mode | 0o2000, *info[1:]))\n"
        "        return info\n"
        "    os.fstat = fstat\n"
        "if os.environ.get('NIXARCHY_TEST_CANCEL') == '1':\n"
        "    main.__globals__['agenix_file'] = lambda *_: main.__globals__['cancelled'](15, None)\n"
        "main()\n"
    )
    command = root / "vm"
    command.write_text(shell.replace(" -I " + helper + " ", " -I " + shlex.quote(str(driver)) + " "))
    command.chmod(0o700)

    trap = root / "bin"
    trap.mkdir()
    for tool in ("sudo", "op"):
        stub = trap / tool
        stub.write_text(f"#!{sys.executable}\nfrom pathlib import Path\n"
                        f"Path({str(root / 'unexpected-command')!r}).touch()\n")
        stub.chmod(0o700)
    env = {"HOME": str(root), "PATH": str(trap), "XDG_STATE_HOME": str(root / "state")}
    vm = root / "state/nixarchy/microvm/demo"
    vm.mkdir(parents=True)
    token = vm / "secrets/TOKEN"
    payload = b"  dummy-raw-\xff\nfield\n\n"
    markers = (b"stdout-failure-marker", b"stderr-failure-marker")
    field = "op://demo/item/credential"
    env.update(
        OP_SESSION="dummy-session",
        OP_SESSION_other="dummy-other-session",
        OP_SERVICE_ACCOUNT_TOKEN="dummy-service-account",
        OP_CONNECT_HOST="dummy-connect-host",
        OP_CONNECT_TOKEN="dummy-connect-token",
    )
    policy = root / "etc/nixarchy/microvm-secret-providers.json"
    policy.parent.mkdir(parents=True)
    policy_data = {"opFields": {"demo": [field]}, "opExecutable": "/op", "agenixRoots": ["/run/agenix"]}

    def invoke(*args, data=b""):
        return subprocess.run([command, "secret", *args], input=data, capture_output=True, env=env,
                              timeout=10)

    def put(*args, data=b"", expected=None):
        before = token.read_bytes() if token.exists() else None
        result = invoke("import", "demo", "TOKEN", *args, data=data)
        assert all(m not in result.stdout + result.stderr for m in (*markers, payload))
        assert (result.returncode == 0) == (expected is not None), "unexpected provider import result"
        assert token.read_bytes() == (before if expected is None else expected)
        listing = invoke("list", "demo")
        assert listing.returncode == 0 and listing.stdout == b"TOKEN\n"
        assert not list(vm.glob(".secret-*"))
        assert all(entry.stat().st_uid == os.getuid() for entry in vm.rglob("*"))

    put("--stdin", data=payload, expected=payload)
    put("--op", field)
    policy.write_text(json.dumps(policy_data))
    op = root / "op"
    op.write_text(
        f"#!{sys.executable}\n"
        "import os, sys\nfrom pathlib import Path\n"
        "root = Path(os.environ['HOME'])\n"
        "(root/'started').touch()\n"
        f"assert sys.argv[1:] == ['read','--account','demo','--no-newline',{field!r}]\n"
        "assert {key: value for key, value in os.environ.items() if key.startswith('OP_')} "
        "== {'OP_SESSION': 'dummy-session'}\n"
        "mode = (root/'mode').read_text()\n"
        "if mode == 'unsupported': sys.exit(2)\n"
        f"if mode == 'partial': os.write(1,{markers[0]!r}); os.write(2,{markers[1]!r}); sys.exit(1)\n"
        "os.write(1,(root/'bytes').read_bytes())\n"
    )
    op.chmod(0o700)
    (root / "mode").write_text("ok")
    (root / "bytes").write_bytes(payload)
    put("--stdin", "--op", field)
    put("--op", field + "2")
    env["OP_ACCOUNT"] = "other"
    put("--op", field)
    del env["OP_ACCOUNT"]
    for path in (policy, op, policy.parent):
        old = path.stat().st_mode
        path.chmod(old | 0o020)
        put("--op", field)
        path.chmod(old)
    try:
        op.chmod(0o2700)
    except PermissionError:
        # The Nix build sandbox denies chmod with setgid. Inject only the mode bit.
        env["NIXARCHY_TEST_OP_SETGID"] = "1"
    try:
        put("--op", field)
    finally:
        env.pop("NIXARCHY_TEST_OP_SETGID", None)
        op.chmod(0o700)
    assert not (root / "started").exists(), "denied request started provider"
    put("--op", field, expected=payload)
    (root / "bytes").write_bytes(b"")
    put("--op", field, expected=b"")
    put("--stdin", data=payload, expected=payload)
    (root / "bytes").write_bytes(b"bad\0")
    put("--op", field)
    for mode in ("unsupported", "partial"):
        (root / "mode").write_text(mode)
        put("--op", field)
    op.unlink()
    put("--op", field)

    alias = root / "run/agenix"
    first = root / "run/agenix.d/1"
    second = first.with_name("2")
    first.mkdir(parents=True)
    second.mkdir()
    leaf = second / "key"
    (first / "key").write_bytes(b"first")
    leaf.write_bytes(payload)
    ref = "/run/agenix/key"
    alias.symlink_to(first.relative_to(alias.parent))
    put("--agenix", ref, expected=b"first")
    alias.unlink()
    alias.symlink_to("/run/agenix.d/2")
    put("--agenix", ref, expected=payload)
    outside = root / "outside"
    outside.mkdir()
    (outside / "key").write_bytes(b"outside")
    (second / "link").symlink_to(outside / "key")
    (second / "parent").symlink_to(outside)
    os.mkfifo(second / "pipe")
    for invalid in ("relative", "/run/agenix2/key", "/run/agenix/../outside/key", "/run/agenix/k*",
                    "/run/agenix/link", "/run/agenix/parent/key", "/run/agenix/pipe", "/run/agenix"):
        put("--agenix", invalid)
    second.chmod(0o777)
    put("--agenix", ref)
    second.chmod(0o755)
    leaf.chmod(0)
    put("--agenix", ref)
    leaf.chmod(0o600)
    assert not (root / "unexpected-command").exists()
    alias.unlink()
    alias.symlink_to("/outside")
    put("--agenix", ref)

    alias.unlink()
    alias.symlink_to("/run/agenix.d/2")
    clone_keyring(driver, env, vm, policy.with_name("microvm-clone-keyring.json"), alias)

    # Swap the leaf after validation, before the read. Only the already-open inode is eligible.
    alias.unlink()
    alias.symlink_to("/run/agenix.d/2")
    import runpy
    from contextlib import ExitStack
    agenix_file = runpy.run_path(helper)["agenix_file"]
    agenix_file.__globals__.update(HOST_ROOT=str(root), HOST_UID=os.getuid())
    with ExitStack() as stack:
        fd = agenix_file(stack, ["/run/agenix"], ref)
        leaf.unlink()
        leaf.symlink_to(outside / "key")
        assert Path(f"/proc/self/fd/{fd}").read_bytes() == payload


def clone_keyring(driver, env, vm, policy, alias):
    """The host's keyring password file reaches a clone's snapshot, and only that (#2381)."""
    name = "KEYRING_PASSWORD"
    path = "/run/agenix/login"
    old, new = b"old-host-password", b"new-host-password"
    generations = alias.with_name("agenix.d")
    for generation, value in (("1", old), ("2", new)):
        (generations / generation / "login").write_bytes(value + b"\n")
        (generations / generation / "login").chmod(0o400)

    def prepare(*args, ok=True, message=b"", **extra):
        with open(vm / ".lock", "a") as lock:
            os.dup2(lock.fileno(), 9)
            try:
                result = subprocess.run([sys.executable, "-I", driver, vm.parent, "prepare", "demo", *args],
                                        env={**env, **extra}, capture_output=True, timeout=10, pass_fds=(9,))
            finally:
                os.close(9)
        assert not any(v in result.stdout + result.stderr for v in (old, new)), "password printed"
        assert (result.returncode == 0) == ok, result.stderr
        if ok:
            # The launcher reads stdout as the snapshot id.
            assert re.fullmatch(rb"[^\n]+:[0-9a-f]{32}\n", result.stdout), result.stdout
            assert result.stderr.count(b"\n") == bool(message) and message in result.stderr, result.stderr
        assert not (vm / "secrets" / name).exists() or stored, "host password stored in the VM"
        found = list((vm.parent / ".snapshots").glob(f"demo/*/{name}"))
        assert all(stat.S_IMODE(f.stat().st_mode) == 0o600 for f in found)
        return [f.read_bytes() for f in found]

    stored = False
    clone = ("current", "clone")
    assert prepare(*clone) == []  # no policy: silent
    policy.write_text(json.dumps({"passwordFile": path}))
    assert prepare("current") == []  # another template
    assert prepare("current", "other", ok=False) == []
    assert prepare("legacy", "clone", ok=False) == []
    alias.unlink()
    alias.symlink_to("/run/agenix.d/1")
    assert prepare(*clone) == [old + b"\n"]
    alias.unlink()
    alias.symlink_to("/run/agenix.d/2")
    assert prepare(*clone) == [new + b"\n"]  # changed on the host, no new import

    assert prepare(*clone, ok=False, NIXARCHY_TEST_CANCEL="1") == []
    leaf = generations / "2/login"
    refused = path.encode()
    leaf.chmod(0)
    assert prepare(*clone, message=refused) == []
    leaf.chmod(0o600)
    for bad in (b"nul\0", b"\n", b"x" * 70000):
        leaf.write_bytes(bad)
        assert prepare(*clone, message=refused) == []
    leaf.unlink()
    assert prepare(*clone, message=refused) == []
    for bad in ("not json", "[]", "{}", '{"passwordFile": 1}', '{"passwordFile": "relative"}'):
        policy.write_text(bad)
        assert prepare(*clone, message=b"keyring password") == []

    policy.write_text(json.dumps({"passwordFile": path}))
    leaf.write_bytes(new)
    stored = True
    (vm / "secrets" / name).write_bytes(b"by hand")
    (vm / "secrets" / name).chmod(0o600)
    assert prepare(*clone) == [b"by hand"]
    (vm / "secrets" / name).unlink()


with tempfile.TemporaryDirectory() as tmp:
    exercise(Path(tmp))
with tempfile.TemporaryDirectory() as tmp:
    providers(Path(tmp), cli)
print("MicroVM stdin and provider imports, listing, clear and removal races passed")
