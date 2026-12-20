from __future__ import annotations

import hashlib
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
CORPUS = Path(r"D:\northstar-mt5-corpus\osv1-mt5-freeze-v1\furnace\corpus")


def load(name: str):
    return json.loads((HERE / name).read_text(encoding="utf-8-sig"))


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(8 * 1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


mapping = load("HOLDOUT-AND-SPLIT-MAP.json")
census = load("DEV-CENSUS-RAW.json")
causal = load("CAUSAL-AVAILABILITY-CONTRACT.json")
atr = load("ATR-FRAME-VERIFICATION.json")
a008 = load("A008-SLICE-CONTRACT.json")

assert mapping["disposition"] == "PASS"
assert mapping["furnace_corpus_directory_count"] == 20
assert mapping["dev_certified_count"] == 20
assert mapping["reserved_range_count"] == 12
assert mapping["dev_reserved_overlap_count"] == 0
allowed = {x["run_key"] for x in mapping["dev_runs"]}
assert len(allowed) == 20
assert {p.name for p in CORPUS.iterdir() if p.is_dir()} == allowed

bindings = census["file_bindings"]
assert len(bindings) == 200
verified, errors = [], []
for b in bindings:
    assert b["run_key"] in allowed
    rel = Path(b["relative_path"])
    path = (CORPUS / rel).resolve()
    assert path.is_relative_to(CORPUS.resolve())
    if not path.is_file():
        errors.append({"path": b["relative_path"], "error": "missing"})
        continue
    stat = path.stat()
    actual = sha(path)
    if stat.st_size != b["bytes"] or actual != b["sha256"]:
        errors.append({"path": b["relative_path"], "error": "binding mismatch"})
    verified.append({"run_key": b["run_key"], "relative_path": b["relative_path"],
                     "bytes": b["bytes"], "sha256": b["sha256"]})
assert not errors, errors[:3]

schema_classes = {}
column_total = 0
for table, cols in causal["schemas"].items():
    schema_classes[table] = {}
    names = set()
    for col in cols:
        assert col["class"] in {
            "CAUSAL_PRE_EVENT_FEATURE", "CONTEXT_FRAME",
            "DELAYED_OUTCOME_OR_LABEL", "IDENTIFIERS_AND_PROVENANCE"
        }
        assert col["column"] not in names
        names.add(col["column"])
        schema_classes[table][col["class"]] = schema_classes[table].get(col["class"], 0) + 1
        column_total += 1
assert len(causal["schemas"]) == 10 and column_total == 439
assert causal["admission"]["candidate_pre_event_fields_classified"] == 85
assert causal["admission"]["pre_event_columns_admitted"] == 0
assert causal["admission"]["unverified_lookahead_columns_admitted"] == 0

assert len(a008["input_file_bindings"]) == 70
assert a008["instruments"] == {"primary": "US500", "transfer": "DE40"}
assert a008["source_budget"]["chunk_payload_cap_bytes"] == 4096
assert a008["causal_firewall"]["pre_event_columns_admitted"] == 0
assert a008["slice_disposition"] == "LOCKED_DEV_SLICE; no model fitting occurred"
assert all(x["run_key"] in allowed for x in a008["input_file_bindings"])
assert all((CORPUS / x["relative_path"]).resolve().is_relative_to(CORPUS.resolve())
           for x in a008["input_file_bindings"])

phase13 = mapping["separate_sealed_holdout_bundles_metadata_only"]
assert phase13 and all(x["status"] == "SEALED" and len(x["runs"]) == 12 for x in phase13)
assert mapping["raw_payloads_read_before_this_map"].startswith("No payloads read by N05")

class_counts = {}
for table, values in schema_classes.items():
    for cls, n in values.items():
        class_counts[cls] = class_counts.get(cls, 0) + n

access = {
    "contract": "NORTHSTAR_N05_ACCESS_LEDGER_V1",
    "scope": "N05 only; source payloads restricted to HOLDOUT-AND-SPLIT-MAP.json dev_runs",
    "holdout_firewall": {
        "reserved_ranges": mapping["reserved_range_count"],
        "dev_certified_run_directories": len(allowed),
        "dev_reserved_overlap_count": mapping["dev_reserved_overlap_count"],
        "reserved_or_unmapped_payload_files_opened_by_N05": 0,
        "enforcement": [
            "HOLDOUT-AND-SPLIT-MAP.json was written before N05 raw-payload passes.",
            "run_census.py compares the actual corpus directory-name set with the 20 certified run keys before opening TSVs.",
            "All census, sentinel, feature-rank, and ATR inputs are validated as descendants of the certified corpus root and members of dev_runs.",
            "All 200 current payload bindings were re-hashed and matched byte length and SHA-256."
        ],
        "prior_n0_disclosure": {
            "sample_reads_preceded_n05_map": True,
            "exact_legacy_file_list_preserved": False,
            "classification_after_authoritative_map": "sampled furnace/corpus directories are among the 20 DEV_CERTIFIED run keys; no reserved holdout directory was in the mapped corpus directory set",
            "phase13_and_phase13r_payloads_touched": False
        }
    },
    "source_passes": [
        {"pass": "header_schema_inventory", "files": 200, "payload_scope": "allowlisted dev_runs only"},
        {"pass": "streaming census and per-file SHA binding", "files": 200, "bytes": census["input_total_bytes"], "payload_scope": "allowlisted dev_runs only"},
        {"pass": "literal EMPTY_VALUE and DBL_MAX token scan", "files": 200, "bytes": census["input_total_bytes"], "payload_scope": "allowlisted dev_runs only"},
        {"pass": "complete-case full-support feature rank", "files": sum(x["table"] == "features" for x in bindings), "payload_scope": "allowlisted dev_runs only"},
        {"pass": "ATR serialization-envelope verification", "runs": 7, "node_files": 7, "run_metadata_files": 7, "payload_scope": "US500/DE40 DEV_CERTIFIED only"},
        {"pass": "A008 selected-slice bindings", "files": len(a008["input_file_bindings"]), "payload_scope": "US500/DE40 DEV_CERTIFIED only"}
    ],
    "metadata_reads": [
        {"source": x["path"], "sha256": x["sha256"], "mode": "metadata or authority record only"}
        for x in mapping["source_evidence"]
    ],
    "verified_dev_payload_bindings": verified,
    "verified_dev_payload_file_count": len(verified),
    "verified_dev_payload_bytes": sum(x["bytes"] for x in verified),
    "column_class_counts": class_counts,
    "column_total": column_total,
    "disposition": "PASS_WITH_PRIOR_N0_FILE_LIST_LIMITATION"
}
(HERE / "N05-ACCESS-LEDGER.json").write_text(
    json.dumps(access, sort_keys=True, indent=2) + "\n", encoding="utf-8"
)
print(json.dumps({"verified_files": len(verified), "bytes": sum(x["bytes"] for x in verified),
                  "columns": column_total, "class_counts": class_counts,
                  "access_ledger_sha256": sha(HERE / "N05-ACCESS-LEDGER.json")}, sort_keys=True))
