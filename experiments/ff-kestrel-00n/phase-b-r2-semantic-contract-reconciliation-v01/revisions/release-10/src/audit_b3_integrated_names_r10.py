"""Text-first check that accepted R10 B3 renderings use integrated names."""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
ROLE_NAME = re.compile(r"^(?:The|the|a) (?:pilot|curator) [A-Z][A-Za-z'’-]*(?: [A-Z][A-Za-z'’-]*){1,2}$")


def lines(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]


def main() -> None:
    total = 0
    errors: list[str] = []
    for split in ("train", "dev"):
        base = ROOT / "data" / split
        manifest = json.loads((base / "split_manifest.json").read_text(encoding="utf-8"))
        inputs = (base / "model_input.txt").read_text(encoding="utf-8").splitlines()
        alignment = lines(base / "input_alignment.jsonl")
        annotations = {row["document_id"]: row for row in lines(base / "gold_annotations.jsonl")}
        family_by_doc = {
            d["document_id"]: root["family_id"]
            for root in manifest["roots"]
            for state in root["states"]
            for d in state["documents"]
        }
        text_by_doc = {row["document_id"]: inputs[row["sequence_index"]] for row in alignment}
        for doc_id, family in family_by_doc.items():
            if family != "B3":
                continue
            total += 1
            text = text_by_doc[doc_id]
            if re.search(r"\bnamed\b", text, flags=re.IGNORECASE):
                errors.append(f"{split}:{doc_id}:reduced_naming_surface")
            for mention in annotations[doc_id]["mentions"]:
                span = mention["span"]["text"]
                if len(span.split()) >= 4 and re.match(r"^(?:The|the|a) (?:pilot|curator)\b", span):
                    if mention["mention_kind"] != "proper_name" or not ROLE_NAME.fullmatch(span):
                        errors.append(f"{split}:{doc_id}:role_name_span_or_kind")
    receipt = {
        "schema": "ff-kestrel-00n.b3-integrated-name-audit.v1",
        "release": "FF-KESTREL-00N-PB-R2-TEACHING-20261129-10",
        "b3_documents_checked": total,
        "rule": "Accepted B3 role references use policy-explicit integrated role-plus-name NPs; no reduced role-named construction is accepted.",
        "errors": errors,
        "result": "pass" if not errors and total == 480 else "fail",
        "model_forward_executed": False,
    }
    out = ROOT / "receipts" / "B3_INTEGRATED_NAME_AUDIT_R10.json"
    out.write_text(json.dumps(receipt, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, ensure_ascii=False))
    if receipt["result"] != "pass":
        raise SystemExit(1)


if __name__ == "__main__":
    main()
