"""Check that v6 gold byte spans map to contiguous tokenizer token spans; no encoder call."""
from __future__ import annotations
import hashlib, json, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT.parents[1]
sys.path.insert(0, str(SOURCE / "vendor" / "transformers-5.16.1"))
from transformers import GPT2TokenizerFast

SNAPSHOT = SOURCE / "tokenizer" / "models--dmis-lab--UltraBERT-150M" / "snapshots" / "f821af159246ab4ac84669d42533281366bc55ab"
EXPECTED = {
    "tokenizer.json": "38734bb17ef19f84c67b5eb5692bea19801ffd02cb5c5ffc11429e76b0242e08",
    "tokenizer_config.json": "3a612a73deb56eb875a917534a2436ee1934e0c6b9458e28b326cb3bfb4661a9",
}

def load_rows(path: Path):
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]

def exact_token_span(text: str, offsets: list[tuple[int, int]], start_byte: int, end_byte: int, expected: str):
    char_to_byte = [0]
    for ch in text:
        char_to_byte.append(char_to_byte[-1] + len(ch.encode("utf-8")))
    byte_to_char = {v: i for i, v in enumerate(char_to_byte)}
    if start_byte not in byte_to_char or end_byte not in byte_to_char:
        return None
    expected_start, expected_end = byte_to_char[start_byte], byte_to_char[end_byte]
    for i, (a, b) in enumerate(offsets):
        if b <= a or a > expected_start or b <= expected_start:
            continue
        for j in range(i, len(offsets)):
            c, d = offsets[j]
            if d <= c:
                continue
            if c > expected_end or d < expected_end:
                continue
            left, right = a, d
            if left > expected_start or right < expected_end:
                continue
            if not text[left:expected_start].isspace() and left != expected_start:
                continue
            if not text[expected_end:right].isspace() and right != expected_end:
                continue
            left, right = expected_start, expected_end
            if text[left:right] == expected:
                return i, j + 1
            if right > expected_end + 4:
                break
    return None

def main():
    for filename, expected in EXPECTED.items():
        actual = hashlib.sha256((SNAPSHOT / filename).read_bytes()).hexdigest()
        if actual != expected: raise SystemExit(f"pinned tokenizer mismatch: {filename}")
    tok = GPT2TokenizerFast.from_pretrained(str(SNAPSHOT), local_files_only=True)
    totals = {"documents": 0, "mentions": 0, "evidence_spans": 0, "unaligned_mentions": [], "unaligned_evidence": [], "max_mention_width": 0, "max_evidence_width": 0}
    family_map = {}
    for split in ("train", "dev"):
        d = ROOT / "data" / split
        texts = (d / "model_input.txt").read_text(encoding="utf-8").splitlines()
        align = {r["document_id"]: r["sequence_index"] for r in load_rows(d / "input_alignment.jsonl")}
        anns = load_rows(d / "gold_annotations.jsonl")
        manifest = json.loads((d / "split_manifest.json").read_text(encoding="utf-8"))
        for root in manifest["roots"]:
            for state in root["states"]:
                for doc in state["documents"]:
                    family_map[doc["document_id"]] = root["family_id"]
        for ann in anns:
            text = texts[align[ann["document_id"]]]
            enc = tok(text, add_special_tokens=True, truncation=False, return_offsets_mapping=True)
            offsets = [tuple(x) for x in enc["offset_mapping"]]
            totals["documents"] += 1
            for mention in ann["mentions"]:
                s = mention["span"]
                hit = exact_token_span(text, offsets, s["start_byte"], s["end_byte"], s["text"])
                totals["mentions"] += 1
                if hit is None:
                    totals["unaligned_mentions"].append({"split": split, "family": family_map[ann["document_id"]], "doc": ann["document_id"], "span": s})
                else: totals["max_mention_width"] = max(totals["max_mention_width"], hit[1] - hit[0])
            for rec in ann["semantic_records"]:
                for alt in rec["evidence_alternatives"]:
                    for s in alt:
                        hit = exact_token_span(text, offsets, s["start_byte"], s["end_byte"], s["text"])
                        totals["evidence_spans"] += 1
                        if hit is None:
                            totals["unaligned_evidence"].append({"split": split, "family": family_map[ann["document_id"]], "doc": ann["document_id"], "span": s})
                        else: totals["max_evidence_width"] = max(totals["max_evidence_width"], hit[1] - hit[0])
    receipt = {"schema": "ff-kestrel-00n.r13-token-span-alignment.v1", **totals,
               "aligned_all_mentions": not totals["unaligned_mentions"], "aligned_all_evidence": not totals["unaligned_evidence"],
               "candidate_width_limit": 48, "limit_covers_gold": totals["max_mention_width"] <= 32 and totals["max_evidence_width"] <= 48,
               "encoder_forward_calls": 0, "tokenizer": "pinned Phase A GPT2TokenizerFast"}
    out = ROOT / "pilot" / "TOKEN_SPAN_ALIGNMENT_R13_V04.json"
    out.write_text(json.dumps(receipt, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({k:v for k,v in receipt.items() if k not in ("unaligned_mentions", "unaligned_evidence")}, sort_keys=True))
    if totals["unaligned_mentions"] or totals["unaligned_evidence"] or not receipt["limit_covers_gold"]:
        raise SystemExit("alignment gate failed; do not train")

if __name__ == "__main__": main()
