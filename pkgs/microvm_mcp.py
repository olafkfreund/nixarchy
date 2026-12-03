"""Newline-delimited JSON-RPC stdio server for `nixarchy vm mcp`: protocol negotiation only.

Step 1 of plan/2026-12-01-2030-microvm-mcp.md. No tools, resources or VM access yet.
stdout carries complete protocol messages and nothing else; diagnostics go to stderr.
Spec: https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning
      https://modelcontextprotocol.io/seps/2575-stateless-protocol
      https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle
"""

import json
import sys
import traceback

MODERN = "2026-07-28"
LEGACY = "2025-11-25"
SUPPORTED = [MODERN, LEGACY]
SERVER_INFO = {"name": "nixarchy-microvm", "version": "0.1.0"}
META = "io.modelcontextprotocol/"

PARSE_ERROR, INVALID_REQUEST, METHOD_NOT_FOUND = -32700, -32600, -32601
INVALID_PARAMS, INTERNAL_ERROR, UNSUPPORTED_VERSION = -32602, -32603, -32022


class RpcError(Exception):
    def __init__(self, code, message, data=None):
        self.code, self.message, self.data = code, message, data


def reject_constant(name):
    raise ValueError(name)  # NaN/Infinity are not JSON


class Connection:
    """One stdio session. `legacy` is per connection, never shared with a fresh one."""

    def __init__(self):
        self.legacy = False

    def handle(self, msg):
        """Return the response dict for a request, or None for a notification."""
        if not isinstance(msg, dict) or msg.get("jsonrpc") != "2.0" or not isinstance(msg.get("method"), str):
            raise RpcError(INVALID_REQUEST, "Invalid Request")
        if "id" not in msg:
            return None  # notifications are never answered, whatever they contain
        rid = msg["id"]
        if isinstance(rid, bool) or not isinstance(rid, (str, int)):
            raise RpcError(INVALID_REQUEST, "Invalid Request")
        try:
            return {"jsonrpc": "2.0", "id": rid, "result": self.request(msg["method"], msg.get("params"))}
        except RpcError as e:
            return error(rid, e)
        except Exception:
            traceback.print_exc(file=sys.stderr)
            return error(rid, RpcError(INTERNAL_ERROR, "Internal error"))

    def request(self, method, params):
        if method == "initialize":
            if not isinstance(params, dict) or not isinstance(params.get("protocolVersion"), str):
                raise RpcError(INVALID_PARAMS, "initialize requires params.protocolVersion")
            self.legacy = True
            return {"protocolVersion": LEGACY, "capabilities": {}, "serverInfo": SERVER_INFO}
        if self.legacy:  # 2025-11-25 requests carry no _meta
            if method == "ping":
                return {}
            raise RpcError(METHOD_NOT_FOUND, "Method not found")
        check_meta(params)
        metadata = {"_meta": {META + "serverInfo": SERVER_INFO}}
        if method == "ping":
            return metadata
        if method == "server/discover":
            return {
                "resultType": "complete",
                "supportedVersions": SUPPORTED,
                "capabilities": {},  # advertise as handlers land
                **metadata,
                "ttlMs": 0,
                "cacheScope": "private",
            }
        raise RpcError(METHOD_NOT_FOUND, "Method not found")


def check_meta(params):
    """Validate the 2026-07-28 per-request metadata. Version is checked before capabilities."""
    meta = params.get("_meta") if isinstance(params, dict) else None
    if not isinstance(meta, dict):
        raise RpcError(INVALID_PARAMS, "params._meta is required")
    version = meta.get(META + "protocolVersion")
    if not isinstance(version, str):
        raise RpcError(INVALID_PARAMS, f"_meta {META}protocolVersion is required")
    if version != MODERN:
        raise RpcError(UNSUPPORTED_VERSION, "Unsupported protocol version",
                       {"supported": SUPPORTED, "requested": version})
    if not isinstance(meta.get(META + "clientCapabilities"), dict):
        raise RpcError(INVALID_PARAMS, f"_meta {META}clientCapabilities is required")
    if META + "clientInfo" in meta:
        info = meta[META + "clientInfo"]
        if not isinstance(info, dict) or any(not isinstance(info.get(field), str) for field in ("name", "version")):
            raise RpcError(INVALID_PARAMS, f"Invalid _meta {META}clientInfo")


def error(rid, e):
    body = {"code": e.code, "message": e.message}
    if e.data is not None:
        body["data"] = e.data
    return {"jsonrpc": "2.0", "id": rid, "error": body}


def serve(stdin, stdout):
    """stdin/stdout are binary streams. Returns when stdin closes."""
    conn = Connection()
    for line in stdin:
        try:
            msg = json.loads(line.decode("utf-8"), parse_constant=reject_constant)
        except ValueError:  # includes UnicodeDecodeError and JSONDecodeError
            reply = error(None, RpcError(PARSE_ERROR, "Parse error"))
        else:
            try:
                reply = conn.handle(msg)
            except RpcError as e:
                reply = error(None, e)
        if reply is not None:
            stdout.write(json.dumps(reply).encode("ascii") + b"\n")  # ascii-escaped: no raw newline
            stdout.flush()
    return 0


def main():
    return serve(sys.stdin.buffer, sys.stdout.buffer)


if __name__ == "__main__":
    sys.exit(main())
