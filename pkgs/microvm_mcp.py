"""Local stdio adapter for the nixarchy VM CLI."""

import argparse
import base64
import json
import os
import re
import subprocess
import sys
import tempfile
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


def obj(fields, *required):
    return {"type": "object", "properties": fields, "required": list(required), "additionalProperties": False}


def array(items, **limits):
    return {"type": "array", "items": items, **limits}


STRING = {"type": "string", "pattern": "^[^\\x00]*$"}
TEXT = {**STRING, "minLength": 1}
NAME = {"type": "string", "pattern": "^[a-zA-Z][a-zA-Z0-9_-]*$"}
CREDENTIAL = obj({"name": {"type": "string", "pattern": "^[a-zA-Z_][a-zA-Z0-9_]*$"},
                  "source": {"type": "string", "enum": ["op", "agenix"]}, "ref": TEXT}, "name", "source", "ref")
SCHEMAS = {
    "templates": obj({}), "list": obj({}),
    "create": obj({"name": {**NAME, "maxLength": 40}, "template": TEXT, "worktree": TEXT,
                   "shares": array(TEXT, maxItems=4), "credentials": array(CREDENTIAL)}, "name", "template"),
    "run": obj({"name": NAME, "forwarding": array({"type": "string", "enum": ["ssh", "gpg"]}, uniqueItems=True)}, "name"),
    "wait_ready": obj({"name": NAME, "timeout": {"type": "integer", "minimum": 1}}, "name"),
    "exec": obj({"name": NAME, "argv": {**array(STRING, minItems=1), "prefixItems": [TEXT]}}, "name", "argv"),
    "stop": obj({"name": NAME}, "name"), "rm": obj({"name": NAME}, "name"),
}


def valid(value, schema):
    kind = schema["type"]
    if kind == "object":
        fields = schema["properties"]
        return (isinstance(value, dict) and value.keys() <= fields.keys() and value.keys() >= set(schema["required"])
                and all(valid(item, fields[key]) for key, item in value.items()))
    if kind == "array":
        if not isinstance(value, list) or not schema.get("minItems", 0) <= len(value) <= schema.get("maxItems", len(value)):
            return False
        prefix = schema.get("prefixItems", [])
        return (all(valid(item, prefix[i] if i < len(prefix) else schema["items"]) for i, item in enumerate(value))
                and (not schema.get("uniqueItems") or len(set(value)) == len(value)))
    if kind == "integer":
        return type(value) is int and value >= schema["minimum"]
    return (isinstance(value, str) and not re.search(r"[\x00\ud800-\udfff]", value)
            and schema.get("minLength", 0) <= len(value) <= schema.get("maxLength", len(value))
            and ("enum" not in schema or value in schema["enum"])
            and ("pattern" not in schema or re.fullmatch(schema["pattern"], value) is not None))


def result_record(raw):
    # The producer writes exactly one newline-terminated record on the separate fd.
    if raw.endswith(b"\n") and raw.count(b"\n") == 1:
        try:
            pairs = json.loads(raw, object_pairs_hook=list)
            if isinstance(pairs, list) and len(pairs) == 2 and raw.lstrip().startswith(b"{"):
                record = dict(pairs)
                if (record.keys() == {"kind", "code"} and record["kind"] == "exit"
                        and type(record["code"]) is int and 0 <= record["code"] <= 255):
                    return record
                if (record.keys() == {"kind", "outcome"} and record["kind"] == "transport"
                        and record["outcome"] in ("unknown", "not-started")):
                    return record
        except (ValueError, TypeError):
            pass
    return {"kind": "unconfirmed"}


