"""G0 Tier-2 budget investigation: fresh deterministic corpus selection (preparation v01).

Derived from SELECT_GATE4_V02_R22.py. Differences from R22, all recorded in the output receipt:
  1. The universe excludes every top-level experiment folder that supplied an R23 corpus file
     (exposed development families), as well as the S01 origin folders, neon-standalone,
     genesis-gen-* and gate4.
  2. Near-duplicate exclusion also covers the R23 excerpt corpus.
  3. No revision families are seeded. The revision-sensitive category was removed in R2.3.
  4. The author view omits origin_path and revision_family.

Stdlib only. Fail-closed. Refuses to overwrite its output folder. Never prints excerpt text.
Excerpt text is written only into G0T2_CORPUS_V01.json.

Usage:
    python -I SELECT_G0_T2_FRESH_V01.py --seed <hex> --check   # verify commitment and hashes only
    python -I SELECT_G0_T2_FRESH_V01.py --seed <hex>           # verify, then select

The seed must satisfy SHA-256(seed) == seed_commitment_sha256 in G0T2_FRESH_STAGE0_FREEZE.json.
This script's SHA-256 and the protocol's SHA-256 must match the stage-0 freeze. All are checked
before any candidate file is read.
"""
import argparse
import hashlib
import json
import os
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
EXP = HERE.parents[2]  # .../experiments
OUT = HERE / "g0t2_fresh"
STAGE0 = HERE / "G0T2_FRESH_STAGE0_FREEZE.json"
R23_MANIFEST = HERE / "selection_v02" / "G4V2_SELECTION_MANIFEST_V01.json"
R23_CORPUS = HERE / "selection_v02" / "G4V2_CORPUS_V01.json"

TARGET_FILES = 50
PER_FILE = 4
MAX_PER_DIR = 2
MIN_CHARS, MAX_CHARS = 150, 700

PROTECTED = (
    "custody", "sealed", "seal-", "held_out", "held-out", "holdout", "128-jev", "witness",
    "ff-ub", "beir", "h1-qual", "fob01", "confirmatory", "prospective", "forecast",
    "credential", "secret", "oauth", "password", "api_key", "token", "gate4",
)
CRED = (
    re.compile(r"(?i)\b(password|passwd|api[_ -]?key|bearer)\b"),
    re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----"),
    re.compile(r"[A-Fa-f0-9]{40,}"),
)


def sha(s):
    return hashlib.sha256(s.encode("utf-8")).hexdigest()


