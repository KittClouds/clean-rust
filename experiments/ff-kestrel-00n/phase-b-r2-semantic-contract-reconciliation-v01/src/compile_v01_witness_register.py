"""Build a source-locator-only witness index for every adjudicated causal rule."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "validation" / "adjudication-local" / "V01_64_DISCREPANCY_ADJUDICATION.jsonl"
OUT = ROOT / "validation" / "adjudication-local" / "V01_MINIMAL_WITNESS_REGISTER.jsonl"


def main() -> None:
    rows = [json.loads(line) for line in SOURCE.read_text(encoding="utf-8").splitlines()]
    witnesses: dict[str, dict[str, Any]] = {}
    ambiguities: list[dict[str, Any]] = []
    for row in rows:
        if row["row_kind"] == "issue_adjudication":
            for rule in row.get("minimal_causal_rule", []):
                witnesses.setdefault(rule, {
                    "row_kind": "causal_rule_witness",
                    "causal_rule": rule,
                    "prior_issue_id": row["prior_issue_id"],
                    "prior_document_id": row["prior_document_id"],
                    "family": row["family"],
                    "issue_categories": row["issue_category"],
                    "source_locator": row["evidence_locator"],
                    "minimal_causal_rule": row["minimal_causal_rule"],
                    "adjudication_confidence": row["confidence"],
                })
        elif row["row_kind"] == "ambiguity_adjudication":
            ambiguities.append({
                "row_kind": "unresolved_ambiguity_witness",
                "ambiguity_id": row["prior_ambiguity_id"],
                "prior_document_id": row["prior_document_id"],
                "family": row["family"],
                "issue_categories": row["issue_category"],
                "source_locator": row["evidence_locator"],
                "minimal_causal_rule": row["minimal_causal_rule"],
                "adjudication_confidence": row["confidence"],
                "unresolved_ambiguity": row["unresolved_ambiguity"],
            })
    out_rows = [witnesses[k] for k in sorted(witnesses)] + ambiguities
    OUT.write_text("\n".join(json.dumps(r, ensure_ascii=False, sort_keys=True, separators=(",", ":")) for r in out_rows) + "\n", encoding="utf-8")
    print(json.dumps({"unique_causal_rule_codes": len(witnesses),
                      "unresolved_modal_witnesses": len(ambiguities),
                      "register_rows": len(out_rows), "path": str(OUT)}))


if __name__ == "__main__":
    main()
