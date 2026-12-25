#!/usr/bin/env bash
# Measures wall-clock time of the compiled handoff binary. Usage: bench/run-bench.sh
set -u
BIN=${BIN:-./handoff}
now() { date +%s%N; }
bench() {
  local label=$1; shift
  local runs=$1; shift
  local times=()
  for i in $(seq 1 "$runs"); do
    local s=$(now); "$BIN" "$@" > /dev/null; local e=$(now)
    times+=( $(( (e - s) / 1000 )) )
  done
  local sorted=$(printf '%s\n' "${times[@]}" | sort -n)
  local min=$(echo "$sorted" | head -1)
  local med=$(echo "$sorted" | sed -n "$(( (runs + 1) / 2 ))p")
  local max=$(echo "$sorted" | tail -1)
  printf '%-34s runs=%-3s min=%s.%03d ms  median=%s.%03d ms  max=%s.%03d ms\n' "$label" "$runs" $((min/1000)) $((min%1000)) $((med/1000)) $((med%1000)) $((max/1000)) $((max%1000))
}
bench "--version (startup)" 20 --version
bench "claude fixture (markdown)" 20 --session fixtures/claude-session.jsonl --repo /tmp/hf-repo
bench "codex fixture (markdown)" 20 --session fixtures/codex-session.jsonl --repo /tmp/hf-repo
bench "opencode export (json)" 20 --session fixtures/opencode-export.json --repo /tmp/hf-repo --to json
bench "opencode.db sqlite (markdown)" 20 --session fixtures/opencode-db/opencode.db#ses_v2_main --repo /tmp/hf-repo
bench "10MB / 20k-line JSONL" 10 --session bench/big-claude.jsonl --repo /tmp/hf-repo
bench "10MB / 20k-line JSONL (--to json)" 10 --session bench/big-claude.jsonl --repo /tmp/hf-repo --to json
