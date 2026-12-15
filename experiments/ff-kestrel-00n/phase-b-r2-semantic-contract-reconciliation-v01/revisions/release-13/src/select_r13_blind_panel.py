"""Select a label-blind R13 audit panel from previously unreviewed roots."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path


R13 = Path(__file__).resolve().parents[1]
R12 = R13.parent / "release-12"
R11 = R13.parent / "release-11"
FAMILIES = tuple(f"B{i}" for i in range(1, 9))
SELECTION_SEED = "FF-KESTREL-00N-R13-BLIND-AUDIT-PREDECLARED-20261129"


def read_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def prior_reviewed_roots(release: Path, key_name: str) -> set[tuple[str, int]]:
    key = read_json(release / "validation" / "blind-key-local" / key_name)
    manifest = read_json(release / "data" / "dev" / "split_manifest.json")
    selected = {row["counterfactual_root_id"] for row in key["roots"]}
    return {
        (root["family_id"], root["root_index_within_family"])
        for root in manifest["roots"]
        if root["counterfactual_root_id"] in selected
    }


def prior_text_hashes(release: Path, packet_name: str) -> set[str]:
    packet = read_jsonl(release / "validation" / "blind-key-local" / packet_name)
    return {hashlib.sha256(row["text"].encode("utf-8")).hexdigest() for row in packet}


def text_by_id(split: str) -> dict[str, str]:
    root = R13 / "data" / split
    align = read_jsonl(root / "input_alignment.jsonl")
    texts = (root / "model_input.txt").read_text(encoding="utf-8").splitlines()
    if len(align) != len(texts):
        raise ValueError(f"alignment/input row mismatch: {split}")
    return {row["document_id"]: texts[row["sequence_index"]] for row in align}


def rank(family: str, split: str, root_id: str) -> str:
    return hashlib.sha256(f"{SELECTION_SEED}|{split}|{family}|{root_id}".encode()).hexdigest()


def main() -> None:
    old_r12 = prior_reviewed_roots(R12, "R2_FRESH_BLIND_SELECTION_KEY_R12.json")
    old_r11_hashes = prior_text_hashes(R11, "R2_FRESH_BLIND_INPUT_ONLY_R11.jsonl")
    old_r12_hashes = prior_text_hashes(R12, "R2_FRESH_BLIND_INPUT_ONLY_R12.jsonl")
    old_hashes = old_r11_hashes | old_r12_hashes

    chosen: list[dict] = []
    all_texts: dict[str, dict[str, str]] = {split: text_by_id(split) for split in ("train", "dev")}
    for split in ("train", "dev"):
        manifest = read_json(R13 / "data" / split / "split_manifest.json")
        for family in FAMILIES:
            roots = [r for r in manifest["roots"] if r["family_id"] == family]
            eligible = []
            for root in roots:
                key = (family, root["root_index_within_family"])
                if split == "dev" and key in old_r12:
                    continue
                doc_ids = [d["document_id"] for state in root["states"] for d in state["documents"]]
                hashes = [hashlib.sha256(all_texts[split][doc_id].encode("utf-8")).hexdigest() for doc_id in doc_ids]
                if any(h in old_hashes for h in hashes):
                    continue
                eligible.append((rank(family, split, root["counterfactual_root_id"]), root, doc_ids, hashes))
            eligible.sort(key=lambda item: item[0])
            if len(eligible) < 4:
                raise SystemExit(f"fewer than four fresh {split} roots for {family}: {len(eligible)}")
            for rank_hash, root, doc_ids, hashes in eligible[:4]:
                chosen.append({
                    "split": split,
                    "family_id": family,
                    "counterfactual_root_id": root["counterfactual_root_id"],
                    "root_index_within_family": root["root_index_within_family"],
                    "document_ids": doc_ids,
                    "document_text_sha256": hashes,
                    "selection_rank_sha256": rank_hash,
                })

    ids = [doc_id for root in chosen for doc_id in root["document_ids"]]
    panel = [
        {"document_id": doc_id, "split": root["split"], "family_id": root["family_id"],
         "counterfactual_root_id": root["counterfactual_root_id"], "text": all_texts[root["split"]][doc_id]}
        for root in chosen for doc_id in root["document_ids"]
    ]
    if len(chosen) != 64 or len(ids) != 256 or len(set(ids)) != 256:
        raise SystemExit("unexpected panel size or duplicate document IDs")
    key = {
        "schema": "ff-kestrel-00n.r13-blind-selection-key.v1",
        "selection_seed": SELECTION_SEED,
        "selected_root_count": len(chosen),
        "selected_document_count": len(panel),
        "prior_dev_root_exclusions": sorted([list(x) for x in old_r12]),
        "prior_input_text_hash_exclusion_count": len(old_hashes),
        "selection": "four lowest input-independent SHA-256 ranks per family and split; all prior exact text overlaps and R12 reviewed DEV roots excluded",
        "roots": chosen,
    }
    out = R13 / "validation" / "blind-private"
    out.mkdir(parents=True, exist_ok=True)
    (out / "R13_BLIND_SELECTION_KEY.json").write_text(json.dumps(key, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    (out / "R13_BLIND_INPUT_ONLY.jsonl").write_text("\n".join(json.dumps(r, ensure_ascii=False, sort_keys=True, separators=(",", ":")) for r in panel) + "\n", encoding="utf-8")
    print(json.dumps({
        "roots": len(chosen), "documents": len(panel),
        "roots_by_split_family": {s: {f: sum(r["split"] == s and r["family_id"] == f for r in chosen) for f in FAMILIES} for s in ("train", "dev")},
        "key_path": str(out / "R13_BLIND_SELECTION_KEY.json"),
        "input_path": str(out / "R13_BLIND_INPUT_ONLY.jsonl"),
    }, sort_keys=True))


if __name__ == "__main__":
    main()
