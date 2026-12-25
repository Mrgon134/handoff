# Benchmarks

`run-bench.sh` times the compiled binary with `date +%s%N`.

The large transcript is generated, not committed:

```sh
python3 bench/gen-big.py        # writes bench/big-claude.jsonl (~20,000 lines, ~11 MB)
blood build --release -o handoff
bench/run-bench.sh
```
