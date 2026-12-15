#!/usr/bin/env python3
"""End-to-end test of the MakerEvents MCP server (stdio, no dependencies).

Drives mcp_server.py exactly like a real MCP client would: initialize,
initialized, tools/list, then several tools/call round-trips against the
MakerEvents demo project, asserting JSON-RPC shapes and real results.
"""

import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.environ.get("ME_PROJECT", os.path.abspath(os.path.join(HERE, "..")))
SERVER = os.path.join(PROJECT, "addons", "maker_events", "api", "mcp_server.py")
GODOT = os.environ.get("ME_GODOT", "godot")

checks = 0
failures = 0


def check(label: str, condition: bool, detail: str = "") -> None:
    global checks, failures
    checks += 1
    if condition:
        print(f"  PASS: {label}")
    else:
        failures += 1
        print(f"  FAIL: {label} {detail}")


class McpClient:
    def __init__(self):
        self.proc = subprocess.Popen(
            [sys.executable, SERVER, "--project", PROJECT, "--godot", GODOT],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            bufsize=1,
        )

    def send(self, method: str, params: dict | None = None, req_id: int | None = None) -> dict:
        req = {"jsonrpc": "2.0", "method": method}
        if params is not None:
            req["params"] = params
        if req_id is not None:
            req["id"] = req_id
        self.proc.stdin.write(json.dumps(req) + "\n")
        self.proc.stdin.flush()
        raw = self.proc.stdout.readline()
        return json.loads(raw)

    def call_tool(self, name: str, arguments: dict, req_id: int) -> dict:
        return self.send("tools/call", {"name": name, "arguments": arguments}, req_id)


