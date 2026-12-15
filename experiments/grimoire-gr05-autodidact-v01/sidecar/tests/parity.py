"""Parity of the sidecar core with the handoff reference results. Exits non-zero on any mismatch.

    python -B sidecar/tests/parity.py
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "sidecar" / "ad"))

from census import census, learn  # noqa: E402
from terms import fmt, signature_maker, worlds  # noqa: E402

ref = json.loads((ROOT / "reference" / "AD-law-development-control-results.json").read_text(encoding="utf-8"))
failures = []


def expect(name, got, want):
    status = "ok" if got == want else "MISMATCH"
    print(f"{status:9s} {name}: got {got!r}, want {want!r}")
    if got != want:
        failures.append(name)


ws3 = worlds(3)
_, sig3 = signature_maker(3)

levels1, _, _ = census(3, 5)
r1, d1, added1, _ = learn(levels1, ws3, key=sig3)
expect("stage-1 rule count", len(r1), len(ref["stage1"]["rules"]))
expect("stage-1 rule strings", [fmt(l) + " -> " + fmt(r) for l, r in r1], ref["stage1"]["rules"])

levels2, rows2, _ = census(3, 7, r1)
with_prior_constructed = sum(x["constructed"] for x in rows2)
expect("stage-2 constructions with prior", with_prior_constructed, ref["stage2_with_prior_constructed"])
r2, d2, added2, _ = learn(levels2, ws3, key=sig3, prior=r1)
expect("stage-2 added rule count", len(added2), len(ref["stage2"]["rules"]))
expect("stage-2 rule strings", [fmt(l) + " -> " + fmt(r) for l, r in r2[len(r1):]], ref["stage2"]["rules"])

levels_raw, rows_raw, _ = census(3, 7)
expect("stage-2 raw constructions", sum(x["constructed"] for x in rows_raw), ref["stage2_raw_constructed"])

_, flat_rows, _ = census(4, 9)
arms = ref["heldout_4_variables_size9"]
expect("4-var flat constructions", sum(r["constructed"] for r in flat_rows), arms["commutativity_only"]["constructed"])
_, rows_g1, _ = census(4, 9, r1)
expect("4-var generation-1 constructions", sum(r["constructed"] for r in rows_g1), arms["learned_generation_1"]["constructed"])
_, rows_g12, _ = census(4, 9, r2)
expect("4-var generation-1+2 constructions", sum(r["constructed"] for r in rows_g12), arms["learned_generations_1_2"]["constructed"])
_, rows_memo, _ = census(4, 9, semantic=True)
expect("4-var exact memoization constructions", sum(r["constructed"] for r in rows_memo), arms["exact_signature_dp"]["constructed"])

if failures:
    print("PARITY FAILED:", failures)
    sys.exit(1)
print("PARITY OK")
