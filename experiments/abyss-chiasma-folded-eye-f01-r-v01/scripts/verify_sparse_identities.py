from fractions import Fraction
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

def value(bits):
    sign = -1 if bits >> 31 else 1
    exponent = (bits >> 23) & 0xff
    fraction = bits & 0x7fffff
    if exponent == 0xff:
        raise ValueError("nonfinite fixture input")
    if exponent == 0:
        return sign * Fraction(fraction, 1 << 149)
    mantissa = (1 << 23) | fraction
    power = exponent - 150
    return sign * (Fraction(mantissa << power, 1) if power >= 0 else Fraction(mantissa, 1 << -power))

def parse_bits(text):
    return [] if not text else [int(x, 16) for x in text.split(",")]

def parse_edits(text):
    if not text:
        return []
    return [(int(i), int(bits, 16)) for i, bits in (x.split(":") for x in text.split(","))]

def main():
    manifest = json.loads((ROOT / "POPULATION-MANIFEST-V01.json").read_text(encoding="utf-8"))
    totals = {k: {"rows": 0, "replacement_products": 0, "delta_products": 0,
                  "query_edits": 0, "item_edits": 0, "overlap_coordinates": 0,
                  "identities_checked": 0} for k in ("DEV", "SELECT", "STRESS")}
    digests = {}
    for name in totals:
        path = ROOT / "data" / f"{name}.tsv"
        raw = path.read_bytes()
        entry = next(x for x in manifest["populations"] if x["population"] == name)
        digest = hashlib.sha256(raw).hexdigest()
        if digest != entry["native_fixture_sha256"]:
            raise AssertionError(f"{name}: frozen fixture hash mismatch")
        digests[name] = digest
        for line in raw.decode("ascii").splitlines():
            pop, case, dim, q_text, x_text, qe_text, xe_text = line.split("|")
            q_bits, x_bits = parse_bits(q_text), parse_bits(x_text)
            q, x = [value(b) for b in q_bits], [value(b) for b in x_bits]
            qe, xe = parse_edits(qe_text), parse_edits(xe_text)
            if len({i for i, _ in qe}) != len(qe) or len({i for i, _ in xe}) != len(xe):
                raise AssertionError(f"{name}/{case}: duplicate edit")
            q2_bits, x2_bits = q_bits.copy(), x_bits.copy()
            for i, b in qe:
                q2_bits[i] = b
            for i, b in xe:
                x2_bits[i] = b
            q2, x2 = [value(b) for b in q2_bits], [value(b) for b in x2_bits]
            old_score = sum((a * b for a, b in zip(q, x)), Fraction(0))
            new_score = sum((a * b for a, b in zip(q2, x2)), Fraction(0))
            replacement_delta = sum((q2[i] * x2[i] - q[i] * x[i]
                                     for i in range(int(dim))), Fraction(0))
            delta_identity = sum(((q2[i] - q[i]) * x[i] + q2[i] * (x2[i] - x[i])
                                  for i in range(int(dim))), Fraction(0))
            if new_score - old_score != replacement_delta or replacement_delta != delta_identity:
                raise AssertionError(f"{name}/{case}: sparse identities disagree")
            q_set, x_set = {i for i, _ in qe}, {i for i, _ in xe}
            acc = totals[name]
            acc["rows"] += 1
            acc["replacement_products"] += 2 * len(q_set | x_set)
            acc["delta_products"] += len(q_set) + len(x_set)
            acc["query_edits"] += len(q_set)
            acc["item_edits"] += len(x_set)
            acc["overlap_coordinates"] += len(q_set & x_set)
            acc["identities_checked"] += 1
    result = {
        "schema": "CHIASMA-F01R-SPARSE-IDENTITY-PARITY-V01",
        "campaign": "abyss-chiasma-folded-eye-f01-r-v01",
        "status": "SUCCESSOR_EVIDENCE__SCOPED",
        "reference": "Independent Python Fraction binary32 decoder and exact rational dot products",
        "identities": {
            "replacement": "sum_k(Q_k*X_k - q_k*x_k)",
            "signed_delta": "sum_k((Q_k-q_k)*x_k + Q_k*(X_k-x_k))"
        },
        "mismatches": 0,
        "population_counts": totals,
        "frozen_input_sha256": digests,
        "interpretation": "Product counts are logical arithmetic counts, not measured runtime. Candidate native transport currently uses two products per changed union coordinate; the signed-delta identity uses one product per query edit plus one per item edit."
    }
    out = ROOT / "results" / "SPARSE-IDENTITY-PARITY-V01.json"
    out.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(result, sort_keys=True))

if __name__ == "__main__":
    main()