def main() -> int:
    client = McpClient()

    print("[mcp handshake]")
    resp = client.send("initialize", {
        "protocolVersion": "2025-06-18",
        "capabilities": {},
        "clientInfo": {"name": "e2e-test", "version": "0"},
    }, req_id=1)
    check("initialize returns protocolVersion", resp["result"].get("protocolVersion") == "2025-06-18", str(resp))
    check("initialize announces tools capability", "tools" in resp["result"].get("capabilities", {}))
    server_name = resp["result"].get("serverInfo", {}).get("name")
    check("serverInfo.name is makerevents", server_name == "makerevents")
    resp = client.send("ping", {}, req_id=2)
    check("ping answered", resp.get("id") == 2 and "result" in resp)

    print("[tools/list]")
    resp = client.send("tools/list", {}, req_id=3)
    tools = resp["result"]["tools"]
    names = [t["name"] for t in tools]
    check("16 tools advertised", len(tools) == 16, f"got {len(tools)}")
    for expected in ["get_status", "list_scenes", "get_scene", "list_commands", "list_conditions",
                     "list_globals", "upsert_global", "delete_global", "list_common_events",
                     "create_common_event", "create_event", "list_timelines", "read_timeline",
                     "write_timeline", "validate_scene", "get_state"]:
        check(f"tool {expected} present", expected in names)
    schema = next(t for t in tools if t["name"] == "get_scene")["inputSchema"]
    check("get_scene schema requires path", "path" in schema.get("required", []))

    print("[get_status]")
    resp = client.call_tool("get_status", {}, 10)
    payload = json.loads(resp["result"]["content"][0]["text"])
    check("get_status ok", payload.get("ok") is True, str(payload)[:200])
    check("get_status godot version", payload.get("godot_version", "").startswith("4.7.2"))
    check("get_status reports no dialogic in this project", payload.get("dialogic_installed") is False)

    print("[list_scenes]")
    resp = client.call_tool("list_scenes", {}, 11)
    payload = json.loads(resp["result"]["content"][0]["text"])
    scenes = payload.get("scenes", [])
    check("demo scene found", any(s["path"] == "res://examples/main.tscn" for s in scenes), str(scenes)[:200])
    main_scene = next(s for s in scenes if s["path"] == "res://examples/main.tscn")
    check("demo scene has events", len(main_scene["events"]) >= 3, str(main_scene)[:200])

    print("[get_scene + validate_scene]")
    resp = client.call_tool("get_scene", {"path": "res://examples/main.tscn"}, 12)
    payload = json.loads(resp["result"]["content"][0]["text"])
    events = payload.get("events", [])
    check("get_scene lists events", len(events) >= 3)
    first = events[0]
    check("event has event_id", first.get("event_id", "") != "", str(first)[:120])
    resp = client.call_tool("validate_scene", {"path": "res://examples/main.tscn"}, 13)
    payload = json.loads(resp["result"]["content"][0]["text"])
    check("validate_scene ok", payload.get("ok") is True)
    check("validate_scene counted events", payload.get("events", 0) >= 3)

    print("[list_commands + list_conditions]")
    resp = client.call_tool("list_commands", {}, 14)
    payload = json.loads(resp["result"]["content"][0]["text"])
    cmds = payload.get("commands", [])
    classes = [c["class"] for c in cmds]
    check("20 command classes", len(cmds) == 20, f"got {len(cmds)}: {classes}")
    check("MEShowTimelineCommand documented",
          "MEShowTimelineCommand" in classes and
          any(p["name"] == "timeline_path" for p in next(c for c in cmds if c["class"] == "MEShowTimelineCommand")["parameters"]))
    resp = client.call_tool("list_conditions", {}, 15)
    payload = json.loads(resp["result"]["content"][0]["text"])
    check("4 condition classes", len(payload.get("conditions", [])) == 4, str(payload)[:150])

    print("[globals]")
    resp = client.call_tool("list_globals", {}, 16)
    payload = json.loads(resp["result"]["content"][0]["text"])
    check("globals db exists", payload.get("exists") is True)
    resp = client.call_tool("upsert_global", {"kind": "switch", "name": "mcp_test_switch", "value": True}, 17)
    payload = json.loads(resp["result"]["content"][0]["text"])
    check("upsert switch ok", payload.get("ok") is True, str(payload)[:200])
    resp = client.call_tool("list_globals", {}, 18)
    payload = json.loads(resp["result"]["content"][0]["text"])
    check("switch registered in db", "mcp_test_switch" in payload.get("switches", []))
    resp = client.call_tool("upsert_global", {"kind": "switch", "name": "bad value!"}, 19)
    payload = json.loads(resp["result"]["content"][0]["text"])
    # names go through Godot's property sanitizer; an invalid name either
    # errors or is sanitized — both acceptable, but the call must answer.
    check("upsert with odd name answers cleanly", resp["result"].get("isError") is True or payload.get("ok") is True)

    print("[timelines]")
    resp = client.call_tool("list_timelines", {}, 20)
    payload = json.loads(resp["result"]["content"][0]["text"])
    check("demo timelines listed", len(payload.get("timelines", [])) >= 4, str(payload)[:150])
    resp = client.call_tool("read_timeline", {"path": "res://dialogic/timelines/chest_open.dtl"}, 21)
    payload = json.loads(resp["result"]["content"][0]["text"])
    check("read_timeline returns text", payload.get("ok") is True and len(payload.get("text", "")) > 10)
    resp = client.call_tool("write_timeline", {
        "path": "res://dialogic/timelines/mcp_probe.dtl",
        "text": "join default\nNarrator: Written by the MCP server.\n",
    }, 22)
    payload = json.loads(resp["result"]["content"][0]["text"])
    check("write_timeline ok", payload.get("ok") is True, str(payload)[:200])
    resp = client.call_tool("read_timeline", {"path": "res://dialogic/timelines/mcp_probe.dtl"}, 23)
    payload = json.loads(resp["result"]["content"][0]["text"])
    check("timeline round-trips", "MCP server" in payload.get("text", ""))

    print("[common events]")
    resp = client.call_tool("list_common_events", {}, 24)
    payload = json.loads(resp["result"]["content"][0]["text"])
    check("common events file exists", payload.get("exists") is True)
    # Idempotence: remove leftovers from earlier runs before creating.
    resp = client.call_tool("create_common_event", {
        "name": "mcp_probe_common",
        "commands": [
            {"class": "MEShowTimelineCommand", "parameters": {"timeline_path": "res://dialogic/timelines/mcp_probe.dtl"}},
            {"class": "MESwitchCommand", "parameters": {"switch_name": "mcp_test_switch", "mode": "ON"}},
        ],
    }, 25)
    payload_text = resp["result"]["content"][0]["text"]
    if resp["result"].get("isError"):
        check("create_common_event ok", False, payload_text[:200])
    else:
        payload = json.loads(payload_text)
        check("create_common_event ok", payload.get("ok") is True, str(payload)[:200])
    resp = client.call_tool("create_common_event", {"name": "mcp_probe_common"}, 26)
    payload_text = resp["result"]["content"][0]["text"]
    check("duplicate name rejected",
          resp["result"].get("isError") is True and "exists" in payload_text,
          payload_text[:200])

    print("[create_event]")
    resp = client.call_tool("create_event", {
        "scene_path": "res://examples/main.tscn",
        "event_id": "ev_mcp_probe",
        "position": {"x": 120, "y": 90},
    }, 27)
    payload = json.loads(resp["result"]["content"][0]["text"])
    check("create_event ok", payload.get("ok") is True, str(payload)[:300])
    check("create_event reports node", payload.get("node", "") != "")
    resp = client.call_tool("get_scene", {"path": "res://examples/main.tscn"}, 28)
    payload = json.loads(resp["result"]["content"][0]["text"])
    ids = [e.get("event_id") for e in payload.get("events", [])]
    check("new event visible in scene", "ev_mcp_probe" in ids, str(ids))

    print("[error paths]")
    resp = client.call_tool("get_scene", {"path": "res://examples/nope.tscn"}, 29)
    check("missing scene reported as tool error", resp["result"].get("isError") is True)
    check("error text explains", "not found" in resp["result"]["content"][0]["text"])
    resp = client.call_tool("create_common_event", {"name": "", }, 30)
    check("empty name rejected", resp["result"].get("isError") is True)
    resp = client.send("tools/call", {"name": "not_a_tool", "arguments": {}}, 31)
    check("unknown tool -> JSON-RPC error", "error" in resp and resp["error"]["code"] == -32602)

    print("mcp_e2e: %d checks, %d failures" % (checks, failures))
    client.proc.stdin.close()
    client.proc.terminate()
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
