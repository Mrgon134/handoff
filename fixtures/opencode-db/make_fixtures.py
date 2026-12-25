#!/usr/bin/env python3
"""Build OpenCode SQLite fixtures from the upstream schema (anomalyco/opencode, Dec 2026).

v2 layout:     session_v2 + session_message + session_part
legacy layout: session + message + part
"""
import json, os, sqlite3, sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = sys.argv[1] if len(sys.argv) > 1 else "/work/api"
OTHER = "/tmp/hf-other-repo"

def j(x):
    return json.dumps(x, ensure_ascii=False)

def fresh(path):
    for extra in (path, path + "-wal", path + "-shm"):
        if os.path.exists(extra):
            os.remove(extra)
    return sqlite3.connect(path)

def project(c):
    c.execute("CREATE TABLE project (id text PRIMARY KEY, worktree text NOT NULL, vcs text, name text, time_created integer NOT NULL, time_updated integer NOT NULL, sandboxes text NOT NULL)")
    c.execute("INSERT INTO project VALUES ('prj_api', ?, 'git', 'api', 1798100000000, 1798100000000, '[]')", (REPO,))
    c.execute("INSERT INTO project VALUES ('prj_other', ?, 'git', 'other', 1798100000000, 1798100000000, '[]')", (OTHER,))

def build_v2(path):
    c = fresh(path)
    project(c)
    c.execute("""CREATE TABLE session_v2 (
        id text PRIMARY KEY, project_id text NOT NULL, workspace_id text, parent_id text,
        fork_session_id text, fork_boundary text, slug text NOT NULL, directory text NOT NULL,
        path text, title text, version text NOT NULL, cost real DEFAULT 0 NOT NULL,
        tokens_input integer DEFAULT 0 NOT NULL, time_created integer NOT NULL,
        time_updated integer NOT NULL, time_archived integer)""")
    c.execute("""CREATE TABLE session_message (
        id text PRIMARY KEY, session_id text NOT NULL, type text NOT NULL, seq integer NOT NULL,
        time_created integer NOT NULL, time_updated integer NOT NULL, data text NOT NULL)""")
    c.execute("""CREATE TABLE session_part (
        message_id text NOT NULL, session_id text NOT NULL, ordinal integer NOT NULL,
        type text NOT NULL, call_id text, time_created integer NOT NULL, time_updated integer NOT NULL,
        data text NOT NULL, PRIMARY KEY (message_id, ordinal))""")
    sessions = [
        ("ses_v2_main", "prj_api", None, REPO, "Add search", 1798200000000),
        ("ses_v2_child", "prj_api", "ses_v2_main", REPO, "subagent", 1798200500000),
        ("ses_v2_other", "prj_other", None, OTHER, "Other repo", 1798300000000),
    ]
    for sid, prj, parent, directory, title, updated in sessions:
        c.execute("INSERT INTO session_v2 (id, project_id, parent_id, slug, directory, title, version, time_created, time_updated) VALUES (?,?,?,?,?,?,?,?,?)",
                  (sid, prj, parent, sid, directory, title, "2.0.0", updated - 1000, updated))
    rows = [
        ("msg_01", "ses_v2_main", "user", 1, {"text": "Add full-text search to the docs site. Don't touch the build config, and keep URLs stable.", "time": {"created": 1798199000000}}),
        ("msg_02", "ses_v2_main", "assistant", 2, {"agent": "build", "model": {"id": "x", "providerID": "y"}, "content": [], "time": {"created": 1798199001000}}),
        ("msg_03", "ses_v2_main", "assistant", 3, {"agent": "build", "model": {"id": "x", "providerID": "y"}, "content": [{"type": "text", "text": "Inline content that session_part rows should override."}], "time": {"created": 1798199002000}}),
        ("msg_04", "ses_v2_main", "shell", 4, {"command": "npm run lint", "status": "exited", "exit": 0, "time": {"created": 1798199003000}}),
        ("msg_05", "ses_v2_main", "user", 5, {"text": "Search hasilnya masih salah untuk kata 日本語. Never drop the old index before the new one is built.", "time": {"created": 1798199004000}}),
        ("msg_06", "ses_v2_other", "user", 1, {"text": "Unrelated repo task", "time": {"created": 1798299000000}}),
        ("msg_07", "ses_v2_child", "user", 1, {"text": "child session should not be listed", "time": {"created": 1798200400000}}),
    ]
    for mid, sid, kind, seq, data in rows:
        c.execute("INSERT INTO session_message VALUES (?,?,?,?,?,?,?)", (mid, sid, kind, seq, 1798199000000 + seq, 1798199000000 + seq, j(data)))
    parts = [
        ("msg_02", "ses_v2_main", 0, "text", None, {"type": "text", "text": "I'll add a search index module."}),
        ("msg_02", "ses_v2_main", 1, "tool", "call_1", {"type": "tool", "id": "call_1", "name": "write", "state": {"status": "completed", "input": {"filePath": REPO + "/src/search.ts", "content": "export {}"}, "content": [{"type": "text", "text": "Wrote src/search.ts"}]}}),
        ("msg_02", "ses_v2_main", 2, "tool", "call_2", {"type": "tool", "id": "call_2", "name": "bash", "state": {"status": "completed", "input": {"command": "npm test"}, "content": [{"type": "text", "text": "1 failing"}], "metadata": {"exit": 1}}}),
        ("msg_03", "ses_v2_main", 0, "tool", "call_3", {"type": "tool", "id": "call_3", "name": "bash", "state": {"status": "completed", "input": {"command": "npm run typecheck"}, "content": [{"type": "text", "text": "ok"}], "metadata": {"exit": 0}}}),
    ]
    for mid, sid, ordinal, kind, call, data in parts:
        c.execute("INSERT INTO session_part VALUES (?,?,?,?,?,?,?,?)", (mid, sid, ordinal, kind, call, 1798199000000, 1798199000000, j(data)))
    c.commit()
    c.close()

