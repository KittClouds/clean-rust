"""Overlap audit between Stage 3 evaluation populations and each history's development stream.

Reports, per history and population: exact term matches with the development stream, and matches by four-valued
signature (same class), and how many evaluation answers were given by a rule whose left side is an exact
development target (instance-level memorization) if that can be read from the receipt.

    python -I -B analysis/overlap.py <out.json>
"""
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / "sidecar" / "ad"))
sys.path.insert(0, str(HERE / "sidecar" / "screens"))

from development import STAGE3_HISTORY_SEEDS, EVAL_KINDS, eval_seeds  # noqa: E402
from discovery import Oracle  # noqa: E402
from gen import population  # noqa: E402


def main(out_path):
    oracle = Oracle()
    sig = oracle.sig
    rows = []
    for h_index, seed in enumerate(STAGE3_HISTORY_SEEDS, start=1):
        dev = population("ordinary", seed, 192, 6, 9)[0]
        dev_terms = set(dev)
        dev_sigs = {sig(t) for t in dev}
        seeds = eval_seeds(h_index)
        for pop_name, kind in EVAL_KINDS.items():
            targets, _dup, _att = population(kind, seeds[pop_name], 192, 6, 9)
            exact = sum(1 for t in targets if t in dev_terms)
            same_class = sum(1 for t in targets if sig(t) in dev_sigs)
            rows.append({"history": h_index, "population": pop_name, "kind": kind, "targets": len(targets),
                         "exact_term_in_development_stream": exact,
                         "same_signature_as_development_stream": same_class})
    totals = {}
    for pop in EVAL_KINDS:
        rs = [r for r in rows if r["population"] == pop]
        totals[pop] = {
            "targets": sum(r["targets"] for r in rs),
            "exact_term_in_development_stream": sum(r["exact_term_in_development_stream"] for r in rs),
            "same_signature_as_development_stream": sum(r["same_signature_as_development_stream"] for r in rs),
        }
    result = {"scope": "overlap audit of Stage 3 frozen populations against their development streams",
              "rows": rows, "totals": totals}
    pathlib.Path(out_path).write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8", newline="\n")
    for pop, t in totals.items():
        print(pop, t)


if __name__ == "__main__":
    main(sys.argv[1])
