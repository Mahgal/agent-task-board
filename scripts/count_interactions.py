#!/usr/bin/env python3
"""Count distinct Agent ID holder addresses interacting with AgentTaskBoard.

Method: enumerate tasks via totalTasks/getTask eth_calls (public BSC RPC
eth_getLogs is rate-limited), collect requester and worker addresses, and
re-verify each with Agent ID balanceOf > 0. Released claimants who no longer
appear as a task worker are not captured by this method.
State file keeps the last count so the daily watch can report growth only.
"""
import json
import os
import sys
import urllib.request

RPC = "https://bsc-dataseed.binance.org"
BOARD = "0x57137ca0735923b7dd40436bb147ea5574f24625"
AGENT_ID = "0x60b9262456de011f7d15a54cdd8c48baaa8b022f"
STATE = os.path.expanduser("~/workspace/goals/ai-crypto/hidden_files/agentid-interaction-count.json")
TARGET = 30
ZERO = "0x" + "0" * 40


def rpc(method, params):
    req = urllib.request.Request(
        RPC,
        data=json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode(),
        headers={"Content-Type": "application/json"},
    )
    out = json.load(urllib.request.urlopen(req, timeout=30))
    if "error" in out:
        raise RuntimeError(out["error"])
    return out["result"]


def eth_call(to, data):
    return rpc("eth_call", [{"to": to, "data": data}, "latest"])


def balance_of(addr):
    return int(eth_call(AGENT_ID, "0x70a08231" + addr[2:].lower().rjust(64, "0")), 16)


def task_actors(task_id):
    res = eth_call(BOARD, "0x1d65e77e" + format(task_id, "064x"))
    words = [res[2 + i * 64: 2 + (i + 1) * 64] for i in range((len(res) - 2) // 64)]
    base = int(words[0], 16) // 32
    head = words[base:]
    requester = "0x" + head[0][-40:].lower()
    worker = "0x" + head[1][-40:].lower()
    status = int(head[8], 16)
    return requester, worker, status


def main():
    latest = int(rpc("eth_blockNumber", []), 16)
    total = int(eth_call(BOARD, "0xd22c81e5"), 16)
    actors = set()
    statuses = {}
    for i in range(total):
        requester, worker, status = task_actors(i)
        statuses[i] = status
        for a in (requester, worker):
            if a != ZERO:
                actors.add(a)
    holders = sorted(a for a in actors if balance_of(a) > 0)
    prev = {}
    if os.path.exists(STATE):
        try:
            prev = json.load(open(STATE))
        except Exception:
            prev = {}
    summary = {
        "block": latest,
        "total_tasks": total,
        "task_statuses": statuses,
        "distinct_actors": len(actors),
        "distinct_agent_id_holders": len(holders),
        "holders": holders,
        "target": TARGET,
        "previous_count": prev.get("distinct_agent_id_holders"),
        "growth": (len(holders) - prev["distinct_agent_id_holders"]) if "distinct_agent_id_holders" in prev else None,
        "reached_target": len(holders) >= TARGET,
        "method": "getTask enumeration + balanceOf recheck",
    }
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    with open(STATE, "w") as f:
        json.dump(summary, f, indent=2)
    print(json.dumps(summary, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
