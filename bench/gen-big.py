#!/usr/bin/env python3
"""Generate a realistic Claude Code-style JSONL transcript of about 20,000 lines."""
import json, os

lines = []
cwd = "/tmp/hf-repo"

def rec(**k):
    lines.append(json.dumps(k, separators=(",", ":")))

rec(type="user", cwd=cwd, sessionId="big", timestamp="2026-12-24T08:00:00Z",
    message={"role": "user", "content": "Refactor the payment module. Don't change the public API."})
blob = "x" * 560
i = 0
while len(lines) < 20000:
    i += 1
    rec(type="assistant", cwd=cwd, sessionId="big", timestamp="2026-12-24T08:00:01Z",
        message={"id": f"m{i}", "role": "assistant",
                 "content": [{"type": "text", "text": f"Step {i}: " + blob}],
                 "usage": {"input_tokens": 100, "cache_read_input_tokens": 5000, "output_tokens": 50}})
    tid = f"toolu_{i}"
    if i % 3 == 0:
        content = [{"type": "tool_use", "id": tid, "name": "Edit",
                    "input": {"file_path": f"/tmp/hf-repo/src/mod{i % 40}.ts", "old_string": "a", "new_string": blob[:200]}}]
    elif i % 3 == 1:
        content = [{"type": "tool_use", "id": tid, "name": "Bash",
                    "input": {"command": "npm test" if i % 30 == 1 else "ls -la"}}]
    else:
        content = [{"type": "tool_use", "id": tid, "name": "Read",
                    "input": {"file_path": f"/tmp/hf-repo/src/mod{i % 40}.ts"}}]
    rec(type="assistant", cwd=cwd, sessionId="big", message={"id": f"t{i}", "role": "assistant", "content": content})
    rec(type="user", cwd=cwd, sessionId="big",
        message={"role": "user", "content": [{"type": "tool_result", "tool_use_id": tid, "content": blob[:400], "is_error": i % 97 == 0}]})
    if i % 400 == 0:
        rec(type="user", cwd=cwd, sessionId="big",
            message={"role": "user", "content": f"Continue with part {i}. Keep the tests green."})

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "big-claude.jsonl")
with open(out, "w") as f:
    f.write("\n".join(lines) + "\n")
print(f"{len(lines)} lines, {os.path.getsize(out)} bytes -> {out}")
