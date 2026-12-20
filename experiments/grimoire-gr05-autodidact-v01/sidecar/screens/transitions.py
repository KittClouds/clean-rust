"""WP-D screen driver: final-state versus full-trace commutation on 2 and 3 bits (exposed microcensus).

    python -B sidecar/screens/transitions.py <receipt.json>
"""
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / "ad"))

import transitions as T  # noqa: E402


def main(out_path):
    out = {"scope": "WP-D exposed microcensus; not held-out"}
    for n in (2, 3):
        r = T.screen(n)
        out[f"bits{n}"] = {k: v for k, v in r.items() if k != "rows"}
        print(f"bits {n}: pairs {r['ordered_action_pairs']} final-certified {r['final_state_interface_certified']} "
              f"false {r['final_state_interface_false']} share {r['final_state_false_share']:.3f} "
              f"trace-commuting {r['trace_interface_certified']} checks {r['state_checks']}")
    pathlib.Path(out_path).write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main(sys.argv[1])