def build_legacy(path):
    c = fresh(path)
    project(c)
    c.execute("""CREATE TABLE session (
        id text PRIMARY KEY, project_id text NOT NULL, parent_id text, slug text NOT NULL,
        directory text NOT NULL, title text NOT NULL, version text NOT NULL,
        time_created integer NOT NULL, time_updated integer NOT NULL)""")
    c.execute("""CREATE TABLE message (
        id text PRIMARY KEY, session_id text NOT NULL, time_created integer NOT NULL,
        time_updated integer NOT NULL, data text NOT NULL)""")
    c.execute("""CREATE TABLE part (
        id text PRIMARY KEY, message_id text NOT NULL, session_id text NOT NULL,
        time_created integer NOT NULL, time_updated integer NOT NULL, data text NOT NULL)""")
    c.execute("INSERT INTO session VALUES ('ses_legacy', 'prj_api', NULL, 'legacy', ?, 'Legacy sqlite', '1.2.0', 1798150000000, 1798150600000)", (REPO,))
    c.execute("INSERT INTO session VALUES ('ses_legacy_child', 'prj_api', 'ses_legacy', 'child', ?, 'child', '1.2.0', 1798150700000, 1798150800000)", (REPO,))
    messages = [
        ("msg_l1", "ses_legacy", 1798150000000, {"role": "user", "time": {"created": 1798150000000}}),
        ("msg_l2", "ses_legacy", 1798150010000, {"role": "assistant", "time": {"created": 1798150010000}}),
        ("msg_l3", "ses_legacy", 1798150300000, {"role": "user", "time": {"created": 1798150300000}}),
    ]
    for mid, sid, t, data in messages:
        c.execute("INSERT INTO message VALUES (?,?,?,?,?)", (mid, sid, t, t, j(data)))
    parts = [
        ("prt_l1", "msg_l1", "ses_legacy", 1798150000000, {"type": "text", "text": "Cache the compiled templates. Do not change the template syntax."}),
        ("prt_l2", "msg_l2", "ses_legacy", 1798150010000, {"type": "tool", "tool": "edit", "callID": "c1", "state": {"status": "completed", "input": {"filePath": REPO + "/src/template.ts"}, "output": "Edited"}}),
        ("prt_l3", "msg_l2", "ses_legacy", 1798150020000, {"type": "tool", "tool": "bash", "callID": "c2", "state": {"status": "completed", "input": {"command": "bun test templates"}, "output": "fail", "metadata": {"exit": 1}}}),
        ("prt_l4", "msg_l3", "ses_legacy", 1798150300000, {"type": "text", "text": "Still slow on cold start. Keep the cache key stable."}),
    ]
    for pid, mid, sid, t, data in parts:
        c.execute("INSERT INTO part VALUES (?,?,?,?,?,?)", (pid, mid, sid, t, t, j(data)))
    c.commit()
    c.close()

def build_empty(path):
    c = fresh(path)
    project(c)
    c.execute("""CREATE TABLE session_v2 (
        id text PRIMARY KEY, project_id text NOT NULL, parent_id text, slug text NOT NULL,
        directory text NOT NULL, title text, version text NOT NULL,
        time_created integer NOT NULL, time_updated integer NOT NULL)""")
    c.commit()
    c.close()

if __name__ == "__main__":
    out = sys.argv[2] if len(sys.argv) > 2 else HERE
    os.makedirs(out, exist_ok=True)
    build_v2(os.path.join(out, "opencode.db"))
    build_legacy(os.path.join(out, "opencode-legacy.db"))
    build_empty(os.path.join(out, "opencode-empty.db"))
    print("wrote fixtures for", REPO, "in", out)
