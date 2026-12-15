"""Versioned correction for IA04 candidate-panel count metadata only."""
from __future__ import annotations

import copy
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
IA04 = PHASE / "IA04"
SEEDS = (101, 202, 303)


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def read(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def write_once(path: Path, text: str) -> None:
    if path.exists():
        if path.read_text(encoding="utf-8") != text:
            raise FileExistsError(f"refusing to overwrite {path}")
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")


def json_once(path: Path, value) -> None:
    write_once(path, json.dumps(value, indent=2, sort_keys=True) + "\n")


def main() -> None:
    atlas_v1_path = IA04 / "IA04-CANDIDATE-SELECTION-ATLAS.json"
    comparison_v2_path = IA04 / "IA04-RESULTS-AND-COMPARISON-V02.json"
    atlas_v1 = read(atlas_v1_path)
    comparison_v2 = read(comparison_v2_path)

    rows = comparison_v2["candidate_comparison"]["candidate_comparison"]
    observed = {
        name: [row["gold_mentions"] for row in rows[name]]
        for name in ("P2", "IA04-V2")
    }
    if observed != {"P2": [3620] * 3, "IA04-V2": [3620] * 3}:
        raise ValueError(f"unexpected locked per-seed gold counts: {observed}")
    if "360 gold mentions" not in atlas_v1["panel"]:
        raise ValueError("expected stale V01 panel description was not found")

    atlas_v2 = copy.deepcopy(atlas_v1)
    atlas_v2["schema"] = "kestrel.ia04.candidate-selection-atlas.v2"
    atlas_v2["supersedes"] = "IA04-CANDIDATE-SELECTION-ATLAS.json"
    atlas_v2["version_note"] = (
        "Corrects only the stale gold-mention count in the panel description. "
        "Candidate scores, decisions, labels, and metrics are unchanged."
    )
    atlas_v2["panel"] = (
        "640 previously inspected DEV documents; 3,620 gold mentions per seed "
        "evaluation; all valid spans width 1..32; same candidate ordering across "
        "matched P2/IA04 seeds"
    )
    atlas_v2["panel_counts"] = {
        "documents_per_seed_evaluation": 640,
        "gold_mentions_per_seed_evaluation": 3620,
        "seeds": list(SEEDS),
        "interpretation": (
            "The same 3,620 gold mentions are evaluated under each seed; do not "
            "sum them across seeds as distinct mentions."
        ),
    }
    atlas_v2_path = IA04 / "IA04-CANDIDATE-SELECTION-ATLAS-V02.json"
    json_once(atlas_v2_path, atlas_v2)

    comparison_v3 = copy.deepcopy(comparison_v2)
    comparison_v3["schema"] = "kestrel.ia04.results-comparison.v3"
    comparison_v3["supersedes"] = "IA04-RESULTS-AND-COMPARISON-V02.json"
    comparison_v3["version_note"] = (
        "Retains V02's corrected baseline score-file hashes and replaces the "
        "stale candidate-panel description (360) with the locked 3,620 gold "
        "mentions per 640-document seed evaluation. No scientific values changed."
    )
    comparison_v3["candidate_comparison"] = atlas_v2
    comparison_v3_path = IA04 / "IA04-RESULTS-AND-COMPARISON-V03.json"
    json_once(comparison_v3_path, comparison_v3)

    # Verify this is metadata-only before recording the correction.
    for model in comparison_v2["models"]:
        if comparison_v2["models"][model]["summary"] != comparison_v3["models"][model]["summary"]:
            raise AssertionError(f"model metrics changed for {model}")
        for old, new in zip(
            comparison_v2["models"][model]["seed_results"],
            comparison_v3["models"][model]["seed_results"],
            strict=True,
        ):
            if old["prediction_sha256"] != new["prediction_sha256"]:
                raise AssertionError(f"prediction lock changed for {model}/{old['seed']}")

    note_path = IA04 / "IA04-PANEL-METADATA-CORRECTION-V01.md"
    note = f"""# IA04 Candidate Panel Metadata Correction V01

**Disposition:** Versioned descriptive-metadata correction; no scoring or scientific result changed.

The V01 candidate atlas and V02 comparison described a 640-document DEV panel with 360 gold mentions. Their per-seed candidate records consistently report 3,620 gold mentions for each of seeds 101, 202, and 303. The 360 value was stale descriptive metadata, consistent with the separate 360-mention IA02 anatomy panel; it was not the IA04 candidate-evaluation denominator.

Atlas V02 and comparison V03 now state **3,620 gold mentions per 640-document seed evaluation**. The same gold set is reused across the three seeds; it is not 10,860 distinct mentions. Candidate scores, model predictions, labels, metrics, and decision locks are unchanged from comparison V02.

## Preserved identities

- Atlas V01 SHA-256: `{sha(atlas_v1_path)}`.
- Atlas V02 SHA-256: `{sha(atlas_v2_path)}`.
- Comparison V02 SHA-256: `{sha(comparison_v2_path)}`.
- Comparison V03 SHA-256: `{sha(comparison_v3_path)}`.

This correction checked the count consistency in the locked comparison records. It did not independently re-verify all files in the 363-entry manifest or replay checkpoints.
"""
    write_once(note_path, note)

    ledger = IA04 / "IA04-DEVELOPMENT-ITERATIONS.jsonl"
    records = [json.loads(line) for line in ledger.read_text(encoding="utf-8").splitlines() if line.strip()]
    iteration = "IA04-CANDIDATE-PANEL-METADATA-CORRECTION-V01"
    if not any(record.get("iteration") == iteration for record in records):
        record = {
            "schema": "kestrel.ia04.development-iteration.v1",
            "iteration": iteration,
            "status": "completed_versioned_metadata_correction",
            "supersedes": "IA04-CANDIDATE-SELECTION-ATLAS.json",
            "corrected_atlas": atlas_v2_path.name,
            "supersedes_comparison": comparison_v2_path.name,
            "corrected_comparison": comparison_v3_path.name,
            "correction_note_sha256": sha(note_path),
            "metric_or_prediction_changes": False,
            "checkpoint_replay": "not performed",
            "full_manifest_reverification": "not performed",
        }
        with ledger.open("a", encoding="utf-8", newline="\n") as stream:
            stream.write(json.dumps(record, sort_keys=True) + "\n")

    # Preserve the prior handoff, then update only the metadata lineage statement.
    handoff_path = PHASE / "KESTREL-IA02-IA04-SCIENTIST-HANDOFF.md"
    handoff_v2_path = PHASE / "KESTREL-IA02-IA04-SCIENTIST-HANDOFF-V02.md"
    current = handoff_path.read_text(encoding="utf-8")
    if not handoff_v2_path.exists():
        handoff_v2_path.write_text(current, encoding="utf-8", newline="\n")
    old_note = (
        "A versioned provenance correction preserves comparison V01 and uses V02 to point baseline score hashes at the actual scored files; metrics and predictions are unchanged."
    )
    new_note = (
        "Comparison V02 corrects baseline score-file hashes. Comparison V03 additionally corrects the stale panel description from 360 to 3,620 gold mentions per 640-document seed evaluation, matching every seed record; neither correction changes metrics, labels, or prediction locks. This pass did not independently re-verify all 363 manifest entries or replay checkpoints."
    )
    current = current.replace(old_note, new_note)
    current = current.replace(
        "`IA04/IA04-RESULTS-AND-COMPARISON-V02.json`. V02 supersedes V01 only for correcting mislabeled baseline pipeline-score hashes; all scientific metrics and predictions are unchanged.",
        "`IA04/IA04-CANDIDATE-SELECTION-ATLAS-V02.json`; `IA04/IA04-RESULTS-AND-COMPARISON-V03.json`; `IA04/IA04-PANEL-METADATA-CORRECTION-V01.md`. Comparison V02 corrects baseline score-file hashes; V03 corrects panel-count metadata only. Metrics and predictions are unchanged.",
    )
    old_integrity_note = (
        "Integrity scope: `IA02-IA04-SHA256-MANIFEST-V03.json` records the current workspace and IA03/IA04 run-file hashes. "
        "This correction did not separately re-read every listed artifact or replay the checkpoints; those remain unverified."
    )
    integrity_note = (
        "Integrity scope: `IA02-IA04-SHA256-MANIFEST-V04.json` records newly calculated hashes for workspace and IA03/IA04 run files. "
        "This was not an independent comparison of every entry against a trusted prior copy, and checkpoints were not replayed."
    )
    current = current.replace(old_integrity_note, integrity_note)
    if integrity_note not in current:
        current = current.replace("\n\nKey records:", f"\n\n{integrity_note}\n\nKey records:")
    if handoff_path.read_text(encoding="utf-8") != current:
        handoff_path.write_text(current, encoding="utf-8", newline="\n")

    print(json.dumps({
        "atlas_v2_sha256": sha(atlas_v2_path),
        "comparison_v3_sha256": sha(comparison_v3_path),
        "correction_note_sha256": sha(note_path),
        "handoff": str(handoff_path),
    }, sort_keys=True))


if __name__ == "__main__":
    main()
