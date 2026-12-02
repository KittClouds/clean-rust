"""Text-first audit of the R11 B7 relationally modified bulletin mentions."""

from __future__ import annotations

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PATTERNS = {
    "later-replacement-first": re.compile(r"A later bulletin from (.+?) explicitly replaces that status:"),
    "current-status-prior-claim": re.compile(r"The current bulletin from (.+?) replaces the earlier status;"),
}


def rows(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]


def main() -> None:
    train_checked = 0
    dev_checked = 0
    failures: list[str] = []
    for split in ("train", "dev"):
        folder = ROOT / "data" / split
        manifest = json.loads((folder / "split_manifest.json").read_text(encoding="utf-8"))
        texts = (folder / "model_input.txt").read_text(encoding="utf-8").splitlines()
        alignment = rows(folder / "input_alignment.jsonl")
        annotations = {r["document_id"]: r for r in rows(folder / "gold_annotations.jsonl")}
        root_family = {
            d["document_id"]: root["family_id"]
            for root in manifest["roots"] for state in root["states"] for d in state["documents"]
        }
        doc_meta = {
            d["document_id"]: d
            for root in manifest["roots"] for state in root["states"] for d in state["documents"]
        }
        for row in alignment:
            doc_id = row["document_id"]
            if root_family[doc_id] != "B7":
                continue
            ann = annotations[doc_id]
            text = texts[row["sequence_index"]]
            template = doc_meta[doc_id]["template_id"]
            pattern = PATTERNS.get(template)
            if split == "dev" and pattern is None:
                failures.append(f"{doc_id}:unexpected B7 template {template}")
                continue
            if split != "dev":
                train_checked += 1
                continue
            match = pattern.search(text)
            if match is None:
                failures.append(f"{doc_id}:source NP not found in text")
                continue
            expected = match.group(0).removesuffix(" explicitly replaces that status:").removesuffix(" replaces the earlier status;")
            bulletin = [m for m in ann["mentions"] if m["entity_cluster_id"] == "e_bulletin_b"]
            reporter = [m for m in ann["mentions"] if m["entity_cluster_id"] == "e_reporter_b" and m["entity_type"] == "person"]
            if len(bulletin) != 1 or bulletin[0]["span"]["text"] != expected:
                failures.append(f"{doc_id}:outer NP target is not the complete relational phrase")
                continue
            if len(reporter) != 1 or reporter[0]["span"]["text"] != match.group(1):
                failures.append(f"{doc_id}:nested source person span mismatch")
                continue
            outer, inner = bulletin[0]["span"], reporter[0]["span"]
            if not (outer["start_byte"] <= inner["start_byte"] < inner["end_byte"] <= outer["end_byte"]):
                failures.append(f"{doc_id}:person mention is not nested within bulletin NP")
                continue
            dev_checked += 1
    if failures:
        raise SystemExit(json.dumps({"train_checked": train_checked, "dev_checked": dev_checked,
                                     "failures": failures[:25], "failure_count": len(failures)}))
    receipt = {
        "schema": "ff-kestrel-00n.b7-relational-mention-repair-audit.v1",
        "release": "FF-KESTREL-00N-PB-R2-TEACHING-20261129-11",
        "train_b7_documents_counted_without_change": train_checked,
        "dev_b7_documents_text_first_verified": dev_checked,
        "result": "pass",
        "model_forward_executed": False,
        "qual_generated": False,
    }
    out = ROOT / "receipts" / "B7_REPAIR_AUDIT_R11.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(receipt, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, sort_keys=True))


if __name__ == "__main__":
    main()
