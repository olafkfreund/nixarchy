"""Stdio negotiation, VM tool and packaged guide tests for pkgs/microvm_mcp.py.

Run: python3 -I tests/microvm_mcp.py
MICROVM_MCP_SERVER=<path> tests another copy of the server (used for break proofs).
MICROVM_MCP_REAL_CLI=<built nixarchy-vm> also exercises the real private lifecycle.
"""

import base64
import fcntl
import hashlib
import importlib.util
import io
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from urllib.parse import quote

SERVER = os.environ.get("MICROVM_MCP_SERVER") or str(Path(__file__).resolve().parent.parent / "pkgs" / "microvm_mcp.py")
M = "io.modelcontextprotocol/"
META = {M + "protocolVersion": "2026-07-28", M + "clientInfo": {"name": "t", "version": "1"}, M + "clientCapabilities": {}}


def load_server():
    spec = importlib.util.spec_from_file_location("microvm_mcp_under_test", SERVER)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def req(i, method, params=None):
    msg = {"jsonrpc": "2.0", "id": i, "method": method}
    if params is not None:
        msg["params"] = params
    return msg


def discover(i: object = 1, **meta):
    return req(i, "server/discover", {"_meta": {**META, **meta}})


def run(*lines):
    """Send lines (dict -> JSON, bytes/str raw), close stdin, return (responses, raw stdout, stderr)."""
    data = b"".join(
        (json.dumps(m).encode() if isinstance(m, dict) else m.encode() if isinstance(m, str) else m) + b"\n"
        for m in lines
    )
    with tempfile.TemporaryDirectory() as tmp:
        p = subprocess.run([sys.executable, "-I", SERVER], input=data, capture_output=True,
                           cwd=tmp, env={}, timeout=20)
    assert p.returncode == 0, p.stderr
    out = p.stdout
    assert out == b"" or out.endswith(b"\n"), out
    # every stdout line must be one complete JSON-RPC response
    replies = [json.loads(line) for line in out.split(b"\n")[:-1]]
    for r in replies:
        assert r["jsonrpc"] == "2.0" and ("result" in r) != ("error" in r), r
    return replies, out, p.stderr


