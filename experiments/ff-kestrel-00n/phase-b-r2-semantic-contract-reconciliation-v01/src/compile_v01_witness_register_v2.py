"""Join exact source locators to the primary-class adjudication supplement."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
LEDGER = ROOT / "validation" / "adjudication-local" / "V01_64_DISCREPANCY_ADJUDICATION.jsonl"
CLASSES = ROOT / "validation" / "adjudication-local" / "V01_64_DISCREPANCY_PRIMARY_CLASS_v1.jsonl"
OUT = ROOT / "validation" / "adjudication-local" / "V01_MINIMAL_WITNESS_REGISTER_v2.jsonl"


def main() -> None:
    class_rows = [json.loads(line) for line in CLASSES.read_text(encoding="utf-8").splitlines()]
    class_by_id = {r["prior_issue_id"] or r["prior_ambiguity_id"]: r for r in class_rows}
    rows = [json.loads(line) for line in LEDGER.read_text(encoding="utf-8").splitlines()]
    witnesses: dict[str, dict[str, Any]] = {}
    ambiguities: list[dict[str, Any]] = []
    for row in rows:
        if row["row_kind"] not in {"issue_adjudication", "ambiguity_adjudication"}:
            continue
        ident = row["prior_issue_id"] or row["prior_ambiguity_id"]
        primary = class_by_id[ident]
        common = {
            "primary_class": primary["primary_class"],
            "secondary_contributing_classes": primary["secondary_contributing_classes"],
            "source_locator": row["evidence_locator"],
            "adjudication_confidence": row["confidence"],
            "unresolved_ambiguity": row.get("unresolved_ambiguity"),
        }
        if row["row_kind"] == "ambiguity_adjudication":
            ambiguities.append({"row_kind": "unresolved_ambiguity_witness",
                                "ambiguity_id": ident, "family": row["family"], **common})
        else:
            for rule in row.get("minimal_causal_rule", []):
                witnesses.setdefault(rule, {"row_kind": "causal_rule_witness",
                                            "causal_rule": rule,
                                            "prior_issue_id": ident,
                                            "prior_document_id": row["prior_document_id"],
                                            "family": row["family"], **common})
    output = [witnesses[k] for k in sorted(witnesses)] + ambiguities
    OUT.write_text("\n".join(json.dumps(r, ensure_ascii=False, sort_keys=True, separators=(",", ":")) for r in output) + "\n", encoding="utf-8")
    print(json.dumps({"distinct_causal_rule_codes": len(witnesses),
                      "unresolved_ambiguity_witnesses": len(ambiguities),
                      "witness_rows": len(output), "path": str(OUT)}))


if __name__ == "__main__":
    main()
