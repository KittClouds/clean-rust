"""Build a path-and-size census of accessible ABYSS campaign workspaces."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
EXPERIMENTS = HERE.parent
CAMPAIGNS = [
    {
        "id": "GF00+GF01", "folder": "abyss-our-space-gf-01-v01",
        "run_identity": "research:run:abyss-our-space-gf-01:gf00-gf01-20261211:a001",
        "registration_state": "Historical metadata-only proposed run; local readback lists 15 artifact hashes. GF00 and GF01 share this workspace.",
        "source_manifests": ["SOURCE-MANIFEST-V01.json"],
        "key_artifacts": ["reports/ENGINEERING-CLOSEOUT-V01.md", "SOURCE-MANIFEST-V01.json",
                          "POPULATION-MANIFEST-V01.json", "results/GF01-EXECUTION-RECEIPT-V01.json",
                          "LIBRARY-REGISTRATION-READBACK-V01.json"],
    },
    {
        "id": "GF02", "folder": "abyss-our-space-gf-02-v01",
        "run_identity": "research:run:abyss-our-space-gf-02:gf02-20261211:a001",
        "registration_state": "Historical metadata-only proposed run/readback is present locally; current R02 scientist review is separately pinned.",
        "source_manifests": ["SOURCE-MANIFEST-GF02-V02.json"],
        "key_artifacts": ["reports/ABYSS-STRUCTURAL-ATLAS-V01.md", "SOURCE-MANIFEST-GF02-V02.json",
                          "results/gf02/POPULATION-MANIFEST-GF02-V02.json",
                          "reports/NEGATIVE-DATA-LEDGER-GF02-V02.md",
                          "reports/SCOPED-ORGAN-DISPOSITION-GF02-V01.md"],
    },
    {
        "id": "GF03", "folder": "abyss-our-space-gf-03-v01",
        "run_identity": "research:run:abyss-our-space-gf-03:geometric-atlas-20261211:a001",
        "registration_state": "Historical metadata-only proposed run/readback is present locally; current R02 scientist review is separately pinned.",
        "source_manifests": ["sources/SOURCE-MANIFEST-GF03-V01.json"],
        "key_artifacts": ["reports/ABYSS-GEOMETRIC-ATLAS-GF03-V01.md",
                          "reports/SCOPED-ORGAN-DISPOSITION-GF03-V01.md",
                          "reports/RESOURCE-FRONTIER-GF03-V01.md",
                          "reports/NEGATIVE-DATA-LEDGER-GF03-V01.md"],
    },
    {
        "id": "GF04", "folder": "abyss-our-space-gf-04-v01",
        "run_identity": None,
        "registration_state": "ORRÆNIX R02 shared Notebook working registration/readback; metadata and inventory were published, not source artifact payloads. No permanent Library run claimed.",
        "source_manifests": ["SOURCE-MANIFEST-GF04-V01.json"],
        "key_artifacts": ["reports/ABYSS-PROGRESSIVE-ATLAS-GF04-V01.md",
                          "results/GF04-HYPOTHESIS-CROSSWALK-V01.json",
                          "results/gf04-v03/GF04-INDEPENDENT-PARITY-RECEIPT-V01.json",
                          "ORRAENIX-ARTIFACT-INVENTORY-GF04-V01.json",
                          "ORRAENIX-WORKING-REGISTRATION-READBACK-GF04-V01.json"],
    },
    {
        "id": "GF05", "folder": "abyss-our-space-gf-05-v01",
        "run_identity": "gf05-native-fresh-v01-a005",
        "registration_state": "Shared Notebook working records reviewed; no permanent Library run independently established in this audit.",
        "source_manifests": ["SOURCE-MANIFEST-GF05-V01.json"],
        "key_artifacts": ["reports/ABYSS-MUTABLE-ATLAS-GF05-V01.md",
                          "reports/GF05-HYPOTHESIS-CROSSWALK-V01.md",
                          "reports/GF05-ORGAN-DISPOSITION-V01.md",
                          "reports/GF05-NEGATIVE-DATA-LEDGER-V01.md",
                          "results/gf05-native-fresh-v01-a005/GF05-EXECUTION-RECEIPT-V01.json"],
    },
    {
        "id": "GF05R", "folder": "abyss-our-space-gf-05r-v01",
        "run_identity": "gf05r-continuity-reckoning-v01-a002",
        "registration_state": "Shared Notebook working handoff/review; no permanent Library run independently established in this audit.",
        "source_manifests": ["SOURCE-MANIFEST-GF05R-V02.json"],
        "key_artifacts": ["reports/ABYSS-CONTINUITY-ATLAS-GF05R-V01.md",
                          "reports/GF05R-HYPOTHESIS-CROSSWALK-V01.md",
                          "reports/GF05R-ORGAN-DISPOSITION-V01.md",
                          "reports/GF05R-NEGATIVE-DATA-LEDGER-V01.md"],
    },
    {
        "id": "GF06", "folder": "abyss-our-space-gf-06-v01",
        "run_identity": "abyss-gf06-publication-index-v01@r-orraenix-187083998e6783748bbf178449b636cdb0a7ad0dde9fb064f51eed743bec2461",
        "registration_state": "Shared Notebook working set: terminal index plus 17 indexed records, all current and full-interval read back. Not a permanent Library run.",
        "source_manifests": ["SOURCE-MANIFEST-GF06-V01.json"],
        "key_artifacts": ["reports/ABYSS-GF06-COOPERATIVE-ATLAS-V01.md",
                          "reports/GF06-HYPOTHESIS-CROSSWALK-V02.md",
                          "reports/GF06-NEGATIVE-DATA-LEDGER-V02.md",
                          "results/GF06-COMPLETE-COST-FRONTIER-V04.json",
                          "results/GF06-INDEPENDENT-PYTHON-PARITY-V08.json",
                          "data/fixtures/POPULATION-MANIFEST-GF06-V02.json",
                          "sources/orraenix-notebook/SOURCE-PINS-GF06-V01.json"],
    },
]


def digest(path: Path) -> str:
    value = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            value.update(chunk)
    return value.hexdigest()


def main() -> None:
    rows = []
    for spec in CAMPAIGNS:
        root = EXPERIMENTS / spec["folder"]
        files = sorted(path for path in root.rglob("*") if path.is_file())
        entries = [{"path": path.relative_to(root).as_posix(), "bytes": path.stat().st_size} for path in files]
        manifests = []
        for rel in spec["source_manifests"]:
            path = root / rel
            item = {"path": rel, "status": "PRESENT" if path.is_file() else "NOT_FOUND_IN_LOCAL_ROOT"}
            if path.is_file():
                raw = path.read_bytes()
                item.update({"bytes": len(raw), "sha256": hashlib.sha256(raw).hexdigest()})
                try:
                    body = json.loads(raw)
                    item["declared_file_count"] = body.get("file_count", len(body.get("files", [])))
                    item["declared_total_bytes"] = body.get("total_bytes")
                except (UnicodeDecodeError, json.JSONDecodeError):
                    item["manifest_parse"] = "not JSON"
            manifests.append(item)
        key_artifacts = []
        for rel in spec["key_artifacts"]:
            path = root / rel
            item = {"path": rel, "status": "LOCALLY_VERIFIED" if path.is_file() else "NOT_FOUND_IN_LOCAL_ROOT"}
            if path.is_file():
                item.update({"bytes": path.stat().st_size, "sha256": digest(path)})
            key_artifacts.append(item)
        rows.append({
            "campaign": spec["id"],
            "workspace": str(root),
            "historical_run_or_index_identity": spec["run_identity"],
            "registration_state": spec["registration_state"],
            "local_files": len(entries),
            "local_bytes": sum(item["bytes"] for item in entries),
            "file_listing": entries,
            "source_manifests": manifests,
            "key_artifacts": key_artifacts,
            "listing_scope": "path and size census; integrity is bound to listed source manifests and selected artifact SHA-256 values, not a fresh hash of every predecessor file",
        })
    output = {
        "schema": "gf07.campaign-census.v1",
        "campaign": "abyss-our-space-gf-07-v01",
        "census_scope": "accessible local GF00/01 through GF06 workspaces, including GF05R; ORRÆNIX pins are in SOURCE-PINS-GF07-V01.json",
        "campaigns": rows,
    }
    target = HERE / "results" / "GF07-CAMPAIGN-CENSUS-V01.json"
    target.write_text(json.dumps(output, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"campaigns": len(rows), "files": sum(row["local_files"] for row in rows),
                      "bytes": sum(row["local_bytes"] for row in rows), "output": str(target)}, indent=2))


if __name__ == "__main__":
    main()