class Negotiation(unittest.TestCase):
    def test_modern_first_request_is_discover(self):
        (r,), _, err = run(discover("a"))
        self.assertEqual(r["id"], "a")
        res = r["result"]
        self.assertEqual(res["resultType"], "complete")
        self.assertEqual(res["supportedVersions"], ["2026-07-28", "2025-11-25"])
        self.assertEqual(res["capabilities"], {})  # nothing advertised until handlers land
        self.assertEqual(res["_meta"][M + "serverInfo"]["name"], "nixarchy-microvm")
        self.assertEqual((res["ttlMs"], res["cacheScope"]), (0, "private"))
        self.assertEqual(err, b"")

    def test_missing_or_invalid_metadata_is_invalid_params(self):
        bad = [
            req(1, "server/discover"),
            req(2, "server/discover", {}),
            req(3, "server/discover", []),
            req(4, "server/discover", {"_meta": "x"}),
            req(5, "server/discover", {"_meta": {M + "clientCapabilities": {}}}),
            req(6, "server/discover", {"_meta": {M + "protocolVersion": 20260728, M + "clientCapabilities": {}}}),
            req(7, "server/discover", {"_meta": {M + "protocolVersion": "2026-07-28"}}),
            req(8, "server/discover", {"_meta": {M + "protocolVersion": "2026-07-28", M + "clientCapabilities": []}}),
            # un-namespaced keys are not the metadata
            req(9, "server/discover", {"_meta": {"protocolVersion": "2026-07-28", "clientCapabilities": {}}}),
            discover(10, **{M + "clientInfo": {"name": "fixture", "version": 3}}),
        ]
        replies, _, _ = run(*bad)
        self.assertEqual([r["id"] for r in replies], list(range(1, 11)))
        self.assertEqual([r["error"]["code"] for r in replies], [-32602] * 10)

    def test_modern_ping_validates_metadata_and_stamps_identity(self):
        valid = {**META, M + "clientInfo": {"name": "fixture", "version": "1"}}
        a, b = run(req(1, "ping", {"_meta": valid}), req(2, "ping"))[0]
        self.assertEqual(a["result"]["_meta"][M + "serverInfo"]["name"], "nixarchy-microvm")
        self.assertEqual(b["error"]["code"], -32602)

    def test_unsupported_version_then_retry(self):
        r1, r2 = run(discover(1, **{M + "protocolVersion": "1900-01-01"}), discover(2))[0]
        self.assertEqual(r1["error"]["code"], -32022)
        self.assertEqual(r1["error"]["data"], {"supported": ["2026-07-28", "2025-11-25"], "requested": "1900-01-01"})
        self.assertEqual(r2["id"], 2)
        self.assertIn("result", r2)

    def test_unknown_modern_method(self):
        (r,), _, _ = run(req(1, "tools/list", {"_meta": META}))
        self.assertEqual(r["error"]["code"], -32601)

    def test_legacy_initialize_then_notification(self):
        init = req(1, "initialize", {"protocolVersion": "2025-11-25", "capabilities": {},
                                     "clientInfo": {"name": "t", "version": "1"}})
        note = {"jsonrpc": "2.0", "method": "notifications/initialized"}
        replies, _, _ = run(init, note, req(2, "ping"))
        self.assertEqual(len(replies), 2)  # the notification got no reply
        self.assertEqual(replies[0]["result"]["protocolVersion"], "2025-11-25")
        self.assertEqual(replies[0]["result"]["serverInfo"]["name"], "nixarchy-microvm")
        self.assertEqual(replies[1], {"jsonrpc": "2.0", "id": 2, "result": {}})

    def test_legacy_initialize_needs_protocol_version(self):
        (r,), _, _ = run(req(1, "initialize", {}))
        self.assertEqual(r["error"]["code"], -32602)

    def test_legacy_session_does_not_excuse_a_fresh_modern_connection(self):
        # Trap from plan step 1: initialize on one connection must not relax the next.
        run(req(1, "initialize", {"protocolVersion": "2025-11-25"}))
        (r,), _, _ = run(req(1, "server/discover"))
        self.assertEqual(r["error"]["code"], -32602)
        (r,), _, _ = run(req(1, "ping"))  # ping is gone in 2026-07-28; nothing grants it before initialize
        self.assertEqual(r["error"]["code"], -32602)


    def test_legacy_state_is_per_connection(self):
        # In-process: two connections in one interpreter, so shared state can actually leak.
        mod = load_server()
        a, b = mod.Connection(), mod.Connection()
        self.assertIn("result", a.handle(req(1, "initialize", {"protocolVersion": "2025-11-25"})))
        self.assertEqual(b.handle(req(1, "server/discover"))["error"]["code"], -32602)


