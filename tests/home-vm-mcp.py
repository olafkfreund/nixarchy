"""Rehearse Home Manager's generated registrations with an isolated home and profile."""
import concurrent.futures
import json
import os
import re
import subprocess
import tempfile
import tomllib
from pathlib import Path


def rehearse(root):
    home = root / "home"
    env = {"PATH": os.environ["PATH"], "HOME": str(home), "XDG_CONFIG_HOME": str(home / ".config")}
    env["BASH_FUNC_systemctl%%"] = "() { echo inactive; }"
    for key in ("HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME", "XDG_DATA_HOME", "XDG_RUNTIME_DIR", "TMPDIR"):
        env.setdefault(key, str(root / key))
        Path(env[key]).mkdir(mode=0o700)
    profile = root / "profile"
    (profile / "bin").mkdir(parents=True)
    for pkg in os.environ["vmMcpLaunchers"].split():
        for src in (Path(pkg) / "bin").iterdir():
            assert "/run/current-system/" not in src.read_text()
            (profile / "bin" / src.name).symlink_to(src)

    def writers(var):
        script = Path(os.environ[var]).read_text().replace("/home/someone", str(home))
        for fragment in set(re.findall(r'/nix/store/[^\s"]+-vm-mcp-\w+\.(?:json|toml)', script)):
            src = Path(fragment)
            dst = root / src.name
            dst.write_text(src.read_text().replace(os.environ["vmMcpProfile"] + "/bin/", str(profile / "bin") + "/"))
            script = script.replace(fragment, str(dst))
        subprocess.run(["bash", "-euc", 'run() { "$@"; }\n' + script], env=env, check=True)

    paths = {"claude": home / ".claude.json", "codex": home / ".codex/config.toml",
             "opencode": home / ".config/opencode/opencode.json", "pi": home / ".pi/agent/mcp.json"}
    clients = list(paths)
    key = "nixarchy-vm"

    def entries(client):
        raw = paths[client].read_text()
        if client == "codex":
            return tomllib.loads(raw).get("mcp_servers", {})
        return json.loads(raw)["mcp" if client == "opencode" else "mcpServers"]

    def argv(client):
        entry = entries(client)[key]
        args = entry["command"] if client == "opencode" else [entry["command"]]
        assert args == [str(profile / "bin" / ("nixarchy-vm-mcp-" + client))], entry
        return args

    init = {"protocolVersion": "2025-11-25", "clientInfo": {"name": "legacy", "version": "1"}, "capabilities": {}}

    def exchange(client, *methods):
        wire = "".join(json.dumps({"jsonrpc": "2.0", "id": i, "method": method, "params": params}) + "\n"
                       for i, (method, params) in enumerate(methods, 1))
        proc = subprocess.run(argv(client), input=wire, env=env, capture_output=True, text=True, timeout=20)
        assert proc.returncode == 0, proc.stderr
        return [json.loads(line)["result"] for line in proc.stdout.splitlines()]

    def call(client, tool, **arguments):
        return exchange(client, ("initialize", init), ("tools/call", {"name": tool, "arguments": arguments}))[1]

    paths["claude"].write_text('{"custom":true,"mcpServers":{"mine":{"command":"kept"}}}')
    paths["codex"].parent.mkdir()
    paths["codex"].write_text('[profiles.mine]\nmodel = "custom"\n')
    paths["opencode"].parent.mkdir(parents=True)
    paths["opencode"].touch()
    writers("vmMcpOn")
    owners = Path(env["XDG_STATE_HOME"]) / "nixarchy/vm-mcp/owners"
    def create_racing(item):
        index, client = item
        name = "race" + str(index)
        assert not call(client, "create", name=name, template="shell")["isError"]
        return client, (Path(env["XDG_STATE_HOME"]) / "nixarchy/microvm" / name / "owner").read_bytes()

    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        observed = list(pool.map(create_racing, enumerate(clients * 2)))
    assert all((owners / client).read_bytes() == value for client, value in observed)
    first = [(owners / c).read_bytes() for c in clients]
    assert len(set(first)) == 4 and all(re.fullmatch(b"[0-9a-f]{64}", v) for v in first)
    assert owners.stat().st_mode & 0o777 == 0o700
    assert all((owners / c).stat().st_mode & 0o777 == 0o600 for c in clients)
    writers("vmMcpOn")
    for idx, client in enumerate(clients):
        assert not call(client, "create", name=client, template="shell")["isError"]
        assert call(clients[idx - 1], "rm", name=client)["isError"]
        assert not call(client, "rm", name=client)["isError"]
    assert [(owners / c).read_bytes() for c in clients] == first

    subprocess.run([os.environ["vmMcpRelink"], home, "--own", os.environ["vmMcpSkills"]], env=env, check=True)
    disk = (home / ".claude/skills/microvm-sandbox/SKILL.md").read_bytes()
    prefix = "io.modelcontextprotocol/"
    meta = {prefix + "protocolVersion": "2026-07-28", prefix + "clientInfo": init["clientInfo"],
            prefix + "clientCapabilities": {}}
    guide, = exchange("codex", ("resources/read", {"_meta": meta, "uri": "skill://nixarchy/microvm-sandbox/SKILL.md"}))
    assert guide["contents"][0]["text"].encode() == disk

    identity = owners / "claude"

    def refuses():
        assert subprocess.run(argv("claude"), input=b"", env=env, capture_output=True, timeout=10).returncode != 0

    identity.chmod(0o644)
    refuses()
    assert identity.stat().st_mode & 0o777 == 0o644
    identity.chmod(0o600)
    identity.write_bytes(b"malformed")
    refuses()
    assert identity.read_bytes() == b"malformed"
    identity.unlink()
    identity.symlink_to(owners / "codex")
    refuses()
    assert identity.is_symlink()

    identity.unlink()
    os.link(owners / "codex", identity)
    refuses()
    assert identity.samefile(owners / "codex")
    identity.unlink()

    writers("vmMcpOff")
    assert all(key not in entries(c) for c in clients)
    assert json.loads(paths["claude"].read_text()) == {"custom": True, "mcpServers": {"mine": {"command": "kept"}}}
    assert paths["codex"].read_text() == '[profiles.mine]\nmodel = "custom"\n'
    writers("vmMcpOn")
    for path in paths.values():
        path.write_text(path.read_text().replace(str(profile / "bin"), "/nix/store/" + "a"*32 + "-replacement/bin"))
    # Preserve a replacement that still invokes our launcher with different arguments.
    codex = paths["codex"]
    codex.write_text(codex.read_text().replace("/nix/store/" + "a"*32 + "-replacement/bin", str(profile / "bin"))
                     + 'args = ["mine"]\n')
    paths["pi"].write_text("{bad json")
    before = {c: p.read_bytes() for c, p in paths.items()}
    for var in ("vmMcpOn", "vmMcpOff"):
        writers(var)
        assert before == {c: p.read_bytes() for c, p in paths.items()}
    print("VM MCP registration, ownership, private state, disk guide and retirement passed")


with tempfile.TemporaryDirectory(dir=os.getcwd()) as scratch:
    rehearse(Path(scratch))
