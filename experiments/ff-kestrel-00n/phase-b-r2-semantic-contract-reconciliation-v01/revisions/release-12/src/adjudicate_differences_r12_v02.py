"""Versioned R12 English-first adjudication using observed family deltas."""

from __future__ import annotations

import hashlib
import json
from collections import Counter
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "validation" / "adjudication-local" / "R12_RAW_COMPARISON_LEDGER.jsonl"
INPUT = ROOT / "validation" / "blind-key-local" / "R2_FRESH_BLIND_INPUT_ONLY_R12.jsonl"
MANIFEST = ROOT / "data" / "dev" / "split_manifest.json"
OUT = ROOT / "validation" / "adjudication-local" / "R12_ENGLISH_FIRST_ADJUDICATION_LEDGER_V02.jsonl"
SUMMARY = ROOT / "validation" / "adjudication-local" / "R12_ENGLISH_FIRST_ADJUDICATION_SUMMARY_V02.json"


def rows(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def sha_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def main() -> None:
    raw = rows(RAW)
    inputs = rows(INPUT)
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    input_by_id = {row["document_id"]: row for row in inputs}
    line_by_id = {row["document_id"]: ix for ix, row in enumerate(inputs, start=1)}
    context: dict[str, dict[str, Any]] = {}
    for root in manifest["roots"]:
        for state_ix, state in enumerate(root["states"]):
            for doc in state["documents"]:
                context[doc["document_id"]] = {
                    "family_id": root["family_id"],
                    "counterfactual_root_id": root["counterfactual_root_id"],
                    "latent_state_index": state_ix,
                    "rendering_variant_index": doc["variant_index"],
                    "template_id": doc["template_id"],
                }

    ledger = []
    class_docs: dict[str, set[str]] = {}
    family_docs: Counter[str] = Counter()
    for diff in raw:
        fields = (
            "gold_only_mentions", "blind_only_mentions", "mention_kind_diffs", "identity_diffs",
            "coreference_partition_diffs", "gold_only_records", "blind_only_records",
            "attribution_diffs", "evidence_set_diffs",
        )
        if not any(diff[name] for name in fields) and not diff.get("completeness_diff"):
            continue
        doc_id = diff["document_id"]
        ctx = context[doc_id]
        family = ctx["family_id"]
        variant = ctx["rendering_variant_index"]
        classes: list[dict[str, str]]
        if family == "B1":
            classes = [{
                "class": "annotation_policy_ambiguity",
                "mechanism": "The R12 construction places a comma-delimited locative supplement between the entity head and predicate. Policy v8 says integrated relationally modified NPs include the modifier but does not define whether this supplement belongs to the mention span. The semantic inside record is independently text-supported; the disagreement is the outer mention boundary and downstream cluster signature.",
            }]
        elif family == "B2":
            mechanisms = []
            if variant == 0 and diff["gold_only_mentions"]:
                mechanisms.append("The reviewer omitted the independently referential role-plus-alias appositive NP required by policy v8; its nested alias mention remains distinct.")
            if diff["evidence_set_diffs"]:
                mechanisms.append("The carry record cites a larger antecedent sentence than necessary. Policy v8 requires a minimal sufficient set containing the shortest antecedent mention span and the later pronoun clause.")
            if not mechanisms:
                mechanisms.append("The reviewer omitted the policy-required complete alias appositive mention; downstream cluster and record signatures consequently differ.")
            classes = [{"class": "validator_error", "mechanism": item} for item in mechanisms]
        elif family == "B3":
            mechanisms = []
            if variant == 0:
                mechanisms.append("In the object-complement construction, 'a different person' is the object of 'met' and 'a curator NAME' apposes that object. The reviewer attached the object mention to the pilot, changing the two-person partition and downstream records.")
            if diff["gold_only_mentions"]:
                mechanisms.append("In unresolved-signer text, policy v8 requires the referential demonstrative 'this' and the explicit candidate NPs 'the pilot' and 'curator'; the reviewer retained the unresolved namesake/event but omitted those candidate mentions.")
            if not mechanisms:
                mechanisms.append("The reviewer changed an explicit appositive/identity assignment despite the local syntax; the same-name pilot and curator remain separate entities.")
            classes = [{"class": "validator_error", "mechanism": item} for item in mechanisms]
        elif family == "B5":
            classes = [{
                "class": "validator_error",
                "mechanism": "The two relationship clauses use unqualified present tense ('work as colleagues' and 'exchange letters in both directions') and therefore have current temporal state under policy v8. The reviewer marked them past, apparently carrying over the following simple-past handover event. The R12 generator assigns current to both relationship records; no target repair is indicated.",
            }]
        elif family == "B7":
            classes = [{
                "class": "validator_error",
                "mechanism": "For the superseded earlier claim, the reviewer includes the whole current-status sentence as evidence. Policy v8 requires the earlier assertion plus the minimal replacement cue; the current status clause is not needed to establish that the earlier claim was superseded.",
            }]
        else:
            classes = [{
                "class": "unresolved",
                "mechanism": "No adjudication rule was prespecified for this raw-difference family; do not infer a class from the generated target.",
            }]

        for item in classes:
            class_docs.setdefault(item["class"], set()).add(doc_id)
        family_docs[family] += 1
        ledger.append({
            "adjudication_id": f"R12-A{len(ledger)+1:04d}",
            "document_id": doc_id,
            **ctx,
            "source_locator": {
                "file": str(INPUT.relative_to(ROOT)),
                "line": line_by_id[doc_id],
                "text_sha256": sha_text(input_by_id[doc_id]["text"]),
            },
            "raw_field_difference_counts": {name: len(diff[name]) for name in fields},
            "completeness_diff": bool(diff.get("completeness_diff")),
            "adjudicated_classes": classes,
            "raw_text_copied": False,
            "basis": "English-first coordinator adjudication under annotation policy v8 and schema v5 after independent annotation commit. The generated target was treated as comparison evidence, not ground truth. Agent annotation and this adjudication are not human gold review.",
        })

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("".join(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n" for row in ledger), encoding="utf-8")
    unresolved = sum(len(row["adjudicated_classes"]) for row in ledger if any(x["class"] == "unresolved" for x in row["adjudicated_classes"]))
    summary = {
        "schema": "ff-kestrel-00n.r12-english-first-adjudication.v2",
        "status": "policy_clarification_required_before_dataset_acceptance" if "annotation_policy_ambiguity" in class_docs else "post_commit_adjudication_complete",
        "review_units": {"counterfactual_roots": 64, "latent_states": 128, "rendered_documents": len(inputs)},
        "documents_with_any_raw_difference": len(ledger),
        "documents_with_no_raw_difference": len(inputs) - len(ledger),
        "documents_with_raw_differences_by_family": dict(sorted(family_docs.items())),
        "document_counts_by_class_nonexclusive": {k: len(v) for k, v in sorted(class_docs.items())},
        "unclassified_documents": unresolved,
        "repairs_required": ["Clarify integrated versus comma-delimited supplementary relational mention boundaries and remove the ambiguous R12 B1 construction before a new freeze."],
        "limitations": [
            "Independent review is agent annotation, not human gold adjudication.",
            "Raw field counts cascade and are not independent error counts.",
            "The validation panel contains 64 independent counterfactual roots, not a census of the 960-root TRAIN/DEV corpus.",
            "R12's review panel and all prior reviewed/inspected exact texts were excluded by the next panel selector.",
            "No UltraBERT forward, feature extraction, head training, QUAL generation, protected access, or Phase C activity occurred.",
        ],
        "ledger": str(OUT.relative_to(ROOT)),
    }
    SUMMARY.write_text(json.dumps(summary, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(summary, ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()
