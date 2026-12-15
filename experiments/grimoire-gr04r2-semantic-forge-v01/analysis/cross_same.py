"""The same ratios restricted to tasks where an arm returns exactly the programs `N0` returns.

    python -I -B -X utf8 cross_same.py <receipts-dir> <arm,...>

A time saved by returning a different set of programs is a change of answer, not of speed.
"""
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import cross  # noqa: E402

for name in ("b", "b-composed", "familiar", "compositions"):
    tasks = cross.read(pathlib.Path(sys.argv[1]), name)
    for arm in sys.argv[2].split(","):
        same = [t for t in tasks if t[arm]["survivor_key"] == t["N0"]["survivor_key"]]
        diff = [t for t in tasks if t not in same]
        r = [t[arm]["us"] / t["N0"]["us"] for t in same]
        print(f"{name:13} {arm:6} same {len(same):3} {cross.geo(r):6.3f} {cross.interval(r)}  "
              f"different {len(diff):2} (correct: arm {sum(t[arm]['correct'] for t in diff):2}, "
              f"N0 {sum(t['N0']['correct'] for t in diff):2}; "
              f"N0 ambiguous {sum(t['N0']['classes'] > 1 for t in diff):2}; "
              f"arm wrong-unique {sum(t[arm]['classes'] == 1 and not t[arm]['holds_target'] for t in diff)})")