def sha_file(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def norm(text):
    return sha(re.sub(r"\s+", " ", re.sub(r"[^a-z0-9]+", " ", text.lower())).strip())


def paragraphs(text):
    for block in re.split(r"\n\s*\n", text):
        p = " ".join(block.split())
        if MIN_CHARS <= len(p) <= MAX_CHARS and re.search(r"[A-Za-z]{4,}", p):
            yield p


def protected(s):
    low = s.lower()
    return any(t in low for t in PROTECTED)


def verify_commitment(seed):
    stage0 = json.loads(STAGE0.read_text(encoding="utf-8"))
    if sha(seed) != stage0["seed_commitment_sha256"]:
        sys.exit("FAIL: SHA-256(seed) does not match the committed value; nothing was read.")
    if sha_file(Path(__file__).resolve()) != stage0["script_sha256"]:
        sys.exit("FAIL: script hash differs from the stage-0 freeze; nothing was read.")
    if sha_file(HERE / stage0["protocol"]) != stage0["protocol_sha256"]:
        sys.exit("FAIL: protocol hash differs from the stage-0 freeze; nothing was read.")
    return stage0


def r23_origin_dirs():
    """Top-level experiment folders that supplied any R23 corpus file (exposed families)."""
    m = json.loads(R23_MANIFEST.read_text(encoding="utf-8"))
    return {c["origin_path"].split("/")[0] for c in m["chosen_files"]}


def exposed_norm_paragraphs():
    """Normalized paragraph hashes of exposed material: S01, GEN-00, GEN-04 and the R23 corpus."""
    hashes = set()
    srcs = [EXP / "neon-standalone/instrument/s01_exhaustive_corpus.json"]
    for d in [EXP / "genesis-gen-00/data", EXP / "genesis-gen-04/developmental-inputs"]:
        if d.exists():
            for p in d.rglob("*.json"):
                srcs.append(p)
    n_docs = 0
    for src in srcs:
        try:
            obj = json.loads(src.read_text(encoding="utf-8"))
        except Exception:
            continue
        docs = []
        if isinstance(obj, dict) and "docs" in obj:
            docs = obj["docs"]
        elif isinstance(obj, dict) and "packet" in obj:
            docs = obj["packet"].get("passages", [])
        elif isinstance(obj, dict) and "passages" in obj:
            docs = obj["passages"]
        elif isinstance(obj, dict) and "worlds" in obj:
            for w in obj["worlds"]:
                docs.extend(w["packet"].get("passages", []))
        for d in docs:
            n_docs += 1
            for p in paragraphs(d.get("text", "")):
                hashes.add(norm(p))
            hashes.add(norm(d.get("text", "")))
    for d in json.loads(R23_CORPUS.read_text(encoding="utf-8"))["docs"]:
        n_docs += 1
        for p in paragraphs(d["text"]):
            hashes.add(norm(p))
        hashes.add(norm(d["text"]))
    return hashes, n_docs


def s01_origin_dirs():
    obj = json.loads((EXP / "neon-standalone/instrument/s01_exhaustive_corpus.json").read_text(encoding="utf-8"))
    dirs = set()
    for d in obj["docs"]:
        o = d.get("origin_path", "")
        if o and not o.startswith("fixture:"):
            parts = o.split("/")
            dirs.add(parts[1] if parts[0] == "experiments" and len(parts) > 1 else parts[0])
    return dirs


def pick_paragraphs(seed, rel, kept):
    ranked = sorted(kept, key=lambda pn: sha(seed + "|" + rel + "|" + pn[1]))
    pick, seen = [], set()
    for p, n in ranked:
        if n in seen:
            continue
        seen.add(n)
        pick.append((p, n))
        if len(pick) == PER_FILE:
            break
    return pick


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", required=True)
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    stage0 = verify_commitment(a.seed)
    if a.check:
        print("commitment, script hash and protocol hash verified")
        return
    if OUT.exists():
        sys.exit("FAIL: g0t2_fresh already exists (append-only).")
    seed = a.seed

    dirs_r23 = r23_origin_dirs()
    dirs_s01 = s01_origin_dirs() | {"neon-standalone"}
    exposed, n_exposed_docs = exposed_norm_paragraphs()

    reasons = {"excluded_dir_prefix": 0, "excluded_s01_origin": 0, "excluded_r23_origin": 0,
               "protected_path": 0, "ineligible_too_few_paragraphs": 0,
               "near_dup_exposed_paragraphs": 0, "within_corpus_near_dup_file": 0}
    universe = []
    for d in sorted(os.listdir(EXP)):
        full = EXP / d
        if not full.is_dir():
            continue
        if d.startswith("genesis-gen-") or d == "gate4":
            reasons["excluded_dir_prefix"] += 1
            continue
        if d in dirs_s01:
            reasons["excluded_s01_origin"] += 1
            continue
        if d in dirs_r23:
            reasons["excluded_r23_origin"] += 1
            continue
        for name in sorted(os.listdir(full)):
            if not name.lower().endswith(".md") or not (full / name).is_file():
                continue
            rel = f"{d}/{name}"
            if protected(rel):
                reasons["protected_path"] += 1
                continue
            universe.append(rel)

    eligible = {}
    for rel in universe:
        text = (EXP / rel).read_text(encoding="utf-8", errors="replace")
        kept = []
        for p in paragraphs(text):
            if protected(p) or any(c.search(p) for c in CRED):
                continue
            n = norm(p)
            if n in exposed:
                reasons["near_dup_exposed_paragraphs"] += 1
                continue
            kept.append((p, n))
        if len(kept) < PER_FILE:
            reasons["ineligible_too_few_paragraphs"] += 1
            continue
        eligible[rel] = kept

    chosen, dir_count, selected_norm = [], {}, set()
    picks = {}
    for rel in sorted(eligible, key=lambda r: sha(seed + "|" + r)):
        if len(chosen) >= TARGET_FILES:
            break
        d = os.path.dirname(rel)
        if dir_count.get(d, 0) >= MAX_PER_DIR:
            continue
        pick = pick_paragraphs(seed, rel, eligible[rel])
        if len(pick) < PER_FILE or any(n in selected_norm for _, n in pick):
            reasons["within_corpus_near_dup_file"] += 1
            continue
        chosen.append(rel)
        dir_count[d] = dir_count.get(d, 0) + 1
        picks[rel] = pick
        selected_norm.update(n for _, n in pick)
    if len(chosen) < TARGET_FILES:
        sys.exit(f"FAIL: {len(chosen)} files selected; {TARGET_FILES} required. Stopped; no corpus written.")

    excerpts = []
    for rel in chosen:
        text = (EXP / rel).read_text(encoding="utf-8", errors="replace")
        title = next((l.strip("# ").strip() for l in text.splitlines() if l.startswith("#")),
                     os.path.basename(rel))[:160]
        for p, _ in picks[rel]:
            excerpts.append({"origin_path": rel, "title": title, "text": p})
    if len(excerpts) != TARGET_FILES * PER_FILE:
        sys.exit(f"FAIL: {len(excerpts)} excerpts; {TARGET_FILES * PER_FILE} required.")

    docs, view = [], []
    for i, e in enumerate(excerpts, 1):
        doc_id = f"G0T2-DOC-{i:03d}"
        docs.append({"doc_id": doc_id, "source_type": "open_library_research_excerpt",
                     "origin_path": e["origin_path"], "title": e["title"], "text": e["text"],
                     "text_sha256": sha(e["text"])})
        view.append({"doc_id": doc_id, "title": e["title"], "text": e["text"],
                     "text_sha256": sha(e["text"])})
    corpus = {"schema": "genesis.g0_tier2.corpus/v1", "doc_count": len(docs), "docs": docs}
    author = {"schema": "genesis.g0_tier2.author_view/v1", "doc_count": len(view), "docs": view,
              "omitted_fields": ["origin_path", "revision_family"]}
    corpus_blob = json.dumps(corpus, indent=2, ensure_ascii=False) + "\n"
    author_blob = json.dumps(author, indent=2, ensure_ascii=False) + "\n"

    # Verification. Every check must pass before anything is written.
    checks = {
        "doc_count_200": len(docs) == 200,
        "doc_ids_exact_G0T2_DOC_001_to_200": [d["doc_id"] for d in docs] == [f"G0T2-DOC-{i:03d}" for i in range(1, 201)],
        "files_50": len(chosen) == TARGET_FILES,
        "max_2_per_directory": max(dir_count.values()) <= MAX_PER_DIR,
        "no_excluded_r23_directory": all(os.path.dirname(r) not in dirs_r23 for r in chosen),
        "no_excluded_s01_directory": all(os.path.dirname(r) not in dirs_s01 for r in chosen),
        "no_excerpt_in_exposed_set": all(norm(e["text"]) not in exposed for e in excerpts),
        "no_excerpt_duplicated_in_corpus": len({norm(e["text"]) for e in excerpts}) == 200,
        "author_view_has_no_origin_path": all("origin_path" not in d for d in view),
        "author_view_docs_match_corpus": [d["text"] for d in view] == [d["text"] for d in docs],
        "no_protected_token_in_selected_paths": all(not protected(r) for r in chosen),
    }
    if not all(checks.values()):
        sys.exit("FAIL: verification checks failed; nothing was written. " +
                 json.dumps({k: v for k, v in checks.items() if not v}))

    OUT.mkdir(parents=True)
    (OUT / "G0T2_CORPUS_V01.json").write_text(corpus_blob, encoding="utf-8", newline="\n")
    (OUT / "G0T2_AUTHOR_VIEW_V01.json").write_text(author_blob, encoding="utf-8", newline="\n")
    manifest = {
        "schema": "genesis.g0_tier2.selection_manifest/v1",
        "protocol": stage0["protocol"],
        "protocol_sha256": stage0["protocol_sha256"],
        "script_sha256": sha_file(Path(__file__).resolve()),
        "seed_commitment_verified": True,
        "seed_revealed": seed,
        "r23_manifest_sha256_used_for_exclusion": sha_file(R23_MANIFEST),
        "r23_excluded_directories": sorted(dirs_r23),
        "s01_origin_dirs_excluded": sorted(dirs_s01),
        "universe_files": len(universe),
        "eligible_files": len(eligible),
        "exclusion_reasons": reasons,
        "exposed_normalized_paragraphs": len(exposed),
        "exposed_documents_scanned": n_exposed_docs,
        "files_chosen": len(chosen),
        "excerpts": len(docs),
        "corpus_sha256": sha(corpus_blob),
        "author_view_sha256": sha(author_blob),
        "checks": checks,
        "chosen_files": [{"origin_path": r, "excerpts": len(picks[r]),
                          "paragraph_sha256": [sha(p) for p, _ in picks[r]]} for r in chosen],
    }
    (OUT / "G0T2_SELECTION_MANIFEST_V01.json").write_text(json.dumps(manifest, indent=2) + "\n",
                                                          encoding="utf-8", newline="\n")
    summary = {k: manifest[k] for k in ("universe_files", "eligible_files", "exclusion_reasons",
                                       "files_chosen", "excerpts", "corpus_sha256", "author_view_sha256")}
    summary["checks_all_pass"] = all(checks.values())
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
