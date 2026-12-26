"""usage: compare_lives.py life.json again.json. Every trial of the second file must be in the first with the same result."""
import json
import sys

ASKED = ("rule", "enemy", "harm", "hands", "p", "seed", "hold")
first, second = [{tuple(t[k] for k in ASKED): t for t in json.load(open(f, encoding="utf-8")) if t["name"] == "life"} for f in sys.argv[1:3]]
different = [k for k, t in second.items() if first.get(k) != t]
for k in different:
    print("DIFFERENT", k)
print(f"LIVES_AGAIN={len(second)} DIFFERENT={len(different)}")
sys.exit(1 if different or not second else 0)
