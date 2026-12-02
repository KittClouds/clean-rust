"""Exercise the replay entry point using invented data outside the workspace."""

import hashlib
import json
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write(root, name, value):
    path = root / f"{name}.json"
    path.write_text(json.dumps(value), encoding="utf-8")
    return {"path": str(path), "sha256": sha(path)}


def exercise(binary, root):
    ids = ("invented-ordinary", "invented-adversarial")
    workload = write(root, "workload", {
        "contract": "phoenix.qps.residual-workload/v1", "snapshot": "invented",
        "kind": "fixture", "depths": [24, 32], "primary_depth": 32,
        "item_budget": 24, "byte_budget": 32768, "shortlist_cap": 12,
        "passages": [{"id": 1, "locator": {"source": "invented", "version": "1", "start_byte": 0},
                      "text": "The invented log lists a copper lantern.", "attachment_bytes": 0}],
        "queries": [{"id": query, "family": query, "text": "Who borrowed the copper lantern?",
                     "shape": "single_state"} for query in ids],
    })
    witnesses = write(root, "witnesses", {
        "contract": "phoenix.qps.residual-witnesses/v1", "snapshot": "invented",
        "adjudication_ref": "invented",
        "judgments": [{"query_id": query, "outcome": "insufficient", "alternatives": []} for query in ids],
    })
    hashes = {"workload_sha256": workload["sha256"], "witnesses_sha256": witnesses["sha256"]}
    binding = {
        "workload": workload, "witnesses": witnesses,
        "config": write(root, "config", {
            "contract": "phoenix.wild02.frozen-config/v1",
            "frozen_primary_id": "PCW_Omega_v2", "kleene_tau": 0.75,
            **{f"terminal_{key}": value for key, value in hashes.items()},
        }),
        "split_manifest": write(root, "split", {"splits": [
            {"split": "terminal_wild", "seed": 0, "passages": 1, "queries": 2,
             "ordinary_queries": 1, "adversarial_queries": 1, **hashes},
        ]}),
        "query_metadata": write(root, "metadata", [
            {"query_id": ids[0], "track": "ordinary", "regime": "Ord8_Insufficient", "subcase": "invented"},
            {"query_id": ids[1], "track": "adversarial", "regime": "Adv2_CodeFree_Alias_Paraphrase", "subcase": "invented"},
        ]),
    }
    good = write(root, "binding", binding)
    for suffix in ("first", "repeat"):
        subprocess.run([binary, good["path"], root / suffix], check=True)
    first, repeat = root / "first", root / "repeat"
    assert sha(first / "decisions.json") == sha(repeat / "decisions.json")
    rows = json.loads((first / "decisions.json").read_bytes())
    assert [record["query_id"] for record in rows] == list(ids)
    assert all(not row["sufficient_claim"] and not row["false_sufficiency"] for row in rows)
    assert all(row["outcome"] == "insufficient" for row in rows)
    receipt = json.loads((first / "replay-receipt.json").read_bytes())
    assert receipt["primary_records"] == len(ids)
    assert receipt["decisions_sha256"] == sha(first / "decisions.json")
    assert receipt["metrics_sha256"] == sha(first / "metrics.json")
    helper = Path(__file__).with_name("historical_reference.py")
    history = write(root, "synthetic-history", {"terminal": {"PCW_Omega_v2": rows}})
    command = [sys.executable, helper, history["path"], history["sha256"]]
    metadata_output = root / "projected.json"
    subprocess.run([*command, metadata_output], check=True)
    assert json.loads(metadata_output.read_bytes()) == json.loads(Path(binding["query_metadata"]["path"]).read_bytes())
    receipt_file = first / "replay-receipt.json"
    options = ["--replay-receipt", receipt_file, "--replay-receipt-sha256", sha(receipt_file)]
    comparison = root / "compared.json"
    subprocess.run([*command, comparison, *options], check=True)
    assert json.loads(comparison.read_bytes())["saved_field_parity"]
    rows[0]["sufficient_claim"] = True
    changed = write(root, "synthetic-changed-history", {"terminal": {"PCW_Omega_v2": rows}})
    comparison = root / "changed-compared.json"
    refused = subprocess.run([sys.executable, helper, changed["path"], changed["sha256"], comparison, *options])
    assert refused.returncode == 1
    assert json.loads(comparison.read_bytes())["field_mismatch_counts"] == {"sufficient_claim": 1}
    refused = subprocess.run([binary, good["path"], first], capture_output=True)
    assert refused.returncode and b"Replay destination already exists" in refused.stderr
    assert sha(first / "decisions.json") == receipt["decisions_sha256"]
    binding["workload"]["sha256"] = "0" * 64
    bad = write(root, "bad-binding", binding)
    refused = subprocess.run([binary, bad["path"], root / "bad-output"], capture_output=True)
    assert refused.returncode and b"Input SHA-256 mismatch" in refused.stderr
    assert not (root / "bad-output").exists()
    assert sha(Path(workload["path"])) == hashes["workload_sha256"]
    print(json.dumps({"status": "PASS", "primary_records": len(rows),
                      "repeat_parity": True, "saved_field_comparison": True, "existing_output_refused": True,
                      "bad_hash_refused": True, "protected_inputs_used": False,
                      "binary_sha256": sha(binary)}))


if __name__ == "__main__":
    with TemporaryDirectory(prefix="wild02-replay-smoke-") as temp:
        exercise(Path(sys.argv[1]).resolve(strict=True), Path(temp))
