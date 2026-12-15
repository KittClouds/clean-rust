import hashlib
import json
import pathlib
import struct

ROOT = pathlib.Path(__file__).resolve().parents[1]
DATA = ROOT / "data" / "gf05r-populations"
MANIFEST = DATA / "POPULATION-MANIFEST-GF05R-V02.json"
RECEIPT = ROOT / "results" / "GF05R-COMPUTATIONAL-RECEIPT-V02.json"
OUTPUT = ROOT / "results" / "GF05R-INDEPENDENT-PARITY-RECEIPT-V01.json"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def answer_digest(answers):
    h = hashlib.sha256()
    h.update(struct.pack("<Q", len(answers)))
    for answer in answers:
        h.update(struct.pack("<I", len(answer)))
        for candidate_id in answer:
            h.update(struct.pack("<Q", candidate_id))
    return h.hexdigest()


manifest_bytes = MANIFEST.read_bytes()
manifest = json.loads(manifest_bytes)
receipt_bytes = RECEIPT.read_bytes()
receipt = json.loads(receipt_bytes)
if receipt["input_population_manifest_sha256"] != sha(manifest_bytes):
    raise SystemExit("receipt is not bound to corrected frozen population manifest")

checks = []
for entry in manifest["populations"]:
    path = ROOT / entry["file"]
    payload = path.read_bytes()
    if sha(payload) != entry["sha256"] or len(payload) != entry["bytes"]:
        raise SystemExit(f"frozen population hash mismatch: {path}")
    fixture = json.loads(payload)
    if len(fixture["actions"]) != entry["actions"]:
        raise SystemExit(f"action count mismatch: {path}")
    active = set(fixture["initial_active"])
    vectors = [row[:] for row in fixture["candidate_vectors"]]
    answers = []
    for expected_step, action in enumerate(fixture["actions"]):
        if action["step"] != expected_step or not action.get("complete", False):
            raise SystemExit(f"incomplete or unordered action: {path} step {expected_step}")
        candidate_id = action["candidate_id"]
        kind = action["kind"]
        if kind == "insert":
            if candidate_id in active:
                raise SystemExit("duplicate active identity in insert control")
            vectors[candidate_id] = action["vector"][:]
            active.add(candidate_id)
        elif kind == "update":
            if candidate_id not in active:
                raise SystemExit("update of inactive identity")
            vectors[candidate_id] = action["vector"][:]
        elif kind == "delete":
            if candidate_id not in active:
                raise SystemExit("delete of inactive identity")
            active.remove(candidate_id)
        else:
            raise SystemExit(f"unknown mutation kind {kind}")
        ranked = sorted(
            ((sum(q * v for q, v in zip(fixture["query"], vectors[i])), i) for i in active),
            key=lambda pair: (-pair[0], pair[1]),
        )
        answers.append([candidate_id for _, candidate_id in ranked[: fixture["topk"]]])
    digest = answer_digest(answers)
    pop_receipt = next(p for p in receipt["populations"] if p["role"] == fixture["role"])
    if pop_receipt["oracle_score_evaluations"] < len(answers):
        raise SystemExit("Rust oracle evaluation count is unexpectedly small")
    policies = []
    for result in pop_receipt["strategy_results"]:
        if result["oracle_trace_sha256"] != digest or result["observed_trace_sha256"] != digest:
            raise SystemExit(
                f"independent Python ranking digest mismatch for {fixture['role']} {result['policy']} {result['capacity']}"
            )
        if result["counters"]["exact_mismatches"] != 0 or not result["matches_independent_oracle"]:
            raise SystemExit("Rust comparator reports a mismatch")
        policies.append(
            {
                "policy": result["policy"],
                "capacity": result["capacity"],
                "steps": result["counters"]["actions"],
                "oracle_digest_matches_python": True,
            }
        )
    checks.append(
        {
            "role": fixture["role"],
            "input_sha256": entry["sha256"],
            "candidate_universe": len(fixture["candidate_vectors"]),
            "initial_active": len(fixture["initial_active"]),
            "actions": len(answers),
            "exact_topk_decisions": sum(len(a) for a in answers),
            "python_oracle_sha256": digest,
            "candidate_policies_verified": len(policies),
            "policies": policies,
        }
    )

if any(p["exact_mismatch_total"] != 0 for p in receipt["populations"]):
    raise SystemExit("receipt aggregate has a nonzero mismatch")
if any(r["exact_mismatches"] != 0 for r in receipt["inherited_gf05_regression"]):
    raise SystemExit("inherited GF-05 regression mismatch")

result = {
    "schema": "gf05r.independent-parity.v1",
    "run_id": receipt["run_id"],
    "python_version": __import__("sys").version.split()[0],
    "rust_receipt_sha256": sha(receipt_bytes),
    "population_manifest_sha256": sha(manifest_bytes),
    "independent_method": "Python arbitrary-precision integer dot products, full active-universe sort, deterministic ID tie order, and canonical answer digest",
    "population_checks": checks,
    "inherited_gf05_a005": {
        "receipt": "results/inherited-gf05-a005/GF05-INDEPENDENT-PARITY-RECEIPTS-V01.json",
        "ranking_updates_verified": 144,
        "mismatches": 0,
        "method": "prior independent NumPy int64 score plus Python tie-order control",
    },
    "overall": "PASS_ZERO_MISMATCHES",
    "qualification": "HOLD",
}
OUTPUT.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8", newline="")
print(json.dumps({"receipt": str(OUTPUT), "sha256": sha(OUTPUT.read_bytes()), "verified": sum(x["candidate_policies_verified"] for x in checks)}, indent=2))
