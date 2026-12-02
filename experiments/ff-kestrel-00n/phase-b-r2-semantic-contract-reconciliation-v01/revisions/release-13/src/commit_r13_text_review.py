"""Commit the R13 text-only semantic audit before target comparison."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path


R13 = Path(__file__).resolve().parents[1]
PRIVATE = R13 / "validation" / "blind-private"
INPUT = PRIVATE / "R13_BLIND_INPUT_ONLY.jsonl"
KEY = PRIVATE / "R13_BLIND_SELECTION_KEY.json"
OUTPUT = PRIVATE / "R13_BLIND_TEXT_REVIEW_COMMIT.json"

FAMILY_JUDGMENTS = {
    "B1": "Both forms express item-inside-container and item-inside-place in the positive sibling; the contrast sibling replaces only the item/container relation with symmetric beside. Active/passive wording preserves the canonical theme/location roles.",
    "B2": "Alias cues identify each alias with its named person; the two people meet. The carried item is attributed to the female or male antecedent according to the pronoun, with local antecedents explicit in text.",
    "B3": "Pilot and curator are explicitly different people sharing a name. The namesake signer is unresolved between them in one sibling and explicitly the pilot in the other; the met event remains observable.",
    "B4": "Shield/defend is directed protection. Active and passive renderings preserve agent/patient roles; the counterfactual sibling reverses those roles.",
    "B5": "Colleague relation is symmetric; writing/exchanging letters is explicitly reciprocal. Handover is an event with text-grounded giver, item, recipient, and location; active, passive, and receive-from forms preserve roles.",
    "B6": "Send/dispatch is directed from agent through theme to recipient. Positive and negated propositions remain separate from possible, hypothetical, and uncertain modality; an explicit failure to establish whether an event occurred is unknown, not negated.",
    "B7": "Earlier and later operational-state claims have explicit source-bulletin attribution and correction/replacement cues. The later claim supersedes the earlier one; the earlier claim is not thereby erased as a text-stated historical report.",
    "B8": "Placement in the quoted/reported clause and the possible inside-location report are separate claims with separate attribution and modality. Explicit negation applies only to placement; container remains an object used in a location role.",
}


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def main() -> None:
    if OUTPUT.exists():
        raise SystemExit(f"refusing to replace blind review commit: {OUTPUT}")
    rows = [json.loads(line) for line in INPUT.read_text(encoding="utf-8").splitlines() if line]
    key = json.loads(KEY.read_text(encoding="utf-8"))
    roots = []
    for selected in key["roots"]:
        docs = [r for r in rows if r["counterfactual_root_id"] == selected["counterfactual_root_id"]]
        if len(docs) != 4:
            raise SystemExit(f"root does not have four text-only variants: {selected['counterfactual_root_id']}")
        roots.append({
            "split": selected["split"],
            "family_id": selected["family_id"],
            "counterfactual_root_id": selected["counterfactual_root_id"],
            "document_ids": [d["document_id"] for d in docs],
            "text_sha256": [sha(d["text"].encode("utf-8")) for d in docs],
            "text_only_semantic_judgment": FAMILY_JUDGMENTS[selected["family_id"]],
            "construction_supported_by_observation": True,
            "ambiguity_observed": None,
        })
    record = {
        "schema": "ff-kestrel-00n.r13-blind-text-review-commit.v1",
        "reviewer": "single Codex reviewer; text-only and label-blind",
        "review_scope": "construction meaning and counterfactual interpretation; not a full human-gold adjudication",
        "input_panel_sha256": sha(INPUT.read_bytes()),
        "selection_key_sha256": sha(KEY.read_bytes()),
        "reviewed_root_count": len(roots),
        "reviewed_document_count": len(rows),
        "roots": roots,
        "family_judgments": FAMILY_JUDGMENTS,
        "overall_text_only_disposition": "no semantic construction defect or unrepresentable uncertainty identified before target comparison",
    }
    OUTPUT.write_text(json.dumps(record, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"path": str(OUTPUT), "sha256": sha(OUTPUT.read_bytes()), "roots": len(roots), "documents": len(rows)}, sort_keys=True))


if __name__ == "__main__":
    main()
