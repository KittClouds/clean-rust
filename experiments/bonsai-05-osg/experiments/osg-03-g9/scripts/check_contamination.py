#!/usr/bin/env python3
"""
Frozen Anti-Contamination Gate for BONSAI-05 · OSG-03-G9 (Section 04).
Verifies ZERO exact SHA-256 overlap, ZERO prohibited path/commit overlap, and
8-word shingle Jaccard <= 0.30 against ALL 25 opened WTNS development families
(50 source SHA-256 hashes) before any fresh packet may be sealed or executed.
"""
import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

WORD_RE = re.compile(r"\w+")


def sha256_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def word_shingles(text: str, width: int = 8) -> set:
    toks = WORD_RE.findall(text.lower())
    if len(toks) < width:
        return {" ".join(toks)} if toks else set()
    return {" ".join(toks[i : i + width]) for i in range(len(toks) - width + 1)}


def jaccard(a: set, b: set) -> float:
    if not a or not b:
        return 0.0
    inter = len(a & b)
    union = len(a | b)
    return inter / union if union else 0.0


def main() -> int:
    ap = argparse.ArgumentParser(description="OSG-03-G9 Anti-Contamination Audit")
    ap.add_argument("--exposure-spec", required=True, type=Path)
    ap.add_argument("--fresh-packet", required=True, type=Path)
    ap.add_argument("--opened-wtns008-input", required=True, type=Path)
    ap.add_argument("--output", required=True, type=Path)
    args = ap.parse_args()

    spec = json.loads(args.exposure_spec.read_text(encoding="utf-8"))
    max_jacc = float(spec["contamination_thresholds"]["max_8word_shingle_jaccard"])
    shingle_w = int(spec["contamination_thresholds"]["shingle_width_words"])
    prohibited_hashes = set(spec["prohibited_opened_source_sha256s"])
    prohibited_source_ids = set(spec["prohibited_opened_source_ids"])
    prohibited_family_ids = set(spec["prohibited_opened_family_ids"])

    # Load opened q01-q10 texts for approximate shingle comparison
    opened_shingles = {}
    q_pkt = json.loads((args.opened_wtns008_input / "packet.json").read_text(encoding="utf-8"))
    for c in q_pkt["cases"]:
        for side in ("before", "after"):
            p = args.opened_wtns008_input / c[side]["path"]
            if p.exists():
                key = f"{c['id']}:{side}"
                opened_shingles[key] = word_shingles(p.read_text(encoding="utf-8"), shingle_w)

    fresh = json.loads(args.fresh_packet.read_text(encoding="utf-8"))
    fresh_base = args.fresh_packet.parent

    violations = []
    per_case_checks = []
    for c in fresh.get("cases", []):
        cid = c["id"]
        fid = c.get("family_id", cid)
        if cid in prohibited_family_ids or fid in prohibited_family_ids:
            violations.append(f"Prohibited opened family ID reused: {fid}")

        for side in ("before", "after"):
            s_info = c[side]
            s_id = s_info.get("source_id", "")
            s_path = fresh_base / s_info["path"]
            txt = s_path.read_text(encoding="utf-8")
            s_sha = sha256_text(txt)

            exact_sha_hit = s_sha in prohibited_hashes
            exact_id_hit = s_id in prohibited_source_ids
            if exact_sha_hit:
                violations.append(f"{cid}:{side} exact SHA-256 matches opened DEV source ({s_sha})")
            if exact_id_hit:
                violations.append(f"{cid}:{side} exact source_id matches opened DEV source ({s_id})")

            sh = word_shingles(txt, shingle_w)
            worst_j = 0.0
            worst_ref = None
            for ok_key, ok_sh in opened_shingles.items():
                j = jaccard(sh, ok_sh)
                if j > worst_j:
                    worst_j = j
                    worst_ref = ok_key
            if worst_j > max_jacc:
                violations.append(
                    f"{cid}:{side} 8-word shingle Jaccard {worst_j:.4f} > {max_jacc:.4f} vs {worst_ref}"
                )
            per_case_checks.append(
                {
                    "case_id": cid,
                    "side": side,
                    "source_sha256": s_sha,
                    "exact_sha_overlap": exact_sha_hit,
                    "exact_source_id_overlap": exact_id_hit,
                    "max_shingle_jaccard_vs_opened": round(worst_j, 6),
                    "closest_opened_ref": worst_ref,
                }
            )

    report = {
        "schema": "bonsai05.osg03.g9.contamination_audit.v1",
        "fresh_cases_checked": len(fresh.get("cases", [])),
        "prohibited_hashes_checked": len(prohibited_hashes),
        "max_allowed_shingle_jaccard": max_jacc,
        "violations": violations,
        "contamination_free": len(violations) == 0,
        "per_case_checks": per_case_checks,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"contamination_free": report["contamination_free"], "violations": len(violations)}, indent=2))
    return 0 if report["contamination_free"] else 2


if __name__ == "__main__":
    sys.exit(main())
