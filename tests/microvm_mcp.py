"""Stdio protocol tests for pkgs/microvm_mcp.py (plan 2026-12-01-2030-microvm-mcp, step 1).

Run: python3 -I tests/microvm_mcp.py
MICROVM_MCP_SERVER=<path> tests another copy of the server (used for break proofs).
Each case starts a fresh server in an empty cwd with an empty environment.
"""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SERVER = os.environ.get("MICROVM_MCP_SERVER") or str(Path(__file__).resolve().parent.parent / "pkgs" / "microvm_mcp.py")
M = "io.modelcontextprotocol/"
META = {M + "protocolVersion": "2026-07-28", M + "clientInfo": {"name": "t", "version": "1"}, M + "clientCapabilities": {}}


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
        import importlib.util
        spec = importlib.util.spec_from_file_location("microvm_mcp_under_test", SERVER)
        assert spec and spec.loader
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        a, b = mod.Connection(), mod.Connection()
        self.assertIn("result", a.handle(req(1, "initialize", {"protocolVersion": "2025-11-25"})))
        self.assertEqual(b.handle(req(1, "server/discover"))["error"]["code"], -32602)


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


if __name__ == "__main__":
    unittest.main()