class VmTools:
    def __init__(self, cli, owner_path):
        if not os.path.isabs(cli) or not os.path.isabs(owner_path):
            raise ValueError("absolute CLI and owner paths required")
        self.cli = cli
        self.env = os.environ.copy()
        owner = json.loads(self.run("--read-owner", owner_path, check=True).stdout)
        if not valid(owner, TEXT) or "\n" in owner or "\r" in owner:
            raise ValueError("invalid launcher owner")
        self.env["NIXARCHY_VM_MCP_OWNER"] = owner

    def run(self, *args, **options):
        return subprocess.run([self.cli, *args], stdin=subprocess.DEVNULL, capture_output=True, env=self.env, **options)

    def call(self, tool, args):
        name = args.get("name")
        if tool == "exec":
            with tempfile.TemporaryFile() as stream:
                fd = stream.fileno()
                proc = self.run("exec", name, "--result-fd", str(fd), "--", *args["argv"], pass_fds=(fd,))
                stream.seek(0)
                raw = stream.read(1025)
                record = result_record(raw) if len(raw) <= 1024 else {"kind": "unconfirmed"}
            body = {"result": record, "stdoutBase64": base64.b64encode(proc.stdout).decode("ascii"),
                    "stderrBase64": base64.b64encode(proc.stderr).decode("ascii")}
            return body, proc.returncode != 0 or record != {"kind": "exit", "code": 0}
        if tool in ("templates", "list"):
            command = [tool, "--json"]
        elif tool == "create":
            command = ["create", name, "--template", args["template"], "--owner", self.env["NIXARCHY_VM_MCP_OWNER"]]
            if "worktree" in args:
                command.extend(["--worktree", args["worktree"]])
            for share in args.get("shares", []):
                command.extend(["--share", share])
            refs = []
            for credential in args.get("credentials", []):
                refs.extend([credential["name"], "--" + credential["source"], credential["ref"]])
            if refs:
                command = ["--create-with-refs", *refs, "--", *command]
        elif tool == "run":
            command = ["run", "--detach", *["--" + x + "-agent" for x in args.get("forwarding", [])], name]
        elif tool == "wait_ready":
            command = ["wait-ready", name]
            if "timeout" in args:
                command.extend(["--timeout", str(args["timeout"])])
        else:
            snapshot = self.run("--owned-snapshot", name, check=True).stdout
            if not re.fullmatch(rb"[0-9a-f]{32}\n", snapshot):
                raise ValueError("invalid VM instance")
            command = ["--owned-action", tool, name, snapshot[:-1].decode("ascii")]
        proc = self.run(*command, check=True)
        if tool in ("templates", "list"):
            return json.loads(proc.stdout), False
        return proc.stdout.decode("utf-8", errors="replace"), False

    def request(self, method, params):
        if not isinstance(params, dict):
            raise RpcError(INVALID_PARAMS, "Expected tool parameters")
        if method == "tools/list":
            return {"tools": [{"name": name, "inputSchema": schema} for name, schema in SCHEMAS.items()]}
        tool, args = params.get("name"), params.get("arguments", {})
        if (params.keys() - {"name", "arguments", "_meta"} or not isinstance(tool, str)
                or tool not in SCHEMAS or not valid(args, SCHEMAS[tool])):
            raise RpcError(INVALID_PARAMS, "Invalid tool name or arguments")
        try:
            body, failed = self.call(tool, args)
        except subprocess.CalledProcessError as exc:
            body = {"exitCode": exc.returncode, "stderr": exc.stderr.decode(errors="replace"),
                    "stdout": exc.stdout.decode(errors="replace")}
            failed = True
        except (OSError, ValueError) as exc:
            body, failed = str(exc), True
        return {"content": [{"type": "text", "text": body if isinstance(body, str) else json.dumps(body)}],
                "isError": failed}


class Connection:
    """One stdio session. `legacy` is per connection, never shared with a fresh one."""

    def __init__(self, tools=None):
        self.tools = tools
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
        capabilities = {"tools": {}} if self.tools else {}
        if method == "initialize":
            if not isinstance(params, dict) or not isinstance(params.get("protocolVersion"), str):
                raise RpcError(INVALID_PARAMS, "initialize requires params.protocolVersion")
            self.legacy = True
            return {"protocolVersion": LEGACY, "capabilities": capabilities, "serverInfo": SERVER_INFO}
        if not self.legacy:
            check_meta(params)
        metadata = {} if self.legacy else {"_meta": {META + "serverInfo": SERVER_INFO}}
        if self.tools and method in ("tools/list", "tools/call"):
            result = self.tools.request(method, {} if params is None else params)
            if not self.legacy:
                result.update(resultType="complete", ttlMs=0, cacheScope="private", **metadata)
            return result
        if self.legacy:  # 2025-11-25 requests carry no _meta
            if method == "ping":
                return {}
            raise RpcError(METHOD_NOT_FOUND, "Method not found")
        if method == "ping":
            return metadata
        if method == "server/discover":
            return {
                "resultType": "complete",
                "supportedVersions": SUPPORTED,
                "capabilities": capabilities,  # advertise as handlers land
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


def serve(stdin, stdout, tools=None):
    """stdin/stdout are binary streams. Returns when stdin closes."""
    conn = Connection(tools)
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
    parser = argparse.ArgumentParser()
    parser.add_argument("--cli")
    parser.add_argument("--owner-file")
    args = parser.parse_args()
    if bool(args.cli) != bool(args.owner_file):
        parser.error("--cli and --owner-file must be supplied together")
    try:
        tools = VmTools(args.cli, args.owner_file) if args.cli else None
    except (ValueError, OSError, subprocess.CalledProcessError):
        parser.exit(1, "Invalid VM launcher configuration\n")
    return serve(sys.stdin.buffer, sys.stdout.buffer, tools)


if __name__ == "__main__":
    sys.exit(main())
