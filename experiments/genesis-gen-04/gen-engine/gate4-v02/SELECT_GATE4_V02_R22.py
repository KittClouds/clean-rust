"""Gate 4 V02 deterministic corpus selection (protocol R2.2; R2.1 §3 with amendment A1).

Stdlib only. Fail-closed. Writes an append-only corpus, manifest and receipt. Never prints
excerpt text. Excerpt text is written only into G4V2_CORPUS_V01.json.

Usage:
    python -I SELECT_GATE4_V02.py --seed <hex>            # verify commitment, then select
    python -I SELECT_GATE4_V02.py --seed <hex> --check    # verify commitment and script hash only

The seed must satisfy SHA-256(seed) == seed_commitment_sha256 in STAGE0_FREEZE.json, and this
script's SHA-256 must equal script_sha256 there. Both are checked before any candidate file
is read.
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
OUT = HERE / "selection_v02"
STAGE0 = HERE / "STAGE0_R22_FREEZE.json"

TARGET_FILES = 50
PER_FILE = 4
FAMILIES_REQUIRED = 3  # R2.2 amendment A1 (was 8 in R2.1)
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
VERSION_RE = re.compile(r"(?i)^(.*?)[_-]?(?:v|r)(\d{1,2})\.md$")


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
    return stage0


def exposed_norm_paragraphs():
    """Normalized paragraph hashes of exposed developmental material (S01, GEN-04, GEN-00)."""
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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", required=True)
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    stage0 = verify_commitment(a.seed)
    if a.check:
        print("commitment and script hash verified")
        return
    if OUT.exists():
        sys.exit("FAIL: selection_v01 already exists (append-only).")
    seed = a.seed
    exposed_dirs = s01_origin_dirs() | {"neon-standalone"}
    exposed, n_exposed_docs = exposed_norm_paragraphs()

    reasons = {"excluded_dir_prefix": 0, "excluded_s01_origin": 0, "protected_path": 0,
               "ineligible_too_few_paragraphs": 0, "near_dup_exposed_paragraphs": 0}
    universe = []
    for d in sorted(os.listdir(EXP)):
        full = EXP / d
        if not full.is_dir():
            continue
        if d.startswith("genesis-gen-") or d == "gate4":
            reasons["excluded_dir_prefix"] += 1
            continue
        if d in exposed_dirs:
            reasons["excluded_s01_origin"] += 1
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
        m = VERSION_RE.match(os.path.basename(rel))
        family = (os.path.dirname(rel), m.group(1).lower()) if m else None
        eligible[rel] = {"paras": kept, "family": family}

    fam_members = {}
    for rel, info in eligible.items():
        if info["family"]:
            fam_members.setdefault(info["family"], []).append(rel)
    fams = [k for k, v in fam_members.items() if len(v) >= 2]
    fams.sort(key=lambda k: sha(seed + "|" + "|".join(k)))
    if len(fams) < FAMILIES_REQUIRED:
        sys.exit(f"FAIL: {len(fams)} revision families with two eligible members; {FAMILIES_REQUIRED} required. "
                 "Stopped; no corpus written.")
    chosen = []
    family_files = set()
    selected_norm = set()
    dir_count = {}
    family_of = {}
    for k in fams[:FAMILIES_REQUIRED]:
        members = sorted(fam_members[k], key=lambda r: sha(seed + "|" + r))[:2]
        for r in members:
            chosen.append(r)
            family_files.add(r)
            family_of[r] = k
            dir_count[os.path.dirname(r)] = dir_count.get(os.path.dirname(r), 0) + 1
    fill_candidates = sorted((r for r in eligible if r not in family_files), key=lambda r: sha(seed + "|" + r))
    for r in fill_candidates:
        if len(chosen) >= TARGET_FILES:
            break
        d = os.path.dirname(r)
        if dir_count.get(d, 0) >= MAX_PER_DIR:
            continue
        ranked = sorted(eligible[r]["paras"], key=lambda pn: sha(seed + "|" + r + "|" + pn[1]))
        pick, seen = [], set()
        for p, n in ranked:
            if n in seen:
                continue
            seen.add(n)
            pick.append((p, n))
            if len(pick) == PER_FILE:
                break
        if len(pick) < PER_FILE or any(n in selected_norm for _, n in pick):
            reasons.setdefault("within_corpus_near_dup_file", 0)
            reasons["within_corpus_near_dup_file"] += 1
            continue
        chosen.append(r)
        dir_count[d] = dir_count.get(d, 0) + 1
        eligible[r]["pick"] = pick
        selected_norm.update(n for _, n in pick)
    if len(chosen) < TARGET_FILES:
        sys.exit(f"FAIL: {len(chosen)} files selected; {TARGET_FILES} required. Stopped; no corpus written.")

    # Family members get their excerpts chosen with the same per-file rule.
    for r in chosen:
        if "pick" not in eligible[r]:
            ranked = sorted(eligible[r]["paras"], key=lambda pn: sha(seed + "|" + r + "|" + pn[1]))
            pick, seen = [], set()
            for p, n in ranked:
                if n in seen:
                    continue
                seen.add(n)
                pick.append((p, n))
                if len(pick) == PER_FILE:
                    break
            eligible[r]["pick"] = pick

    excerpts = []
    for r in chosen:
        text = (EXP / r).read_text(encoding="utf-8", errors="replace")
        title = next((l.strip("# ").strip() for l in text.splitlines() if l.startswith("#")), os.path.basename(r))[:160]
        for p, _ in eligible[r]["pick"]:
            excerpts.append({"origin_path": r, "title": title, "text": p,
                             "revision_family": "/".join(family_of[r]) if r in family_of else None})
    if len(excerpts) != TARGET_FILES * PER_FILE:
        sys.exit(f"FAIL: {len(excerpts)} excerpts; {TARGET_FILES * PER_FILE} required.")

    docs = []
    for i, e in enumerate(excerpts, 1):
        docs.append({"doc_id": f"G4V2-DOC-{i:03d}", "source_type": "open_library_research_excerpt",
                     "origin_path": e["origin_path"], "title": e["title"], "text": e["text"],
                     "text_sha256": sha(e["text"]), "revision_family": e["revision_family"]})
    corpus = {"schema": "genesis.gate4_v02.corpus/v1", "doc_count": len(docs), "docs": docs}
    blob = json.dumps(corpus, indent=2, ensure_ascii=False) + "\n"
    manifest = {
        "schema": "genesis.gate4_v02.selection_manifest/v1",
        "protocol": "R2.2 §4 (amends R2.1 §3.2 family minimum to 3)",
        "stage0_protocol_sha256": stage0["protocol_sha256"],
        "script_sha256": sha_file(Path(__file__).resolve()),
        "seed_commitment_verified": True,
        "universe_files": len(universe),
        "eligible_files": len(eligible),
        "exclusion_reasons": reasons,
        "exposed_normalized_paragraphs": len(exposed),
        "exposed_documents_scanned": n_exposed_docs,
        "s01_origin_dirs_excluded": sorted(exposed_dirs),
        "revision_families_seeded": [list(k) for k in fams[:FAMILIES_REQUIRED]],
        "family_eligibility_count": len(fams),
        "files_chosen": len(chosen),
        "excerpts": len(docs),
        "authentic_validity_metadata_present": False,
        "authentic_metadata_note": "No validity interval is inferred. Recorded per document by the selector review (protocol §3.4).",
        "corpus_sha256": sha(blob),
        "chosen_files": [{"origin_path": r, "revision_family": "/".join(family_of[r]) if r in family_of else None,
                          "paragraph_sha256": [sha(p) for p, _ in eligible[r]["pick"]]} for r in chosen],
    }
    OUT.mkdir(parents=True)
    (OUT / "G4V2_CORPUS_V01.json").write_text(blob, encoding="utf-8", newline="\n")
    (OUT / "G4V2_SELECTION_MANIFEST_V01.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n")
    summary = {k: manifest[k] for k in ("eligible_files", "exclusion_reasons", "files_chosen", "excerpts", "corpus_sha256")}
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
