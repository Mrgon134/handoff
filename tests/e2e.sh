#!/usr/bin/env bash
# End-to-end tests for the compiled handoff binary.
# Usage: tests/e2e.sh [path-to-binary]   (defaults to ./handoff)
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
BIN=${1:-$ROOT/handoff}
case "$BIN" in /*) ;; *) BIN="$PWD/$BIN" ;; esac
FIX="$ROOT/fixtures"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

ok()   { PASS=$((PASS+1)); echo "ok   - $1"; }
bad()  { FAIL=$((FAIL+1)); echo "FAIL - $1"; }
expect_contains() { # name haystack needle
  if grep -qF -- "$3" <<<"$2"; then ok "$1"; else bad "$1 (missing: $3)"; echo "$2" | sed 's/^/    | /' | head -40; fi
}
expect_not_contains() {
  if grep -qF -- "$3" <<<"$2"; then bad "$1 (unexpected: $3)"; else ok "$1"; fi
}
expect_eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }

# --- a real git repo with staged, unstaged and untracked changes
REPO="$TMP/repo"
mkdir -p "$REPO/src"
git -C "$REPO" init -q -b main
git -C "$REPO" config user.email t@example.com
git -C "$REPO" config user.name test
echo 'export const a = 1' > "$REPO/src/server.ts"
echo '# api' > "$REPO/README.md"
git -C "$REPO" add . && git -C "$REPO" commit -qm 'initial api scaffold'
echo 'export const a = 2' > "$REPO/src/server.ts"
echo staged > "$REPO/src/rateLimit.ts"
git -C "$REPO" add src/rateLimit.ts
echo 'unstaged readme' >> "$REPO/README.md"
echo new > "$REPO/notes.txt"

# --- fake HOME with one session per agent for this repo, plus an unrelated Claude project
HOME_DIR="$TMP/home"
ENC=$(printf '%s' "$REPO" | sed 's/[^a-zA-Z0-9]/-/g')
mkdir -p "$HOME_DIR/.claude/projects/$ENC" "$HOME_DIR/.claude/projects/-elsewhere" \
         "$HOME_DIR/.codex/sessions/2026/12/24" "$HOME_DIR/.local/share/opencode"
cp -r "$FIX/opencode/storage" "$HOME_DIR/.local/share/opencode/"
cp "$FIX/claude-session.jsonl" "$HOME_DIR/.claude/projects/$ENC/11111111-aaaa.jsonl"
sed 's#"cwd":"/work/api"#"cwd":"/elsewhere"#g' "$FIX/claude-session.jsonl" > "$HOME_DIR/.claude/projects/-elsewhere/99999999.jsonl"
sed "s#\"cwd\":\"/work/api\"#\"cwd\":\"$REPO\"#g" "$FIX/codex-session.jsonl" > "$HOME_DIR/.codex/sessions/2026/12/24/rollout-2026-12-24T09-00-00-2222.jsonl"
sed "s#\"directory\":\"/work/api\"#\"directory\":\"$REPO\"#" "$FIX/opencode/storage/session/proj1/ses_01.json" > "$HOME_DIR/.local/share/opencode/storage/session/proj1/ses_01.json"
touch -d '2026-12-24 10:00' "$HOME_DIR/.claude/projects/$ENC/11111111-aaaa.jsonl"
touch -d '2026-12-24 11:00' "$HOME_DIR/.codex/sessions/2026/12/24/rollout-2026-12-24T09-00-00-2222.jsonl"
touch -d '2026-12-24 12:00' "$HOME_DIR/.local/share/opencode/storage/session/proj1/ses_01.json"
export HOME="$HOME_DIR"
unset XDG_DATA_HOME CODEX_HOME CLAUDE_CONFIG_DIR

echo "# help and version"
OUT=$("$BIN" --help); expect_contains "--help shows usage" "$OUT" "USAGE"
OUT=$("$BIN" -h); expect_contains "-h shows usage" "$OUT" "--max-chars"
OUT=$("$BIN" --version); expect_eq "--version" "$OUT" "handoff 0.2.0"
"$BIN" --bogus >/dev/null 2>&1; expect_eq "unknown flag exits 2" "$?" "2"
"$BIN" frobnicate >/dev/null 2>&1; expect_eq "unknown subcommand exits 2" "$?" "2"
"$BIN" --from vim --session "$FIX/claude-session.jsonl" >/dev/null 2>&1; expect_eq "invalid --from exits 2" "$?" "2"
"$BIN" --to vim --session "$FIX/claude-session.jsonl" >/dev/null 2>&1; expect_eq "invalid --to exits 2" "$?" "2"
"$BIN" --max-chars abc --session "$FIX/claude-session.jsonl" >/dev/null 2>&1; expect_eq "non-numeric --max-chars exits 2" "$?" "2"
"$BIN" --session >/dev/null 2>&1; expect_eq "--session without value exits 2" "$?" "2"

echo "# explicit transcripts"
OUT=$("$BIN" --session "$FIX/claude-session.jsonl" --repo "$REPO")
expect_contains "claude: header" "$OUT" "# Handoff: Claude Code session"
expect_contains "claude: goal" "$OUT" "Add a token-bucket rate limiter"
expect_contains "claude: latest request" "$OUT" "Fix the failing burst test. Never disable tests to make them pass."
expect_not_contains "claude: system-reminder stripped" "$OUT" "system-reminder"
expect_not_contains "claude: sidechain ignored" "$OUT" "sidechain prompt"
expect_not_contains "claude: meta ignored" "$OUT" "meta note"
expect_contains "claude: constraint" "$OUT" "Don't change the public response schema"
expect_contains "claude: edited file, repo-relative" "$OUT" '- `src/rateLimit.ts` (staged)'
expect_not_contains "claude: no absolute duplicate" "$OUT" "/work/api/src/rateLimit.ts"
expect_contains "claude: failed verification" "$OUT" '- `npm test` — FAILED'
expect_contains "claude: failed call counter" "$OUT" "Tool calls that returned errors: 1"
expect_not_contains "claude: failed verification is not a dead end" "$OUT" "## Dead ends"
expect_contains "claude: branch" "$OUT" '- Branch: `main`'
expect_contains "claude: head subject" "$OUT" "initial api scaffold"
expect_contains "claude: dirty counts" "$OUT" "dirty (1 staged, 2 unstaged, 1 untracked)"
expect_contains "claude: untracked file" "$OUT" '- `notes.txt` (untracked)'
expect_contains "claude: diff stat" "$OUT" "files changed"

OUT=$("$BIN" --session "$FIX/codex-session.jsonl" --repo "$REPO")
expect_contains "codex: header" "$OUT" "# Handoff: Codex CLI session"
expect_contains "codex: goal" "$OUT" "Migrate the config loader from JSON to TOML"
expect_not_contains "codex: environment_context stripped" "$OUT" "environment_context"
expect_contains "codex: latest" "$OUT" "Keep JSON support as a fallback"
expect_contains "codex: apply_patch updated file" "$OUT" '- `src/config.ts`'
expect_contains "codex: apply_patch added file" "$OUT" '- `src/toml.ts`'
expect_contains "codex: exit code 1 is FAILED" "$OUT" '- `npm test` — FAILED'
expect_contains "codex: prompts not doubled" "$OUT" "2 user prompts"

OUT=$("$BIN" --session "$FIX/opencode/storage/session/proj1/ses_01.json" --repo "$REPO")
expect_contains "opencode storage: header" "$OUT" "# Handoff: OpenCode session"
expect_contains "opencode storage: goal" "$OUT" "The upload test is flaky in CI."
expect_contains "opencode storage: latest" "$OUT" "Make the queue await the write"
expect_contains "opencode storage: patch file" "$OUT" '- `src/queue.ts`'
expect_contains "opencode storage: metadata exit marks failure" "$OUT" '- `bun test upload` — FAILED'
SIZE=$(grep "Transcript size" <<<"$OUT")
expect_contains "opencode storage: size counts messages and parts" "$SIZE" "KB"

OUT=$("$BIN" --session "$FIX/opencode-export.json" --repo "$REPO")
expect_contains "opencode export: goal" "$OUT" "Add pagination to the users endpoint."
expect_contains "opencode export: error status" "$OUT" '- `pytest -q` — FAILED'
expect_contains "opencode export: single prompt" "$OUT" "Same as the goal"

echo "# targets"
OUT=$("$BIN" --session "$FIX/claude-session.jsonl" --repo "$REPO" --to json)
if python3 -c "import json,sys; d=json.load(sys.stdin); assert d['schema']=='handoff/v1'; assert d['source']['agent']=='claude'; assert d['verification'][0]['status']=='error'; assert d['git']['staged']==1; assert d['failed_tool_calls']==1; assert d['dead_ends']==[]" <<<"$OUT"; then ok "--to json is valid JSON with expected fields"; else bad "--to json"; fi
for t in claude codex opencode cursor; do
  A=$("$BIN" --session "$FIX/claude-session.jsonl" --repo "$REPO" --to markdown | sed -n 3p)
  Bt=$("$BIN" --session "$FIX/claude-session.jsonl" --repo "$REPO" --to $t | sed -n 3p)
  if [ "$A" != "$Bt" ] && [ -n "$Bt" ]; then ok "--to $t uses a target-specific header"; else bad "--to $t header"; fi
done
"$BIN" --session "$FIX/claude-session.jsonl" --from codex --repo "$REPO" >/dev/null 2>&1; expect_eq "--from codex on a Claude transcript exits 1" "$?" "1"

echo "# output, budgets"
"$BIN" --session "$FIX/claude-session.jsonl" --repo "$REPO" --out "$TMP/brief.md" >/dev/null 2>"$TMP/err"
expect_contains "--out writes file" "$(cat "$TMP/brief.md")" "# Handoff: Claude Code session"
expect_contains "--out reports path on stderr" "$(cat "$TMP/err")" "handoff: wrote"
"$BIN" --session "$FIX/claude-session.jsonl" --repo "$REPO" --out "$TMP/missing/brief.md" >/dev/null 2>&1; expect_eq "--out to missing dir exits 1" "$?" "1"
for n in 1 10 50 100 300 600 1200 1500; do
  "$BIN" --session "$FIX/claude-session.jsonl" --repo "$REPO" --max-chars $n > "$TMP/mc"
  BYTES=$(wc -c < "$TMP/mc")
  if [ "$BYTES" -le "$n" ]; then ok "--max-chars $n respected ($BYTES bytes)"; else bad "--max-chars $n exceeded ($BYTES bytes)"; fi
done
"$BIN" --session "$FIX/claude-session.jsonl" --repo "$REPO" --max-chars 600 > "$TMP/mc"
expect_not_contains "truncation leaves no dangling heading" "$(grep -v '^$' "$TMP/mc" | grep -v 'truncated' | tail -1)" "## "
FULL=$("$BIN" --session "$FIX/claude-session.jsonl" --repo "$REPO" --max-chars 0 | wc -c)
expect_eq "--max-chars 0 means unlimited" "$FULL" "$("$BIN" --session "$FIX/claude-session.jsonl" --repo "$REPO" | wc -c)"
"$BIN" generate --session "$FIX/codex-session.jsonl" --repo "$REPO" > "$TMP/g"
"$BIN" --session "$FIX/codex-session.jsonl" --repo "$REPO" > "$TMP/d"
if cmp -s "$TMP/g" "$TMP/d"; then ok "generate alias matches default"; else bad "generate alias differs"; fi

echo "# errors and edge cases"
"$BIN" --session "$TMP/nope.jsonl" >/dev/null 2>&1; expect_eq "nonexistent --session exits 1" "$?" "1"
"$BIN" --session "$FIX" >/dev/null 2>&1; expect_eq "directory --session exits 1" "$?" "1"
: > "$TMP/empty.jsonl"
"$BIN" --session "$TMP/empty.jsonl" --repo "$REPO" >/dev/null 2>&1; expect_eq "empty session exits 1" "$?" "1"
head -c 4000 /dev/urandom > "$TMP/rand.jsonl"
"$BIN" --session "$TMP/rand.jsonl" --repo "$REPO" >/dev/null 2>&1; expect_eq "binary garbage exits 1" "$?" "1"
"$BIN" --session "$FIX/claude-session.jsonl" --repo "$TMP/does-not-exist" >/dev/null 2>&1; expect_eq "missing --repo exits 1" "$?" "1"
cp "$FIX/claude-session.jsonl" "$TMP/trunc.jsonl"
printf '{"type":"assistant","message":{"role":"assist\n{"broken\n' >> "$TMP/trunc.jsonl"
OUT=$("$BIN" --session "$TMP/trunc.jsonl" --repo "$REPO"); RC=$?
expect_eq "malformed trailing lines still exit 0" "$RC" "0"
expect_contains "malformed lines are counted" "$OUT" "2 transcript line(s) could not be parsed as JSON"
expect_contains "malformed file keeps goal" "$OUT" "Add a token-bucket rate limiter"
sed 's/Fix the failing burst test/Fïx 日本語 🚀/' "$FIX/claude-session.jsonl" > "$TMP/uni.jsonl"
OUT=$("$BIN" --session "$TMP/uni.jsonl" --repo "$REPO"); RC=$?
expect_eq "unicode transcript exits 0" "$RC" "0"
expect_contains "unicode preserved" "$OUT" "Fïx 日本語 🚀"
mkdir -p "$TMP/nongit"
OUT=$("$BIN" --session "$FIX/codex-session.jsonl" --repo "$TMP/nongit")
expect_contains "non-git directory handled" "$OUT" "not a git repository"

echo "# discovery and list"
OUT=$("$BIN" list --repo "$REPO")
expect_contains "list shows claude" "$OUT" "claude "
expect_contains "list shows codex" "$OUT" "codex "
expect_contains "list shows opencode" "$OUT" "opencode "
expect_contains "list counts 3 sessions" "$OUT" "3 sessions, newest first."
expect_not_contains "list excludes other projects" "$OUT" "99999999"
FIRST=$(sed -n 3p <<<"$OUT" | awk '{print $1}')
expect_eq "list newest first" "$FIRST" "opencode"
OUT=$("$BIN" list --from claude --repo "$REPO"); expect_contains "list --from claude" "$OUT" "1 session, newest first."
OUT=$("$BIN" --repo "$REPO"); expect_contains "default picks newest session" "$OUT" "# Handoff: OpenCode session"
OUT=$("$BIN" --from claude --repo "$REPO"); expect_contains "--from claude picks claude" "$OUT" "# Handoff: Claude Code session"
OUT=$("$BIN" --from codex --to claude --repo "$REPO"); expect_contains "--from codex --to claude" "$OUT" "# Handoff: Codex CLI session"
mkdir -p "$REPO/src/deep"
OUT=$(cd "$REPO/src/deep" && "$BIN" list); expect_contains "subdirectory finds repo sessions" "$OUT" "3 sessions, newest first."
OUT=$("$BIN" list --repo "$TMP"); expect_contains "parent dir does not absorb nested repo sessions" "$OUT" "No local"
OUT=$(cd "$TMP/nongit" && "$BIN" 2>&1); RC=$?
expect_eq "no sessions exits 1" "$RC" "1"
expect_contains "no sessions message" "$OUT" "no Claude Code, Codex CLI, or OpenCode sessions found"

echo "# opencode.db sqlite"
DBDIR="$TMP/dbfix"
mkdir -p "$DBDIR"
python3 "$FIX/opencode-db/make_fixtures.py" "$REPO" "$DBDIR" >/dev/null
OUT=$("$BIN" --session "$DBDIR/opencode.db#ses_v2_main" --repo "$REPO")
expect_contains "opencode.db v2: header" "$OUT" "# Handoff: OpenCode session"
expect_contains "opencode.db v2: goal" "$OUT" "Add full-text search to the docs site."
expect_contains "opencode.db v2: unicode latest request" "$OUT" "日本語"
expect_contains "opencode.db v2: edited file" "$OUT" '- `src/search.ts`'
expect_contains "opencode.db v2: failed verification" "$OUT" '- `npm test` — FAILED'
expect_contains "opencode.db v2: passed verification" "$OUT" '- `npm run typecheck` — passed'
expect_contains "opencode.db v2: shell command passed" "$OUT" '- `npm run lint` — passed'
expect_contains "opencode.db v2: session_part overrides inline content" "$OUT" "I'll add a search index module."
expect_not_contains "opencode.db v2: inline content not used" "$OUT" "Inline content that session_part rows should override."
OUT=$("$BIN" --session "$DBDIR/opencode.db" --repo "$REPO")
expect_contains "opencode.db without fragment picks matching session" "$OUT" "opencode.db#ses_v2_main"
OUT=$("$BIN" --session "$DBDIR/opencode-legacy.db" --repo "$REPO")
expect_contains "legacy sqlite: goal" "$OUT" "Cache the compiled templates."
expect_contains "legacy sqlite: latest" "$OUT" "Keep the cache key stable."
expect_contains "legacy sqlite: failed verification" "$OUT" '- `bun test templates` — FAILED'
expect_contains "legacy sqlite: edited file" "$OUT" '- `src/template.ts`'
OUT=$("$BIN" --session "$DBDIR/opencode.db#ses_v2_main" --repo "$REPO" --to json)
if python3 -c "import json,sys; d=json.load(sys.stdin); assert d['schema']=='handoff/v1'; assert d['source']['agent']=='opencode'" <<<"$OUT"; then ok "opencode.db --to json"; else bad "opencode.db --to json"; fi
"$BIN" --session "$DBDIR/opencode.db" --repo "$REPO" --out "$TMP/db-brief.md" >/dev/null 2>"$TMP/db-err"
expect_contains "opencode.db --out writes file" "$(cat "$TMP/db-brief.md")" "Add full-text search"
expect_contains "opencode.db --out reports path" "$(cat "$TMP/db-err")" "handoff: wrote"
for n in 200 600 1200; do
  "$BIN" --session "$DBDIR/opencode.db#ses_v2_main" --repo "$REPO" --max-chars $n > "$TMP/db-mc"
  BYTES=$(wc -c < "$TMP/db-mc")
  if [ "$BYTES" -le "$n" ]; then ok "opencode.db --max-chars $n respected ($BYTES bytes)"; else bad "opencode.db --max-chars $n exceeded ($BYTES bytes)"; fi
done
"$BIN" --from claude --session "$DBDIR/opencode.db" --repo "$REPO" >/dev/null 2>&1; expect_eq "--from claude on opencode.db exits 1" "$?" "1"
"$BIN" --from opencode --session "$DBDIR/opencode.db" --repo "$REPO" >/dev/null 2>&1; expect_eq "--from opencode on opencode.db exits 0" "$?" "0"
ERR=$("$BIN" --session "$DBDIR/opencode.db#ses_nope" --repo "$REPO" 2>&1 >/dev/null); RC=$?
expect_eq "missing db session id exits 1" "$RC" "1"
expect_contains "missing db session id message" "$ERR" "session ses_nope not found"
ERR=$("$BIN" --session "$DBDIR/opencode-empty.db" --repo "$REPO" 2>&1 >/dev/null); RC=$?
expect_eq "empty opencode.db exits 1" "$RC" "1"
expect_contains "empty opencode.db message" "$ERR" "no sessions in"
head -c 200 "$DBDIR/opencode.db" > "$TMP/corrupt.db"
ERR=$("$BIN" --session "$TMP/corrupt.db" --repo "$REPO" 2>&1 >/dev/null); RC=$?
expect_eq "corrupt sqlite exits 1" "$RC" "1"
expect_contains "corrupt sqlite message" "$ERR" "not a readable SQLite database"
: > "$TMP/zero.db"
ERR=$("$BIN" --session "$TMP/zero.db" --repo "$REPO" 2>&1 >/dev/null); RC=$?
expect_eq "zero-byte .db exits 1" "$RC" "1"
expect_contains "zero-byte .db message" "$ERR" "is not a SQLite database"
python3 -c "import sqlite3; c=sqlite3.connect('$TMP/nosession.db'); c.execute('create table t(x)'); c.commit()"
ERR=$("$BIN" --session "$TMP/nosession.db" --repo "$REPO" 2>&1 >/dev/null); RC=$?
expect_eq "sqlite without session tables exits 1" "$RC" "1"
expect_contains "sqlite without session tables message" "$ERR" "no OpenCode session table"

DBHOME="$TMP/dbhome"
mkdir -p "$DBHOME/.local/share/opencode"
cp "$DBDIR/opencode.db" "$DBHOME/.local/share/opencode/opencode.db"
OUT=$(HOME="$DBHOME" "$BIN" list --repo "$REPO")
expect_contains "list discovers opencode.db" "$OUT" "opencode.db#ses_v2_main"
expect_not_contains "list skips child db sessions" "$OUT" "ses_v2_child"
expect_not_contains "list skips other-repo db sessions" "$OUT" "ses_v2_other"
expect_contains "list db-only count" "$OUT" "1 session, newest first."
OUT=$(HOME="$DBHOME" "$BIN" --from opencode --repo "$REPO")
expect_contains "--from opencode reads opencode.db" "$OUT" "Add full-text search to the docs site."
cp "$DBDIR/opencode-legacy.db" "$DBHOME/.local/share/opencode/opencode-dev.db"
OUT=$(HOME="$DBHOME" "$BIN" list --repo "$REPO")
expect_contains "list discovers channel database" "$OUT" "opencode-dev.db#ses_legacy"
expect_contains "list db count with channel" "$OUT" "2 sessions, newest first."
printf 'SQLite format 3\000garbage-not-a-database' > "$DBHOME/.local/share/opencode/opencode-bad.db"
OUT=$(HOME="$DBHOME" "$BIN" list --repo "$REPO"); RC=$?
expect_eq "corrupt db is skipped during discovery" "$RC" "0"
expect_contains "discovery still lists good databases" "$OUT" "2 sessions, newest first."
OUT=$("$BIN" list --repo "$REPO")
expect_contains "existing stores still list 3 sessions" "$OUT" "3 sessions, newest first."


echo "# v0.2: turn-tagged constraints and stale verification"
V2="$TMP/v02.jsonl"
python3 - "$V2" <<'PY'
import json, sys
recs = []
def user(t):
    recs.append({"type": "user", "cwd": "/work/api", "message": {"role": "user", "content": t}})
def tool(i, name, inp):
    recs.append({"type": "assistant", "message": {"role": "assistant", "content": [{"type": "tool_use", "id": i, "name": name, "input": inp}]}})
    recs.append({"type": "user", "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": i, "content": "ok"}]}})
user("Add billing migrations.\n- Don't touch the migrations folder.")
tool("a1", "Bash", {"command": "npm test"})
tool("a2", "Read", {"file_path": "/work/api/src/a.ts"})
tool("a3", "Edit", {"file_path": "/work/api/src/a.ts"})
tool("a4", "Write", {"file_path": "/work/api/src/b.ts", "content": "x"})
user("Keep the public API stable.")
tool("a5", "Bash", {"command": "npm test"})
tool("a6", "Grep", {"pattern": "foo"})
user("No need to avoid the migrations folder now.")
user("Don't touch the migrations folder.")
open(sys.argv[1], "w").write("\n".join(json.dumps(r) for r in recs) + "\n")
PY
OUT=$("$BIN" --session "$V2" --repo "$REPO")
expect_not_contains "v0.2 md: first occurrence folded into its latest repeat" "$OUT" "[turn 1]"
expect_contains "v0.2 md: later constraint keeps chronology" "$OUT" "- [turn 2] Keep the public API stable."
expect_contains "v0.2 md: lifted constraint shown at its turn" "$OUT" "- [turn 3] No need to avoid the migrations folder now."
expect_contains "v0.2 md: repeated constraint keeps latest turn" "$OUT" "- [turn 4] Don't touch the migrations folder."
STALE_LINES=$(grep -c 'stale —' <<<"$OUT")
expect_eq "v0.2 md: only the earlier check is stale (Read/Grep do not count)" "$STALE_LINES" "1"
expect_contains "v0.2 md: earlier check stale after 2 edits" "$OUT" '- `npm test` — passed *(stale — 2 edit(s) after)*'
expect_contains "v0.2 md: re-run after edits is fresh" "$OUT" '- `npm test` — passed
'
OUT=$("$BIN" --session "$V2" --repo "$REPO" --to json)
if python3 -c "
import json,sys
d=json.load(sys.stdin)
c=d['constraints']
assert [(x['turn'],x['text']) for x in c]==[(2,'Keep the public API stable.'),(3,'No need to avoid the migrations folder now.'),(4,\"Don't touch the migrations folder.\")], c
v=d['verification']
assert [(x['stale'],x['edits_after']) for x in v]==[(True,2),(False,0)], v
" <<<"$OUT"; then ok "v0.2 json: constraints carry turn, verification carries stale/edits_after"; else bad "v0.2 json fields"; echo "$OUT" | head -30; fi
OUT=$("$BIN" --session "$FIX/claude-session.jsonl" --repo "$REPO" --to json)
if python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['constraints'][0]['turn']==1 and d['constraints'][1]['turn']==2, d['constraints']
assert d['verification'][0]['stale'] is False and d['verification'][0]['edits_after']==0
" <<<"$OUT"; then ok "v0.2 json: claude fixture turns and fresh check"; else bad "v0.2 json claude fixture"; fi

echo "# dead ends: failed non-verification tool calls"
DEAD="$TMP/dead-ends.jsonl"
python3 - "$DEAD" <<'PY'
import json, sys
recs = []
def user(t):
    recs.append({"type": "user", "cwd": "/work/api", "message": {"role": "user", "content": t}})
def tool(i, name, inp, err=None):
    recs.append({"type": "assistant", "message": {"role": "assistant", "content": [{"type": "tool_use", "id": i, "name": name, "input": inp}]}})
    result = {"type": "tool_result", "tool_use_id": i, "content": err if err is not None else "ok"}
    if err is not None:
        result["is_error"] = True
    recs.append({"type": "user", "message": {"role": "user", "content": [result]}})
user("Install deps, patch the server, then run tests.")
tool("d1", "Bash", {"command": "npm install"}, "npm ERR! code ERESOLVE unable to resolve dependency tree")
tool("d2", "Edit", {"file_path": "/work/api/src/server.ts"}, "old_string not found in file")
tool("d3", "Bash", {"command": "curl https://example.invalid/health"}, "curl: (6) Could not resolve host")
tool("d4", "Bash", {"command": "npm test"}, "FAIL src/server.test.ts burst")
tool("d5", "Bash", {"command": "git status"})
open(sys.argv[1], "w").write("\n".join(json.dumps(r) for r in recs) + "\n")
PY
OUT=$("$BIN" --session "$DEAD" --repo "$REPO")
expect_contains "dead ends md: section" "$OUT" "## Dead ends"
expect_contains "dead ends md: failed install" "$OUT" '- [call 1] `npm install` — npm ERR! code ERESOLVE unable to resolve dependency tree'
expect_contains "dead ends md: failed edit" "$OUT" '- [call 2] Edit `src/server.ts` — old_string not found in file'
expect_contains "dead ends md: failed curl" "$OUT" '- [call 3] `curl https://example.invalid/health` — curl: (6) Could not resolve host'
expect_contains "dead ends md: failed verification stays in verification" "$OUT" '- `npm test` — FAILED'
expect_contains "dead ends md: total failed counter kept" "$OUT" "Tool calls that returned errors: 4"
DEAD_MD=$(python3 -c "import sys; t=sys.stdin.read(); print(t[t.find('## Dead ends'):t.find('## Git state')])" <<<"$OUT")
expect_not_contains "dead ends md: npm test not duplicated" "$DEAD_MD" "npm test"
OUT=$("$BIN" --session "$DEAD" --repo "$REPO" --to json)
if python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['failed_tool_calls']==4, d['failed_tool_calls']
ends=d['dead_ends']
assert [x['command'] for x in ends]==['npm install','','curl https://example.invalid/health'], ends
assert ends[0]['tool']=='Bash' and ends[0]['order']==1 and 'ERESOLVE' in ends[0]['detail']
assert ends[1]['tool']=='Edit' and ends[1]['files']==['src/server.ts'] and ends[1]['order']==2
assert ends[2]['order']==3
assert all(x['command']!='npm test' for x in ends), ends
assert d['verification'][0]['command']=='npm test' and d['verification'][0]['status']=='error'
" <<<"$OUT"; then ok "dead ends json: non-verification failures listed, verification not duplicated"; else bad "dead ends json"; echo "$OUT" | head -40; fi

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
