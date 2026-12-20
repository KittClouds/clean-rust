"""Learning curves and acquisition economics from a `curves` run.

    python -I -B curves.py <receipts-dir> <set,...> [out.json]

Break-even is the number of tasks of a set after which the mean saving against `S0` has repaid
finding, selecting and admitting the library (selection single-threaded). `-` means no saving.
"""
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from cross import geo, read  # noqa: E402


def main():
    root = pathlib.Path(sys.argv[1])
    sets = {name: read(root, name) for name in sys.argv[2].split(",")}
    with open(root / "libraries.jsonl", encoding="utf-8") as handle:
        notes = [json.loads(line) for line in handle]
    selections = {n["selection"]: n for n in notes if "selection" in n}
    described = {n["library"]: n for n in notes if "definitions" in n}
    out = []
    for point, s in selections.items():
        for kind in ("m", "f"):
            arm = point + kind
            d = described[arm]
            acquisition = s["find_us"] + (s["micros"] if kind == "m" else 0) + d["admission_us"]
            row = {"arm": arm, "history": s["history_programs"], "candidates": s["candidates"],
                   "definitions": d["definitions"], "encoded_bits": d["encoded_bits"],
                   "body_bits_ratio": s["bits_after"] / s["bits_before"] if kind == "m" else None,
                   "find_s": s["find_us"] / 1e6, "select_s": s["micros"] / 1e6 if kind == "m" else 0,
                   "admission_ms": d["admission_us"] / 1e3, "sets": {}}
            for name, tasks in sets.items():
                saving = sum(t["S0"]["us"] - t[arm]["us"] for t in tasks) / len(tasks)
                row["sets"][name] = {
                    "geo": geo([t[arm]["us"] / t["S0"]["us"] for t in tasks]),
                    "total": sum(t[arm]["us"] for t in tasks) / sum(t["S0"]["us"] for t in tasks),
                    "correct": sum(t[arm]["correct"] for t in tasks),
                    "wrong_unique": sum(t[arm]["classes"] == 1 and not t[arm]["holds_target"] for t in tasks),
                    "break_even_tasks": acquisition / saving if saving > 0 else None,
                }
            out.append(row)
    if len(sys.argv) > 3:
        pathlib.Path(sys.argv[3]).write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8", newline="\n")
    names = list(sets)
    print(f"{'arm':7} {'hist':>4} {'cands':>5} {'defs':>5} {'bits':>6} {'ratio':>5} {'find':>6} {'select':>6} "
          + " ".join(f"{n + ' geo':>12} {'tot':>5} {'ok':>3} {'w1':>3} {'b/e':>7}" for n in names))
    for r in out:
        ratio = f"{r['body_bits_ratio']:.2f}" if r["body_bits_ratio"] else ""
        cells = []
        for n in names:
            v = r["sets"][n]
            even = f"{v['break_even_tasks']:.0f}" if v["break_even_tasks"] else "-"
            cells.append(f"{v['geo']:12.3f} {v['total']:5.2f} {v['correct']:3} {v['wrong_unique']:3} {even:>7}")
        print(f"{r['arm']:7} {r['history']:4} {r['candidates']:5} {r['definitions']:5} {r['encoded_bits']:6} {ratio:>5} "
              f"{r['find_s']:6.2f} {r['select_s']:6.1f} " + " ".join(cells))


if __name__ == "__main__":
    main()
