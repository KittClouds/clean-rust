"""GR-02 supplementary H5 freeze (owner authorisation OWNER_GO__GRIMOIRE__GR02__H5_CLOSURE).

Usage: python -I scripts/freeze_supplement.py <supplement_dir>

1. Verifies that every file of the original terminal freeze still matches its recorded hash
   (the learner, checker, oracle, baselines, runner and the rest are unchanged).
2. Hashes the supplementary generator, scorer and freeze script, and records the declared allocation
   and the H5 status rule.
3. Writes the supplementary manifest, and only then draws the fresh evaluation seed from the
   operating system's CSPRNG.
"""

import datetime
import hashlib
import json
import secrets
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
CRATE = HERE.parent
EXPERIMENT = CRATE.parent
EXPERIMENTS = EXPERIMENT.parent

SUPPLEMENT_FILES = [
    CRATE / "examples" / "h5_supplement.rs",
    HERE / "freeze_supplement.py",
]

DECLARED = {
    "purpose": "complete the independent status-prediction clause of H5 on unseen keys",
    "reconstruction": "deterministic reconstruction of the terminal lexical states from the terminal seed; checked against the recorded terminal publications",
    "evaluation_worlds": "one fresh world per publication, drawn from the supplementary evaluation seed; disjoint from every trial world",
    "sentences_per_publication": 8,
    "templates": ["active", "passive", "negation"],
    "pairs": "8 distinct pairs per publication, shuffled from the evaluation seed",
    "expected": "direct K0 check of the true predicate; negation applies K0 negation to the status",
    "application": "published correspondence enriches the sentence; GR-01 transduce; K0 ask of every assertion candidate; one distinct status is a prediction; otherwise absent",
    "absent_handling": "absent counted as a failure in overall accuracy and reported separately",
    "baseline": "B1 under its existing contract (observation key to status, statuses only, learned from the trial's acquisition observations)",
    "h5_status_rule": "learner overall accuracy exceeds B1 overall accuracy, and the learner's lower 95% Clopper-Pearson bound exceeds B1's point estimate",
    "excluded": "quantifier, ASK and FIND sentences: no declared status semantics for this clause",
}


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_terminal_freeze(freeze_dir):
    manifest = EXPERIMENT / "manifests" / "terminal" / "GR02-SOURCE-MANIFEST.sha256"
    checked, bad = 0, []
    for line in manifest.read_text(encoding="utf-8").splitlines():
        digest, rel = line.split("  ", 1)
        checked += 1
        path = EXPERIMENTS / rel
        if not path.is_file() or sha256(path) != digest:
            bad.append(rel)
    if bad:
        raise SystemExit("terminal freeze no longer matches: " + ", ".join(bad))
    return checked


def main():
    freeze_dir = Path(sys.argv[1]).resolve()
    freeze_dir.mkdir(parents=True, exist_ok=True)
    checked = verify_terminal_freeze(freeze_dir)

    lines = []
    for f in SUPPLEMENT_FILES:
        lines.append(f"{sha256(f)}  {f.relative_to(EXPERIMENTS).as_posix()}")
    manifest_text = "\n".join(lines) + "\n"
    manifest_path = freeze_dir / "GR02-H5-SUPPLEMENT-MANIFEST.sha256"
    manifest_path.write_text(manifest_text, encoding="utf-8", newline="\n")
    manifest_digest = hashlib.sha256(manifest_text.encode("utf-8")).hexdigest()

    record = {
        "freeze_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "terminal_freeze_files_verified": checked,
        "supplement_manifest": manifest_path.name,
        "supplement_manifest_sha256": manifest_digest,
        "declared": DECLARED,
        "evaluation_seed": None,
        "seed_source": "secrets.randbits(64) drawn after this manifest was written",
        "python": sys.version.split()[0],
    }
    # Drawn last, after the manifest and the declaration exist.
    record["evaluation_seed"] = secrets.randbits(64)
    (freeze_dir / "GR02-H5-SUPPLEMENT-FREEZE.json").write_text(json.dumps(record, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps(record, indent=2))


if __name__ == "__main__":
    main()