class Skills(unittest.TestCase):
    base = "skill://nixarchy/microvm-sandbox/"
    guide_uri = base + "SKILL.md"

    def exchange(self, root, *messages):
        wire = io.BytesIO(b"".join(json.dumps(m).encode() + b"\n" for m in messages))
        output = io.BytesIO()
        load_server().serve(wire, output, guide_root=root)
        responses = [json.loads(line) for line in output.getvalue().splitlines()]
        self.assertEqual([r["id"] for r in responses], [m["id"] for m in messages])
        return responses

    def verify_guide(self, root, files):
        import yaml

        expected = {self.base + quote(name): (root / name).read_bytes() for name in files}
        methods = [("skills/get", {"uri": self.guide_uri}), ("skills/list", {"cursor": "opaque"}),
                   ("resources/list", {})] + [("resources/read", {"uri": uri}) for uri in expected]
        replies = self.exchange(root, *(req(i, m, {"_meta": META, **params})
                                        for i, (m, params) in enumerate(methods)))
        results = [reply["result"] for reply in replies]
        for result in results:
            self.assertEqual((result["resultType"], result["ttlMs"], result["cacheScope"]),
                             ("complete", 300000, "public"))
            self.assertNotIn("nextCursor", result)
        entry = results[0]["skill"]
        self.assertEqual(results[1]["skills"], [entry])
        self.assertEqual(entry["uri"], self.guide_uri)
        lines = expected[self.guide_uri].decode().splitlines()
        self.assertEqual(entry["frontmatter"], yaml.safe_load("\n".join(lines[1:lines.index("---", 1)])))
        self.assertCountEqual(entry["resources"], [
            {"uri": uri, "size": len(raw), "digest": "sha256:" + hashlib.sha256(raw).hexdigest()}
            for uri, raw in expected.items()
        ])
        self.assertCountEqual([r["uri"] for r in results[2]["resources"]], expected)
        media = {r["uri"]: r["mimeType"] for r in results[2]["resources"]}
        self.assertEqual(media[self.guide_uri], "text/markdown")
        for (uri, raw), result in zip(expected.items(), results[3:], strict=True):
            content, = result["contents"]
            self.assertEqual((content["uri"], content["mimeType"]), (uri, media[uri]))
            if uri.endswith(".bin"):
                self.assertIn("blob", content)
            if media[uri].startswith("text/"):
                self.assertIn("text", content)
            body = (content["text"].encode() if "text" in content
                    else base64.b64decode(content["blob"], validate=True))
            self.assertEqual(body, raw, uri)

    def test_landed_guide(self):
        root = Path(os.environ.get("MICROVM_MCP_GUIDE") or
                    Path(__file__).resolve().parents[1] / "pkgs/omarchy/skills/microvm-sandbox")
        files = [p.relative_to(root).as_posix() for p in root.rglob("*") if p.is_file() and not p.is_symlink()]
        self.assertEqual(files, ["SKILL.md"])  # #2037 acceptance baseline
        self.verify_guide(root, files)

    def test_unsafe_yaml_and_symlinked_entrypoint_are_rejected(self):
        import yaml

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "guide"
            root.mkdir()
            guide = root / "SKILL.md"
            guide.write_text("---\nname: microvm-sandbox\ndescription: !!python/tuple [x]\n---\n")
            with self.assertRaises(yaml.constructor.ConstructorError):
                self.exchange(root, discover())
            guide.unlink()
            external = Path(tmp) / "external"
            external.write_text("---\nname: microvm-sandbox\ndescription: outside\n---\n")
            guide.symlink_to(external)
            with self.assertRaisesRegex(ValueError, "frontmatter"):
                self.exchange(root, discover())

    def test_supplemental_guide(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "guide"
            (root / "refs").mkdir(parents=True)
            (root / "SKILL.md").write_bytes(b"---\r\nname: microvm-sandbox\r\ndescription: >-\r\n  a guide\r\n"
                                             b"metadata: {tags: [a, b], edition: 3}\r\n---\r\n[other](../other)\r\n")
            (root / "refs/a #.txt").write_bytes("snow 雪\r\n".encode())
            (root / "refs/test.bin").write_bytes(b"\x00\xff\x10")
            outside = Path(tmp) / "other"
            outside.write_text("private")
            (root / "link").symlink_to(outside)
            (root / "sibling").symlink_to(tmp, target_is_directory=True)
            self.verify_guide(root, ["SKILL.md", "refs/a #.txt", "refs/test.bin"])
            messages = [discover(), req(2, "tools/list", {"_meta": META}),
                        req(3, "skills/get", {"_meta": META, "uri": self.base + "refs/test.bin"}),
                        req(4, "skills/list", {"_meta": META, "cursor": []})]
            for suffix in ["link", "sibling/other", "../other", "%53KILL.md", "unknown", "refs/../SKILL.md"]:
                messages.append(req(len(messages) + 1, "resources/read", {"_meta": META, "uri": self.base + suffix}))
            caps, tools, *invalid = self.exchange(root, *messages)
            self.assertEqual(caps["result"]["capabilities"], {"resources": {}, "extensions": {M + "skills": {}}})
            self.assertEqual(tools["error"]["code"], -32601)
            self.assertEqual([r["error"]["code"] for r in invalid], [-32602] * len(invalid))

            init, legacy = self.exchange(root, req(1, "initialize", {"protocolVersion": "2025-11-25"}),
                                         req(2, "skills/list"))
            self.assertEqual(init["result"]["capabilities"], {})
            self.assertEqual(legacy["error"]["code"], -32601)


class Framing(unittest.TestCase):
    def test_notifications_are_silent(self):
        notes = [
            {"jsonrpc": "2.0", "method": "notifications/initialized"},
            {"jsonrpc": "2.0", "method": "notifications/cancelled", "params": {"requestId": 1}},
            {"jsonrpc": "2.0", "method": "no/such/method"},
            {"jsonrpc": "2.0", "method": "server/discover"},  # would be -32602 as a request
            {"jsonrpc": "2.0", "method": "initialize", "params": 5},
        ]
        replies, out, _ = run(*notes)
        self.assertEqual((replies, out), ([], b""))

    def test_malformed_input_gets_an_error_and_the_server_survives(self):
        cases = [
            ("{not json", -32700),
            ("", -32700),
            (b"\xff\xfe{}", -32700),
            ('{"jsonrpc":"2.0","id":1,"method":"server/discover","params":NaN}', -32700),
            ("[]", -32600),
            ('[{"jsonrpc":"2.0","id":1,"method":"x"}]', -32600),
            ("42", -32600),
            ('"x"', -32600),
            ('{"id":1,"method":"x"}', -32600),
            ('{"jsonrpc":"1.0","id":1,"method":"x"}', -32600),
            ('{"jsonrpc":"2.0","id":1}', -32600),
            ('{"jsonrpc":"2.0","id":1,"method":7}', -32600),
            ('{"jsonrpc":"2.0","id":null,"method":"x"}', -32600),
            ('{"jsonrpc":"2.0","id":true,"method":"x"}', -32600),
            ('{"jsonrpc":"2.0","id":1.5,"method":"x"}', -32600),
            ('{"jsonrpc":"2.0","id":1,"result":{}}', -32600),
        ]
        replies, _, _ = run(*[c for c, _ in cases], discover("last"))
        self.assertEqual(len(replies), len(cases) + 1)
        for (case, code), r in zip(cases, replies):
            self.assertEqual((r["error"]["code"], r["id"]), (code, None), case)
        self.assertEqual(replies[-1]["id"], "last")
        self.assertIn("result", replies[-1])

    def test_one_line_per_message(self):
        _, out, _ = run(discover("a\nb c"))
        self.assertEqual(out.count(b"\n"), 1)
        self.assertEqual(json.loads(out)["id"], "a\nb c")

    def test_stdout_carries_only_protocol_messages(self):
        # run() already asserts every stdout line is a JSON-RPC response; stderr stays empty on a clean run
        _, _, err = run(discover(), "{bad", {"jsonrpc": "2.0", "method": "x"})
        self.assertEqual(err, b"")

    def test_eof_without_trailing_newline(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = subprocess.run([sys.executable, "-I", SERVER], input=json.dumps(discover()).encode(),
                               capture_output=True, cwd=tmp, env={}, timeout=20)
        self.assertEqual(json.loads(p.stdout)["id"], 1)


def until(ready):
    deadline = time.monotonic() + 10
    while not ready():
        if time.monotonic() > deadline:
            raise AssertionError("barrier timed out")
        time.sleep(.02)


def record(argv):
    assert os.path.samefile("/proc/self/fd/0", "/dev/null")
    with open("calls", "a") as log:
        print(json.dumps(argv), file=log)
    verb = argv[0]
    if verb == "exec":
        assert argv[2] == "--result-fd" and int(argv[3]) >= 3 and argv[4] == "--"
        os.write(int(argv[3]), Path("record").read_bytes())
        os.write(1, b"out\xff")
        os.write(2, b"transport failed\x00")
        return 125
    if verb == "wait-ready" and "--timeout" in argv:
        print("timeout", file=sys.stderr)
        return 1
    if verb in ("run", "wait-ready"):
        return 0
    if verb == "--owned-action" and Path("pause").exists():
        Path("at-action").touch()
        until(lambda: Path("resume").exists())
    if "REAL_CLI" in os.environ:
        cli = os.environ["REAL_CLI"]
        os.execv(cli, [cli, *argv])
    if verb == "--read-owner":
        print(json.dumps(Path(argv[1]).read_text()))
    elif verb in ("templates", "list"):
        print('[{"name":"legacy","owner":null}]')
    else:
        assert verb in ("--create-with-refs", "create"), argv
    return 0


class ToolFixture(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.env = {"PATH": os.environ["PATH"], "BASH_FUNC_systemctl%%": "() { echo inactive; }"}
        for key in ("HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CONFIG_HOME",
                    "XDG_CACHE_HOME", "XDG_RUNTIME_DIR", "TMPDIR"):
            path = self.root / key
            path.mkdir(mode=0o700)
            self.env[key] = str(path)
        self.stub = self.root / "cli"
        self.stub.write_text("#!" + shutil.which("sh") + "\nexec " +
                             shlex.join([sys.executable, "-IB", str(Path(__file__).resolve()), "record"]) + ' "$@"\n')
        self.stub.chmod(0o700)
        for name in ("alice", "bob"):
            file = self.root / name
            file.write_text(name)
            file.chmod(0o600)

    def start(self, owner="alice"):
        p = subprocess.Popen([sys.executable, "-IB", SERVER, "--cli", self.stub, "--owner-file", self.root / owner],
                             stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                             cwd=self.root, env=self.env)
        self.addCleanup(p.kill)
        return p

    def exchange(self, *requests, owner="alice"):
        p = self.start(owner)
        out, err = p.communicate("".join(json.dumps(r) + "\n" for r in requests), timeout=15)
        self.assertEqual(p.returncode, 0, err)
        return [json.loads(line) for line in out.splitlines()]

    def call(self, tool, args, **meta):
        return req(1, "tools/call", {"_meta": {**META, **meta}, "name": tool, "arguments": args})

    def calls(self):
        calls = map(json.loads, (self.root / "calls").read_text().splitlines())
        return [a for a in calls if a[0] != "--read-owner"]


class Binding(ToolFixture):
    def test_bindings(self):
        vm = {"name": "mine"}
        args = {**vm, "template": "shell", "shares": ["src:/work"], "worktree": "/a b"}
        refs = [{"name": "create", "source": "op", "ref": "op://test/field"},
                {"name": "B", "source": "agenix", "ref": "/fixture/a"}]
        messages = self.exchange(discover(), req(1, "tools/list", {"_meta": META}), self.call("templates", {}),
                                 self.call("list", {}), self.call("create", args),
                                 self.call("create", {**args, "credentials": refs}), self.call("run", vm),
                                 self.call("run", {**vm, "forwarding": ["ssh", "gpg"]}), self.call("wait_ready", vm),
                                 self.call("wait_ready", {**vm, "timeout": 3}))
        results = [m["result"] for m in messages]
        self.assertIn("tools", results[0]["capabilities"])
        self.assertEqual({t["name"] for t in results[1]["tools"]},
                         set("templates list create run wait_ready exec stop rm".split()))
        self.assertEqual(json.loads(results[3]["content"][0]["text"]), [{"name": "legacy", "owner": None}])
        self.assertTrue(all(not r["isError"] for r in results[2:-1]))
        self.assertTrue(results[-1]["isError"])
        self.assertIn("timeout", results[-1]["content"][0]["text"])
        create = ["create", "mine", "--template", "shell", "--owner", "alice", "--worktree", "/a b", "--share", "src:/work"]
        self.assertEqual(self.calls(), [["templates", "--json"], ["list", "--json"], create,
                         ["--create-with-refs", "create", "--op", "op://test/field", "B", "--agenix",
                          "/fixture/a", "--", *create], ["run", "--detach", "mine"],
                         ["run", "--detach", "--ssh-agent", "--gpg-agent", "mine"], ["wait-ready", "mine"],
                         ["wait-ready", "mine", "--timeout", "3"]])
        legacy = self.exchange(req(1, "initialize", {"protocolVersion": "2025-11-25"}),
                               req(2, "tools/call", {"name": "templates"}))
        self.assertFalse(legacy[1]["result"]["isError"])

    def test_forwarding_list_is_exact(self):
        # A clone forwards both by default (#2369): a list, [] included, is exactly those lanes.
        vm = {"name": "mine"}
        self.exchange(discover(), *(self.call("run", {**vm, "forwarding": lanes})
                                    for lanes in ([], ["ssh"], ["gpg"])))
        self.assertEqual(self.calls(), [["run", "--detach", "--no-ssh-agent", "--no-gpg-agent", "mine"],
                                        ["run", "--detach", "--ssh-agent", "--no-gpg-agent", "mine"],
                                        ["run", "--detach", "--no-ssh-agent", "--gpg-agent", "mine"]])

    def test_invalid_arguments(self):
        cases = [("stop", {"name": "../vm"}), ("rm", {"name": "vm", "confirm": True}),
                 ("create", {"name": "vm", "template": "shell", "owner": "alice"}),
                 ("exec", {"name": "vm", "argv": [""]}), ("exec", {"name": "vm", "argv": ["x", "a\0b"]}),
                 ("run", {"name": "vm", "forwarding": ["sudo"]}),
                 ("wait_ready", {"name": "vm", "timeout": True}), ("wait_ready", {"name": "vm", "timeout": 0})]
        replies = self.exchange(*(self.call(t, a) for t, a in cases))
        self.assertEqual([r["error"]["code"] for r in replies], [-32602] * len(cases))
        self.assertEqual(self.calls(), [])

    def test_operator_batch_is_unavailable(self):
        replies = self.exchange(
            self.call("stop-agents", {}),
            self.call("stop", {"name": "stop-agents", "owner": "alice"}),
            self.call("stop", {"name": "--stop-selected"}),
        )
        self.assertEqual([r["error"]["code"] for r in replies], [-32602] * 3)
        self.assertEqual(self.calls(), [])

    def test_exec(self):
        argv = ["weird program", "", "-n", "--", "'quoted'", "$(false); *", "a\nb"]
        records = [{"kind": "exit", "code": 125}, {"kind": "transport", "outcome": "unknown"},
                   {"kind": "transport", "outcome": "not-started"}]
        cases = [(json.dumps(r).encode() + b"\n", r) for r in records]
        cases += [(raw, {"kind": "unconfirmed"}) for raw in
                  (b"", b"{}", b'{"kind":"exit","code":0}', b'{"kind":"exit","code":false}\n',
                   b'{"kind":"exit","code":0,"code":1}\n', b"{}\n{}\n")]
        for raw, expected in cases:
            (self.root / "record").write_bytes(raw)
            result = self.exchange(self.call("exec", {"name": "vm", "argv": argv}))[0]["result"]
            body = json.loads(result["content"][0]["text"])
            self.assertEqual(body["result"], expected)
            self.assertEqual(base64.b64decode(body["stdoutBase64"]), b"out\xff")
            self.assertEqual(base64.b64decode(body["stderrBase64"]), b"transport failed\0")
            self.assertTrue(result["isError"])
        self.assertEqual(len(self.calls()), len(cases))
        for call in self.calls():
            self.assertEqual(call[:3], ["exec", "vm", "--result-fd"])
            self.assertEqual(call[4:], ["--", *argv])


@unittest.skipUnless(os.environ.get("MICROVM_MCP_GUIDE"), "set packaged CLI and guide paths")
class Packaged(ToolFixture):
    def test_entrypoint(self):
        cli = os.environ["MICROVM_MCP_REAL_CLI"]
        opts = {"capture_output": True, "env": self.env, "timeout": 20, "check": True}
        help_result = subprocess.run([cli, "mcp", "--help"], input=b"", **opts)
        self.assertIn(b"usage: nixarchy vm mcp", help_result.stdout)
        self.assertEqual(list(Path(self.env["XDG_STATE_HOME"]).iterdir()), [])

        uri = Skills.guide_uri
        messages = [discover(), req(2, "resources/read", {"uri": uri, "_meta": META}),
                    self.call("templates", {})]
        wire = b"".join(json.dumps(m).encode() + b"\n" for m in messages)
        proc = subprocess.run([cli, "mcp", "--owner-file", self.root / "alice"], input=wire, **opts)
        self.assertEqual(proc.stderr, b"")
        caps, guide, templates = [json.loads(line)["result"] for line in proc.stdout.splitlines()]
        self.assertEqual(caps["capabilities"], {"tools": {}, "resources": {}, "extensions": {M + "skills": {}}})
        expected = (Path(os.environ["MICROVM_MCP_GUIDE"]) / "SKILL.md").read_bytes()
        self.assertEqual(guide["contents"][0]["text"].encode(), expected)
        self.assertFalse(templates["isError"])


@unittest.skipUnless(os.environ.get("MICROVM_MCP_REAL_CLI"), "set MICROVM_MCP_REAL_CLI to the built preview")
class Ownership(ToolFixture):
    def setUp(self):
        super().setUp()
        self.env["REAL_CLI"] = os.environ["MICROVM_MCP_REAL_CLI"]
        self.vm = Path(self.env["XDG_STATE_HOME"]) / "nixarchy/microvm/mine"
        self.create()

    def create(self):
        r = self.exchange(self.call("create", {"name": "mine", "template": "shell"}))[0]
        self.assertFalse(r["result"]["isError"], r)
        marker_script = self.vm / "current/bin/microvm-shutdown"
        marker_script.parent.mkdir(parents=True)
        marker_script.write_text("#!" + shutil.which("sh") +
                                 '\nif flock -n ../.locks/mine.lifecycle true; then exit 1; fi\n'
                                 'cat instance >> "$HOME/stopped"\n')
        marker_script.chmod(0o700)

    def test_owner(self):
        inventory = self.exchange(self.call("list", {}))[0]["result"]["content"][0]["text"]
        visible = json.loads(inventory)[0]["owner"]
        instance = (self.vm / "instance").read_text()
        for verb in ("stop", "rm"):
            replies = self.exchange(self.call(verb, {"name": "mine"}, **{M+"clientInfo": {"name": visible, "version":"1"}}),
                                    self.call(verb, {"name": "mine", "owner": visible}),
                                    self.call(verb, {"name": "mine", "confirm": True}), owner="bob")
            self.assertTrue(replies[0]["result"]["isError"])
            self.assertEqual([r["error"]["code"] for r in replies[1:]], [-32602, -32602])
            r = self.exchange(self.call(verb, {"name": "mine"}))[0]
            self.assertFalse(r["result"]["isError"], r)
        self.assertEqual((self.root / "HOME/stopped").read_text(), instance)
        self.assertFalse(self.vm.exists())

    def test_missing_or_unsafe_owner(self):
        owner = self.vm / "owner"
        for damage in (lambda: owner.chmod(0), owner.unlink):
            damage()
            for verb in ("stop", "rm"):
                r = self.exchange(self.call(verb, {"name": "mine"}))[0]
                self.assertTrue(r["result"]["isError"])
        self.assertTrue(self.vm.exists())
        self.assertFalse((self.root / "HOME/stopped").exists())

    def test_launcher_identity_is_fixed_at_startup(self):
        p = self.start()
        p.stdin.write(json.dumps(discover()) + "\n")
        p.stdin.flush()
        self.assertIn("result", json.loads(p.stdout.readline()))
        (self.root / "alice").write_text("bob")
        out, err = p.communicate(json.dumps(self.call("rm", {"name": "mine"})) + "\n", timeout=10)
        self.assertEqual(p.returncode, 0, err)
        self.assertFalse(json.loads(out)["result"]["isError"])
        self.assertFalse(self.vm.exists())
        (self.root / "alice").chmod(0o644)
        for path in ("alice", "absent"):
            p = self.start(owner=path)
            out, err = p.communicate(json.dumps(discover()) + "\n", timeout=10)
            self.assertNotEqual(p.returncode, 0)
            self.assertEqual(out, "")

    def test_create_with_scoped_refs(self):
        # Same disposable provider boundary as tests/microvm-secrets.py.
        shell = Path(self.env["REAL_CLI"]).read_text()
        helper = re.search(r" -I (\S*microvm-secrets\.py) ", shell)[1]
        driver = self.root / "provider.py"
        driver.write_text("import os, runpy\n" + f"main = runpy.run_path({helper!r})['main']\n" +
                          f"main.__globals__.update(HOST_ROOT={str(self.root)!r}, HOST_UID=os.getuid())\nmain()\n")
        cli = self.root / "vm"
        cli.write_text(shell.replace(" -I " + helper + " ", " -I " + shlex.quote(str(driver)) + " "))
        cli.chmod(0o700)
        self.env["REAL_CLI"] = str(cli)
        policy = self.root / "etc/nixarchy/microvm-secret-providers.json"
        policy.parent.mkdir(parents=True)
        policy.write_text(json.dumps({"agenixRoots": ["/fixtures"]}))
        src = self.root / "fixtures/key"
        src.parent.mkdir()
        src.write_bytes(b"synthetic private value")
        ref = {"name": "create", "source": "agenix", "ref": "/fixtures/key"}
        for name, refs in (("good", [ref]), ("partial", [ref, {**ref, "name": "B", "ref": "/outside"}])):
            r = self.exchange(self.call("create", {"name": name, "template": "shell", "credentials": refs}))[0]
            self.assertEqual(r["result"]["isError"], name == "partial", r)
            self.assertNotIn("synthetic private value", str(r))
        self.assertEqual((self.vm.parent / "good/secrets/create").read_bytes(), src.read_bytes())
        self.assertFalse((self.vm.parent / "partial").exists())
        self.assertFalse(list(self.vm.parent.glob(".create.*")))

    def test_create_clone_needs_the_setting(self):
        # Off on this host: not offered and not made (#2377).
        self.assertNotIn("nixarchy-clone", str(self.exchange(self.call("templates", {}))[0]["result"]))
        r = self.exchange(self.call("create", {"name": "twin", "template": "nixarchy-clone"}))[0]
        self.assertTrue(r["result"]["isError"], r)
        self.assertIn("programs.ai-mirror.testDesktop.enable", str(r))
        setting = Path(self.env["XDG_CONFIG_HOME"], "ai-mirror/test-desktop.json")
        setting.parent.mkdir(parents=True)
        setting.write_text('{"chromeProfile": "Default", "extraLogins": []}')
        self.assertIn("nixarchy-clone", str(self.exchange(self.call("templates", {}))[0]["result"]))
        r = self.exchange(self.call("create", {"name": "twin", "template": "nixarchy-clone"}))[0]
        self.assertFalse(r["result"]["isError"], r)
        text = r["result"]["content"][0]["text"]
        self.assertIn("'twin' is a nixarchy-clone", text)
        self.assertIn("stays valid after it stops", text)
        self.assertIn("nixarchy vm mcp-connect twin", text)
        self.assertNotIn("nixarchy-clone", self.exchange(
            self.call("create", {"name": "plain", "template": "shell"}))[0]["result"]["content"][0]["text"])

    def race(self, verb, replace):
        (self.root / "pause").touch()
        p = self.start()
        p.stdin.write(json.dumps(self.call(verb, {"name": "mine"})) + "\n")
        p.stdin.flush()
        until(lambda: (self.root / "at-action").exists())
        original = (self.vm / "instance").read_text()
        if replace:
            subprocess.run([self.env["REAL_CLI"], "rm", "mine"], env=self.env, capture_output=True, check=True, timeout=10)
            self.create()
            self.assertNotEqual(original, (self.vm / "instance").read_text())
        else:
            (self.vm / "owner").write_text("bob")
        (self.root / "resume").touch()
        out, err = p.communicate(timeout=10)
        self.assertEqual(p.returncode, 0, err)
        self.assertTrue(json.loads(out)["result"]["isError"], out)
        self.assertTrue(self.vm.is_dir())
        self.assertFalse((self.root / "HOME/stopped").exists())
        self.assertIn(["--owned-action", verb, "mine", original], self.calls())

    def test_replaced_rm(self):
        self.race("rm", True)

    def test_replaced_stop(self):
        self.race("stop", True)

    def test_replaced_while_stop_waits_for_launch(self):
        # Emulate the detached launcher's directory gate. Revocation marks the
        # point after authorization at which stop must let go of lifecycle.
        generation = self.vm / ".generation"
        generation.write_text("starting")
        fd = os.open(self.vm, os.O_DIRECTORY)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX)
            p = self.start()
            p.stdin.write(json.dumps(self.call("stop", {"name": "mine"})) + "\n")
            p.stdin.flush()
            until(lambda: generation.read_text() == "stopped\n")
            subprocess.run([self.env["REAL_CLI"], "rm", "mine"], env=self.env, capture_output=True, check=True, timeout=10)
            self.create()
        finally:
            os.close(fd)
        out, err = p.communicate(timeout=10)
        self.assertEqual(p.returncode, 0, err)
        self.assertIn("VM instance changed", json.loads(out)["result"]["content"][0]["text"])
        self.assertTrue(self.vm.is_dir())
        self.assertFalse((self.root / "HOME/stopped").exists())

    def test_changed_owner_at_action(self):
        self.race("rm", False)


if __name__ == "__main__":
    if sys.argv[1:2] == ["record"]:
        sys.exit(record(sys.argv[2:]))
    unittest.main()
