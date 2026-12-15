"""Create deterministic local copies of bounded ORRÆNIX manifest publication parts."""

from __future__ import annotations

import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
REPORTS = ROOT / "reports"
SOURCE_SHA = "43ded0acbbb21bcb9da40056d5f58206ebb6e258b609eb6fb8d2bb0cc89f4f42"
POPULATION_SHA = "4d1769e3b4b09301ad9dc7aaed4439a2ff628d42a4d0c933281329ef5455d9f3"


def load(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def save(name: str, value) -> None:
    payload = json.dumps(value, separators=(",", ":"), ensure_ascii=False)
    (REPORTS / name).write_text(payload, encoding="utf-8", newline="")


def main() -> None:
    REPORTS.mkdir(parents=True, exist_ok=True)
    source = load(ROOT / "DE01-SOURCE-MANIFEST-V01.json")
    for index in range(3):
        part = {
            "schema": "abyss.dynamic_eye.source_manifest_part.v1",
            "campaign": source["campaign"],
            "part": f"{index + 1}/3",
            "source_manifest_sha256": SOURCE_SHA,
            "owner_authorization": source["owner_authorization"],
            "scientific_qualification": source["scientific_qualification"],
            "pinned_notebook_sources": source["pinned_notebook_sources"][index * 6:(index + 1) * 6],
        }
        if index == 2:
            part["mathematical_archive"] = source["mathematical_archive"]
            part["boundaries"] = source["boundaries"]
        save(f"DE01-SOURCE-MANIFEST-PART-{index + 1:02}-V01.json", part)

    population = load(ROOT / "data/frozen/DE01-POPULATION-MANIFEST-V01.json")
    summary = {
        "schema": "abyss.dynamic_eye.population_manifest_summary.v1",
        "campaign": population["campaign"],
        "manifest_sha256": POPULATION_SHA,
        "freeze_status": population["freeze_status"],
        "scales": population["scales"],
        "families": population["families"],
        "dimension": population["dimension"],
        "queries_per_population": population["queries_per_population"],
        "totals": population["totals"],
        "task_contract": population["task_contract"],
        "consumer_relation_contract": population["consumer_relation_contract"],
        "original_mathematical_archive": population["original_mathematical_archive"],
    }
    save("DE01-POPULATION-SUMMARY-V01.json", summary)
    for role in ("DEV", "SELECT", "SCALE-4096", "STRESS"):
        fixtures = [
            {key: row[key] for key in ("path", "generation", "role", "family", "objects", "edges", "bytes", "sha256", "seed") if key in row}
            for row in population["numeric_files"] if row["role"] == role
        ]
        part = {
            "schema": "abyss.dynamic_eye.population_manifest_part.v1",
            "campaign": population["campaign"],
            "manifest_sha256": POPULATION_SHA,
            "role": role,
            "fixtures": fixtures,
        }
        slug = role.lower().replace("-", "")
        save(f"DE01-POPULATION-{slug.upper()}-V01.json", part)
    print("Created 8 deterministic bounded publication parts.")


if __name__ == "__main__":
    main()
