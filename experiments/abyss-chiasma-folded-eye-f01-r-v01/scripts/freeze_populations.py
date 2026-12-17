import json
import random
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GENERATOR = "f01r-popgen-v1"
DIMS = {
    "DEV": (2, 8, 32),
    "SELECT": (8, 32),
    "STRESS": (2, 8, 32, 768),
}
SEEDS = {"DEV": 16012026, "SELECT": 16022026, "STRESS": 16032026}
CASES = 48

def finite_bits(rng):
    sign = rng.getrandbits(1) << 31
    exponent = rng.randrange(0, 255)
    fraction = rng.getrandbits(23)
    return sign | (exponent << 23) | fraction

def main():
    summary = []
    for name, dims in DIMS.items():
        rng = random.Random(SEEDS[name])
        path = ROOT / "data" / f"{name}.jsonl"
        with path.open("w", encoding="utf-8", newline="\n") as out:
            for case in range(CASES):
                dim = dims[case % len(dims)]
                q = [finite_bits(rng) for _ in range(dim)]
                x = [finite_bits(rng) for _ in range(dim)]
                q_count = min(dim, 1 + rng.randrange(0, min(7, dim)))
                x_count = min(dim, 1 + rng.randrange(0, min(7, dim)))
                qi = sorted(rng.sample(range(dim), q_count))
                xi = sorted(rng.sample(range(dim), x_count))
                q_edits = [[i, finite_bits(rng)] for i in qi]
                x_edits = [[i, finite_bits(rng)] for i in xi]
                rec = {
                    "population": name, "generator": GENERATOR, "seed": SEEDS[name],
                    "case": case, "dimension": dim, "query_bits": q, "item_bits": x,
                    "query_edits": q_edits, "item_edits": x_edits
                }
                out.write(json.dumps(rec, separators=(",", ":"), sort_keys=True) + "\n")
        data = path.read_bytes()
        import hashlib
        summary.append({
            "population": name, "file": f"data/{name}.jsonl", "cases": CASES,
            "dimensions": sorted(set(DIMS[name])), "seed": SEEDS[name],
            "generator": GENERATOR, "bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest()
        })
    manifest = {
        "schema": "CHIASMA-F01R-POPULATION-FREEZE-V01",
        "campaign": "abyss-chiasma-folded-eye-f01-r-v01",
        "frozen_before_candidate_evaluation": True,
        "runtime_expected_answers_present": False,
        "populations": summary,
        "control_fixture": "controls/ADVERSARIAL-CONTROLS-V01.json"
    }
    (ROOT / "POPULATION-MANIFEST-V01.json").write_text(
        json.dumps(manifest, indent=2) + "\n", encoding="utf-8"
    )
    print(json.dumps(manifest, sort_keys=True))

if __name__ == "__main__":
    main()
