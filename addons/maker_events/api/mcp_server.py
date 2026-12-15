#!/usr/bin/env python3
"""MakerEvents MCP server — exposes the MakerEvents Agent API to AI agents.

Speaks the Model Context Protocol (JSON-RPC 2.0 over stdio) and forwards
tool calls to the MakerEvents JSON-lines bridge running inside Godot.

Zero dependencies: uses only the Python standard library. Each tool call
spawns a fresh headless Godot with the bridge (stateless per call, like a
CLI), so no daemon or port is needed and the project is never left running.

Setup (any MCP client, e.g. Claude Desktop / Cursor / an agent sandbox):
    {"mcpServers": {"makerevents": {
        "command": "python3",
        "args": ["/abs/path/to/addons/maker_events/api/mcp_server.py", "--project", "/abs/path/to/project"]
    }}}

The project dir must be a Godot project with the MakerEvents addon. Point
--godot at the Godot binary when it is not on PATH.

Tools provided (one per bridge method, see docs/MCP.md for full schemas):
    get_status, list_scenes, get_scene, list_commands, list_conditions,
    list_globals, upsert_global, delete_global, list_common_events,
    create_common_event, create_event, list_timelines, read_timeline,
    write_timeline, validate_scene, get_state
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys

# --- MCP protocol constants -------------------------------------------------
PROTOCOL_VERSION = "2025-06-18"

TOOL_DEFINITIONS = [
    {
        "name": "get_status",
        "description": "MakerEvents project snapshot: addon version, Godot version, "
                       "which dialogue addons are installed (Dialogic 2 / Dialogue Manager), "
                       "resolved dialogue provider, default handlers flag and key paths.",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "list_scenes",
        "description": "Every scene in the project that contains MEEvent nodes, "
                       "with each event's node name, event_id and page count.",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "get_scene",
        "description": "One scene in depth: all its MEEvent nodes with pages, triggers, "
                       "conditions and per-command summaries.",
        "inputSchema": {
            "type": "object",
            "properties": {"path": {"type": "string", "description": "Scene path, e.g. res://examples/main.tscn"}},
            "required": ["path"],
        },
    },
    {
        "name": "list_commands",
        "description": "Installed event command types with their parameters and defaults — "
                       "use this before create_common_event or when editing command lists.",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "list_conditions",
        "description": "Installed page condition types (switch / self switch / variable / method) "
                       "with their parameters and defaults.",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "list_globals",
        "description": "The global switch/variable database: declared names plus current "
                       "runtime values.",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "upsert_global",
        "description": "Register a switch or variable in the database (idempotent) and "
                       "optionally set its value. kind: 'switch' (bool) or 'variable' (int).",
        "inputSchema": {
            "type": "object",
            "properties": {
                "kind": {"type": "string", "enum": ["switch", "variable"]},
                "name": {"type": "string"},
                "value": {},
            },
            "required": ["kind", "name"],
        },
    },
    {
        "name": "delete_global",
        "description": "Remove a switch or variable name from the database.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "kind": {"type": "string", "enum": ["switch", "variable"]},
                "name": {"type": "string"},
            },
            "required": ["kind", "name"],
        },
    },
    {
        "name": "list_common_events",
        "description": "Reusable common events (RPG Maker style) with their command summaries.",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "create_common_event",
        "description": "Create a common event from a command spec list. Example commands param: "
                       "[{\"class\": \"MEShowTimelineCommand\", \"parameters\": {\"timeline_path\": \"res://dialogic/timelines/hello.dtl\"}}] "
                       "— class names come from list_commands.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "name": {"type": "string"},
                "trigger": {"type": "string", "enum": ["Action Button", "Player Touch", "Autorun", "Parallel Process", "None"]},
                "commands": {"type": "array", "items": {"type": "object"}},
            },
            "required": ["name"],
        },
    },
    {
        "name": "create_event",
        "description": "Add a new MEEvent node to a scene and save it. position is optional "
                       "{x, y} in pixels. event_id is generated when omitted.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "scene_path": {"type": "string"},
                "event_id": {"type": "string"},
                "position": {"type": "object", "properties": {"x": {"type": "number"}, "y": {"type": "number"}}},
            },
            "required": ["scene_path"],
        },
    },
    {
        "name": "list_timelines",
        "description": "Dialogic timeline (.dtl) files in the project.",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "read_timeline",
        "description": "Read the text of a timeline / dialogue file.",
        "inputSchema": {
            "type": "object",
            "properties": {"path": {"type": "string"}},
            "required": ["path"],
        },
    },
    {
        "name": "write_timeline",
        "description": "Write a timeline / dialogue file (.dtl for Dialogic, .txt for the "
                       "built-in text box, .dialogue for Dialogue Manager). Creates directories as needed.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "path": {"type": "string"},
                "text": {"type": "string"},
            },
            "required": ["path", "text"],
        },
    },
    {
        "name": "validate_scene",
        "description": "Lint a scene's events: empty event_ids, null pages/commands/conditions, "
                       "autorun or parallel pages that may loop forever.",
        "inputSchema": {
            "type": "object",
            "properties": {"path": {"type": "string"}},
            "required": ["path"],
        },
    },
    {
        "name": "get_state",
        "description": "Current runtime switch/variable values inside the bridge session "
                       "(useful for tests; a fresh session starts empty).",
        "inputSchema": {"type": "object", "properties": {}},
    },
]

# Bridge method for each MCP tool name (1:1 here, but kept explicit so the
# layers can diverge).
TOOL_TO_BRIDGE = {tool["name"]: tool["name"] for tool in TOOL_DEFINITIONS}


# --- Godot bridge client ----------------------------------------------------

class BridgeError(Exception):
    """The bridge could not be started or answered with an error."""


def find_godot(explicit: str | None) -> str:
    if explicit:
        if not (os.path.isfile(explicit) and os.access(explicit, os.X_OK)):
            raise BridgeError(f"godot binary not found or not executable: {explicit}")
        return explicit
    found = shutil.which("godot") or shutil.which("godot4")
    if not found:
        raise BridgeError(
            "godot binary not found on PATH — pass it explicitly with --godot.")
    return found


def call_bridge(godot: str, project: str, method: str, params: dict, timeout: float = 120.0) -> dict:
    """Run one bridge request in a fresh headless Godot and return the result.

    The request and a trailing 'shutdown' travel through the same closed pipe,
    so the Godot process serves exactly one call and exits cleanly — no
    daemon, no shared state, exactly like a CLI invocation.
    """
    script = os.path.join(project, "addons", "maker_events", "api", "me_mcp_bridge.gd")
    if not os.path.isfile(script):
        raise BridgeError(f"bridge script not found at {script} — is MakerEvents installed?")
    request = json.dumps({"id": "mcp", "method": method, "params": params}) + "\n"
    shutdown = json.dumps({"id": "bye", "method": "shutdown"}) + "\n"
    try:
        proc = subprocess.run(
            [godot, "--headless", "--path", project, "--script", "res://addons/maker_events/api/me_mcp_bridge.gd"],
            input=request + shutdown,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired as exc:
        raise BridgeError(f"bridge call '{method}' timed out after {timeout}s") from exc

    # stdout carries the engine banner plus our JSON lines; keep JSON only.
    response = None
    for line in proc.stdout.splitlines():
        line = line.strip()
        if not line.startswith("{"):
            continue
        try:
            payload = json.loads(line)
        except json.JSONDecodeError:
            continue
        if payload.get("id") == "mcp" or "result" in payload or "error" in payload:
            response = payload
            break
    if response is None:
        detail = (proc.stderr or proc.stdout or "")[-2000:]
        raise BridgeError(f"bridge produced no JSON response for '{method}'. Output tail: {detail}")
    if not response.get("ok", False):
        raise BridgeError(str(response.get("error") or "unknown bridge error"))
    return response.get("result") or {}


# --- MCP server (JSON-RPC 2.0 over stdio) -----------------------------------

def rpc_result(req_id, result):
    return {"jsonrpc": "2.0", "id": req_id, "result": result}


def rpc_error(req_id, code, message):
    return {"jsonrpc": "2.0", "id": req_id, "error": {"code": code, "message": message}}


def handle_request(raw: str, godot: str, project: str) -> dict:
    try:
        req = json.loads(raw)
    except json.JSONDecodeError:
        return rpc_error(None, -32700, "Parse error")
    if not isinstance(req, dict) or "method" not in req:
        return rpc_error(req.get("id") if isinstance(req, dict) else None, -32600, "Invalid Request")

    req_id = req.get("id")
    method = req["method"]
    params = req.get("params") or {}

    if method == "initialize":
        return rpc_result(req_id, {
            "protocolVersion": PROTOCOL_VERSION,
            "capabilities": {"tools": {}},
            "serverInfo": {"name": "makerevents", "version": "1.2.0"},
        })
    if method == "notifications/initialized":
        return rpc_result(req_id, {})  # notification; reply is ignored anyway
    if method == "ping":
        return rpc_result(req_id, {})
    if method == "tools/list":
        return rpc_result(req_id, {"tools": TOOL_DEFINITIONS})
    if method == "tools/call":
        name = params.get("name")
        if name not in TOOL_TO_BRIDGE:
            return rpc_error(req_id, -32602, f"Unknown tool: {name}")
        arguments = params.get("arguments") or {}
        try:
            result = call_bridge(godot, project, TOOL_TO_BRIDGE[name], arguments)
        except BridgeError as exc:
            # Tool ran but the project rejected it: report as tool result text,
            # not as a protocol error, so the agent can read the reason.
            return rpc_result(req_id, {
                "content": [{"type": "text", "text": f"MakerEvents error: {exc}"}],
                "isError": True,
            })
        return rpc_result(req_id, {
            "content": [{"type": "text", "text": json.dumps(result, ensure_ascii=False, indent=2, default=str)}],
        })
    return rpc_error(req_id, -32601, f"Method not found: {method}")


def main() -> int:
    parser = argparse.ArgumentParser(description="MakerEvents MCP server")
    parser.add_argument("--project", required=True, help="Godot project root (absolute path)")
    parser.add_argument("--godot", default=None, help="Godot binary (defaults to $PATH lookup)")
    args = parser.parse_args()

    project = os.path.abspath(args.project)
    if not os.path.isdir(os.path.join(project, "addons", "maker_events")):
        print("MakerEvents MCP: project does not contain addons/maker_events", file=sys.stderr)
        return 1

    for raw in sys.stdin:
        raw = raw.strip()
        if not raw:
            continue
        response = handle_request(raw, args.godot and os.path.abspath(args.godot) or find_godot(args.godot), project)
        if response is not None:
            sys.stdout.write(json.dumps(response, ensure_ascii=False, default=str) + "\n")
            sys.stdout.flush()
    return 0


if __name__ == "__main__":
    sys.exit(main())
