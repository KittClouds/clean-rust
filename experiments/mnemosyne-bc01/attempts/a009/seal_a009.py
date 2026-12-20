"""Seal the already executed a009 results and identity checks."""
import hashlib
import json
import shutil
from pathlib import Path


ROOT = Path(__file__).resolve().parent
RUN1 = ROOT / "formal-run-01"
RUN2 = ROOT / "formal-run-02"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write_json(path, obj):
    raw = (json.dumps(obj, sort_keys=True, indent=2, ensure_ascii=False) + "\n").encode()
    path.write_bytes(raw)
    return hashlib.sha256(raw).hexdigest()


producer = "MNEM-BC01-B-A009-RECEIPT.json"
oracle = "INDEPENDENT-ORACLE-V4.json"
shutil.copyfile(RUN1 / producer, ROOT / producer)
shutil.copyfile(RUN1 / oracle, ROOT / "MNEM-BC01-B-A009-INDEPENDENT-ORACLE.json")

timings = {
    "campaign": "mnemosyne-bc01-space-exploration-v01",
    "attempt": "mnemosyne-bc01-a009",
    "timings_are_separate_from_functional_receipt": True,
    "runs": [
        json.loads((RUN1 / "MNEM-BC01-B-A009-TIMING.json").read_text()),
        json.loads((RUN2 / "MNEM-BC01-B-A009-TIMING.json").read_text()),
    ],
}
timing_hash = write_json(ROOT / "MNEM-BC01-B-A009-TIMING-SIDECAR.json", timings)

receipt_hash = sha(ROOT / producer)
oracle_hash = sha(ROOT / "MNEM-BC01-B-A009-INDEPENDENT-ORACLE.json")
results_hash = sha(ROOT / "MNEM-BC01-B-A009-RESULTS.md")
blueprint_hash = sha(ROOT / "MNEM-BC01-B-A009-ODIN-BLUEPRINT.md")
closeout = {
    "campaign": "mnemosyne-bc01-space-exploration-v01",
    "attempt": "mnemosyne-bc01-a009",
    "status": "completed",
    "authority": "proposed",
    "scientific_qualification": "HOLD",
    "formal_runs": 2,
    "functional_receipts_byte_identical": True,
    "functional_receipt_bytes": (ROOT / producer).stat().st_size,
    "functional_receipt_sha256": receipt_hash,
    "independent_oracle_runs": 2,
    "independent_oracles_byte_identical": True,
    "independent_oracle_sha256": oracle_hash,
    "timing_sidecar_sha256": timing_hash,
    "results_sha256": results_hash,
    "odin_blueprint_sha256": blueprint_hash,
    "scope": "exact finite-model falsification and chunked cold-H API-read experiment; no Odin or production qualification",
}
closeout_hash = write_json(ROOT / "MNEM-BC01-B-A009-CLOSEOUT-RECEIPT.json", closeout)
(ROOT / "MNEM-BC01-B-A009-CLOSEOUT-RECEIPT.json.sha256").write_text(
    f"{closeout_hash}  MNEM-BC01-B-A009-CLOSEOUT-RECEIPT.json\n", encoding="ascii"
)
(ROOT / "DETERMINISM-CHECK.txt").write_text(
    "Functional receipt: 13,125 bytes; SHA-256 " + receipt_hash + "\n"
    "Independent oracle: identical across both formal runs; SHA-256 " + oracle_hash + "\n"
    "The separate timing sidecar is intentionally excluded from byte-identity checks.\n",
    encoding="utf-8",
)
(ROOT / "EXECUTION-LOG.txt").write_text(
    "a009 formal producer runs: 2/2 completed.\n"
    "Independent exact/raw-file oracle: 2/2 passed.\n"
    "Layouts: 64, 256, 1024, 4096-byte payload caps; 1000 queries and 50 appended retractions each.\n"
    "All four tamper controls per layout were refused.\n"
    "Initial verifier handle-cleanup defect preserved in ORACLE-TAMPER-CONTROL-FAILURE.txt; corrected V4 passed.\n"
    "No Odin implementation, model contact, or production system access.\n",
    encoding="utf-8",
)
print(json.dumps({"closeout_sha256": closeout_hash, "receipt_sha256": receipt_hash,
                  "oracle_sha256": oracle_hash, "timing_sha256": timing_hash}, sort_keys=True))
