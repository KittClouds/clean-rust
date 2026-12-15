"""Independent custody and population-count verification for BCI-02 Phase A."""
import hashlib
import json
from pathlib import Path

root = Path(__file__).resolve().parent
workspace = root.parent

def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()

def read(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))

def require(condition, message):
    if not condition:
        raise ValueError(message)

def check_entries(base, entries):
    for e in entries:
        p = base / e["path"]
        require(p.is_file() and p.stat().st_size == e["bytes"] and digest(p) == e["sha256"],
                "Artifact mismatch: " + str(p))

def main():
    prep = workspace / "results/FOUNDATION-PREPARATION-SEAL-MANIFEST-V01.json"
    require(digest(prep) == "b4cfa394d4ecfb20e0b87a1c6838c1c23e41ec3b02dfa059b9d1e2a9f4ed6545",
            "Preparation seal mismatch")
    prep_entries = read(prep)["immutable_preparation_artifacts"]
    check_entries(workspace, prep_entries)
    old = read(workspace / "results/FOUNDATION-CONTINUATION-ARTIFACT-MANIFEST-V03.json")
    check_entries(workspace, old["artifacts"])
    pins = read(root / "notebook-pins.json")
    for p in pins:
        f = root / (p["id"] + ".txt")
        require(p["current"] and f.stat().st_size == p["bytes"] and digest(f) == p["sha256"],
                "Notebook mismatch: " + p["id"])
    pop = root / "populations"
    manifest = read(pop / "MANIFEST.json")
    require(manifest["seed"] == 20261224 and digest(root / "freeze.py") == manifest["generator_sha256"],
            "Generator identity mismatch")
    for name, entry in manifest["files"].items():
        p = pop / name
        require(p.stat().st_size == entry["bytes"] and digest(p) == entry["sha256"],
                "Population mismatch: " + name)
    counts = {"finite":64, "finite-expected":64, "geometry":48, "geometry-expected":48,
              "composition":4096, "composition-expected":4096, "integrated":8192,
              "integrated-expected":8192, "numerical-index":12288, "numerical-expected":12288}
    for name, count in counts.items():
        with (pop / (name + ".jsonl")).open("rb") as f:
            require(sum(1 for _ in f) == count, "Count mismatch: " + name)
    runs = list((workspace / "recovery/FOUNDATION-V04/runs-r4").iterdir())
    for run in runs:
        receipt = read(run / "verification.json")
        require(receipt["verified"] and digest(run / "journal.jsonl") == receipt["journal_sha256"],
                "Replay receipt mismatch: " + run.name)
    require(len(runs) == 9, "Missing individual replay/control receipt")
    result = dict(schema="BCI02-PHASE-A-INDEPENDENT-FREEZE-VERIFICATION-V04",
                  preparation_seal_sha256=digest(prep), preparation_artifacts=len(prep_entries),
                  v03_artifacts=len(old["artifacts"]), notebook_payloads=len(pins),
                  population_files=len(manifest["files"]), population_manifest_sha256=digest(pop / "MANIFEST.json"),
                  named_controls_sha256=digest(root / "named-confirmation-v04.json"),
                  counts=counts, verified_replay_and_control_receipts=len(runs), all_match=True,
                  qualification="HOLD")
    with (root / "FREEZE-VERIFICATION-V04.json").open("x", encoding="utf-8", newline="\n") as f:
        json.dump(result, f, indent=2, sort_keys=True)
        f.write("\n")
    print("Independent freeze verification passed")

if __name__ == "__main__":
    main()
