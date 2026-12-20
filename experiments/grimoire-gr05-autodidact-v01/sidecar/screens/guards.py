"""WP-B screen: counterexample-only guard acquisition (G1 single rectangle, G2 disjunction) against the oracle.

    python -B sidecar/screens/guards.py <receipt.json>

Coverage and false-world counts are computed after the fact from the hidden domain. The learners never see them.
The per-pair means are reported next to the handoff reference (dive controls) for parity.
"""
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / "ad"))

from guards import Verifier, equality_domains, learn_g1, learn_g2, rectangles  # noqa: E402

V = 3
BUDGET = 10_000


def score(guard_bits, eq):
    valid = eq.bit_count()
    covered = (guard_bits & eq).bit_count()
    return {
        "valid_worlds": valid,
        "guard_worlds": guard_bits.bit_count(),
        "coverage": covered / valid if valid else 1.0,
        "false_worlds": (guard_bits & ~eq).bit_count(),
    }


def main(out_path):
    ws, full, pairs, domains = equality_domains(V, pairs_size=7)
    _, cands = rectangles(V)
    per_domain = []
    for eq, members in domains.items():
        row = {"domain_valid_worlds": eq.bit_count(), "pairs": len(members)}
        v1 = Verifier(eq)
        g1, cex1 = learn_g1(cands, v1, BUDGET)
        bits1 = g1[0] if g1 else 0
        row["G1"] = {**score(bits1, eq), "verifier_calls": v1.calls, "counterexamples": len(cex1), "rectangles": len(g1)}
        v2 = Verifier(eq)
        g2, cex2 = learn_g2(cands, v2, BUDGET)
        union = 0
        for b in g2:
            union |= b
        row["G2"] = {**score(union, eq), "verifier_calls": v2.calls, "counterexamples": len(cex2), "rectangles": len(g2)}
        row["oracle"] = {"coverage": 1.0, "false_worlds": 0, "table_entries": eq.bit_count()}
        per_domain.append(row)

    n_pairs = sum(d["pairs"] for d in per_domain)

    def weighted(key, field):
        return sum(d[key][field] * d["pairs"] for d in per_domain) / n_pairs

    summary = {
        "false_universal_pairs": n_pairs,
        "distinct_equality_domains": len(per_domain),
        "G1_exact_domains": sum(d["G1"]["coverage"] == 1.0 for d in per_domain),
        "G1_mean_coverage_per_pair": weighted("G1", "coverage"),
        "G1_mean_counterexamples_per_pair": weighted("G1", "counterexamples"),
        "G1_max_counterexamples": max(d["G1"]["counterexamples"] for d in per_domain),
        "G1_false_worlds_total": sum(d["G1"]["false_worlds"] for d in per_domain),
        "G2_exact_domains": sum(d["G2"]["coverage"] == 1.0 for d in per_domain),
        "G2_mean_coverage_per_pair": weighted("G2", "coverage"),
        "G2_mean_rectangles": sum(d["G2"]["rectangles"] for d in per_domain) / len(per_domain),
        "G2_mean_verifier_calls": sum(d["G2"]["verifier_calls"] for d in per_domain) / len(per_domain),
        "G2_false_worlds_total": sum(d["G2"]["false_worlds"] for d in per_domain),
        "G1_mean_verifier_calls": sum(d["G1"]["verifier_calls"] for d in per_domain) / len(per_domain),
        "oracle_mean_table_entries": sum(d["oracle"]["table_entries"] for d in per_domain) / len(per_domain),
    }
    result = {"scope": "WP-B screen on exposed classical-equivalent pairs (3 atoms); not held-out", "summary": summary, "domains": per_domain}
    pathlib.Path(out_path).write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main(sys.argv[1])
