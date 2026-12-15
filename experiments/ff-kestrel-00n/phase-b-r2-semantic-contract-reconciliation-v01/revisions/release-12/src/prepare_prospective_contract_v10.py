"""Create prospective v10 policy/schema/scoring successors from frozen R12."""

from __future__ import annotations

import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


def main() -> None:
    schema5 = json.loads((ROOT / "SEMANTIC_OUTPUT_SCHEMA_v05.json").read_text(encoding="utf-8"))
    schema5["$id"] = "https://kammi.example/schemas/ff-kestrel-00n/semantic-output-v6.json"
    schema5["title"] = "FF-KESTREL-00N Semantic Output Schema v6"
    schema5["properties"]["schema_version"]["const"] = "ff-kestrel-00n.semantic-output.v6"
    schema5["description"] = (
        "Document-local, text-grounded extraction schema. See Annotation Policy v10 for mention boundaries, "
        "entity type versus semantic role, tense semantics, source-document attribution, unresolved alternatives, "
        "and symmetric relation semantics."
    )
    (ROOT / "SEMANTIC_OUTPUT_SCHEMA_v06.json").write_text(
        json.dumps(schema5, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )

    policy_path = ROOT / "ANNOTATION_POLICY_v10.md"
    policy = policy_path.read_text(encoding="utf-8")
    policy = policy.replace(
        "`ff-kestrel-00n.semantic-output.v5`",
        "`ff-kestrel-00n.semantic-output.v6`",
        1,
    )
    policy_path.write_text(policy, encoding="utf-8")

    score = (ROOT / "SCORING_SPECIFICATION_v07.md").read_text(encoding="utf-8")
    score = score.replace("Scoring Specification v7", "Scoring Specification v8", 1)
    score = score.replace(
        "**Status:** Release-09 prospective scoring contract; bind this file by SHA-256 before fresh blind review.",
        "**Status:** Prospective successor after R12 adjudication; not retroactive to R12. Freeze this file by SHA-256 before later generation, annotation, or scoring.",
        1,
    )
    score = score.replace(
        "`ff-kestrel-00n.semantic-output.v5`; Annotation Policy v8",
        "`ff-kestrel-00n.semantic-output.v6`; Annotation Policy v10",
        1,
    )
    score = score.replace("Annotation Policy v8", "Annotation Policy v10")
    score = score.replace("Policy v8", "Policy v10")
    score += """

## R12 adjudication clarifications for prospective use

- An unresolved participant explicitly left unidentified by the document is a supported partial record, not a quarantine reason by itself. Quarantine only when competing readings cannot be represented without inventing certainty.
- Entity type follows the referent's kind, while semantic role follows the predicate. An artifact container used as a location remains an object; role location does not change its entity type.
- Evidence alternatives are accepted only after English-first semantic review. Include distinct minimal sufficient boundary variants in the gold alternatives when they support the same record. Terminal ASCII full-stop normalization remains the only automatic boundary normalization.
- This v8 specification is prospective. The R12 panel and its raw comparison remain bound to Policy v9, Schema v5, and Scoring v7.
"""
    (ROOT / "SCORING_SPECIFICATION_v08.md").write_text(score, encoding="utf-8")
    print(json.dumps({
        "policy": str(policy_path),
        "schema": str(ROOT / "SEMANTIC_OUTPUT_SCHEMA_v06.json"),
        "scoring": str(ROOT / "SCORING_SPECIFICATION_v08.md"),
        "status": "prospective_only_not_applied_to_R12",
    }, sort_keys=True))


if __name__ == "__main__":
    main()
