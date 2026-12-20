"""Gate 4 fresh open-Library corpus builder (GEN-ACQ fresh evaluation preparation).

Deterministic, dry-run by default. Selects workspace Markdown excerpts that were NOT used by
NEON S01 or by GENESIS-GEN development, excludes protected/custody/credential material, and
writes a corpus in the NEON S01 schema plus a manifest of every inclusion and exclusion rule.

It prints counts and hashes only -- never excerpt text -- so the operator preparing the corpus
is not exposed to its content beyond what the rules require.

Usage:
    python -I build_gate4_corpus.py <repo_root>            # dry run (counts only)
    python -I build_gate4_corpus.py <repo_root> --write    # write corpus + manifest
"""
import hashlib
import json
import os
import re
import sys

SEED = "GATE4-FRESH-OPEN-LIBRARY-V01-20261130"
TARGET_FILES = 48
EXCERPTS_PER_FILE = 4
REVISION_SIBLINGS_MAX = 12
REVISION_FAMILIES = 6
MIN_CHARS, MAX_CHARS = 150, 700

# Development / exposed material: never eligible.
EXCLUDED_DIR_PREFIXES = (
    "experiments/genesis-gen-",
    "experiments/neon-standalone",
)
# Protected scientific histories, custody and sealed material (GENESIS-GEN charter boundary list
# plus custody/credential vocabulary). Matched case-insensitively against path and excerpt text.
PROTECTED_TOKENS = (
    "custody", "sealed", "seal-", "held_out", "held-out", "heldout", "holdout", "128-jev", "jev",
    "witness", "ff-ub", "beir", "h1-qual", "fob01", "confirmatory", "prospective", "forecast",
    "credential", "secret", "token=", "kammi_token", "phoenix_native.token", "oauth",
)
CREDENTIAL_PATTERNS = (
    re.compile(r"(?i)\b(password|passwd|api[_-]?key|bearer)\b"),
    re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----"),
    re.compile(r"\bsk-[A-Za-z0-9]{16,}"),
    re.compile(r"\b[A-Fa-f0-9]{40,}\b"),  # long hashes/tokens: avoid hash-only excerpts
)
VERSION_RE = re.compile(r"(?i)^(.*?)(?:[_-]?(?:v|r)(\d{1,2}))(\.md)$")


def h(s):
    return hashlib.sha256(s.encode("utf-8")).hexdigest()


def rank(key):
    return h(SEED + "|" + key)


def s01_origin_dirs(root):
    path = os.path.join(root, "experiments", "neon-standalone", "instrument", "s01_exhaustive_corpus.json")
    with open(path, encoding="utf-8") as f:
        docs = json.load(f)["docs"]
    dirs, files = set(), set()
    for d in docs:
        o = d.get("origin_path", "")
        if o and not o.startswith("fixture:"):
            files.add(o)
            parts = o.split("/")
            dirs.add("/".join(parts[:2]) if parts[0] == "experiments" else "/".join(parts[:3]))
    return dirs, files


def protected(text):
    low = text.lower()
    return any(t in low for t in PROTECTED_TOKENS)


def candidate_files(root, s01_dirs):
    exp = os.path.join(root, "experiments")
    out, excluded = [], {"s01_or_dev_dir": 0, "protected_path": 0}
    for d in sorted(os.listdir(exp)):
        rel_dir = "experiments/" + d
        full = os.path.join(exp, d)
        if not os.path.isdir(full):
            continue
        if rel_dir in s01_dirs or rel_dir.startswith(EXCLUDED_DIR_PREFIXES):
            excluded["s01_or_dev_dir"] += 1
            continue
        for name in sorted(os.listdir(full)):  # top level of each experiment directory only
            if not name.lower().endswith(".md"):
                continue
            rel = rel_dir + "/" + name
            if protected(rel):
                excluded["protected_path"] += 1
                continue
            out.append(rel)
    return out, excluded


def paragraphs(text):
    for block in re.split(r"\n\s*\n", text):
        p = " ".join(block.split())
        if MIN_CHARS <= len(p) <= MAX_CHARS and re.search(r"[A-Za-z]{4,}", p):
            yield p


def main():
    root = os.path.abspath(sys.argv[1])
    write = "--write" in sys.argv
    s01_dirs, s01_files = s01_origin_dirs(root)
    files, excluded = candidate_files(root, s01_dirs)
    files.sort(key=rank)

    # Revision families: files whose names differ only by a version suffix.
    def family(rel):
        m = VERSION_RE.match(os.path.basename(rel))
        return (os.path.dirname(rel), m.group(1).lower()) if m else None

    by_family = {}
    for rel in files:
        fam = family(rel)
        if fam:
            by_family.setdefault(fam, []).append(rel)

    chosen, seen_dirs = [], {}
    rejected = {"protected_text": 0, "credential_pattern": 0, "too_few_excerpts": 0}
    excerpts = []
    siblings_added = 0

    def take(rel):
        nonlocal siblings_added
        with open(os.path.join(root, rel), encoding="utf-8", errors="replace") as f:
            body = f.read()
        title_line = next((l.strip("# ").strip() for l in body.splitlines() if l.startswith("#")), os.path.basename(rel))
        paras = []
        for p in paragraphs(body):
            if protected(p):
                rejected["protected_text"] += 1
                continue
            if any(r.search(p) for r in CREDENTIAL_PATTERNS):
                rejected["credential_pattern"] += 1
                continue
            paras.append(p)
        if len(paras) < 2:
            rejected["too_few_excerpts"] += 1
            return False
        paras.sort(key=lambda p: rank(rel + "|" + p))
        for p in paras[:EXCERPTS_PER_FILE]:
            excerpts.append({"origin_path": rel, "title": title_line[:160], "text": p})
        chosen.append(rel)
        return True

    # Seed revision-sensitive material first: up to REVISION_FAMILIES families, two versions each.
    families = sorted((k for k, v in by_family.items() if len(v) >= 2), key=lambda k: rank("|".join(k)))
    n_fam = 0
    for fam in families:
        if n_fam >= REVISION_FAMILIES:
            break
        members = sorted(by_family[fam], key=rank)[:2]
        before = len(chosen)
        took = [m for m in members if take(m)]
        if len(took) < 2:
            # roll back a half family so every seeded family has two versions
            for m in took:
                chosen.remove(m)
                excerpts[:] = [e for e in excerpts if e["origin_path"] != m]
            continue
        assert len(chosen) == before + 2
        d = os.path.dirname(members[0])
        seen_dirs[d] = seen_dirs.get(d, 0) + 2
        n_fam += 1
        siblings_added += 1

    for rel in files:
        if len(chosen) >= TARGET_FILES:
            break
        if rel in chosen:
            continue
        d = os.path.dirname(rel)
        if seen_dirs.get(d, 0) >= 2:  # at most two files per experiment directory
            continue
        if not take(rel):
            continue
        seen_dirs[d] = seen_dirs.get(d, 0) + 1
        fam = family(rel)
        if fam and siblings_added < REVISION_SIBLINGS_MAX:
            for sib in sorted(by_family.get(fam, []), key=rank):
                if sib not in chosen and siblings_added < REVISION_SIBLINGS_MAX and take(sib):
                    siblings_added += 1
                    break

    docs = []
    for i, e in enumerate(excerpts, 1):
        docs.append({
            "doc_id": f"G4-DOC-{i:03d}",
            "source_type": "opened_workspace_excerpt",
            "origin_path": e["origin_path"],
            "title": e["title"],
            "text": e["text"],
            "text_sha256": h(e["text"]),
        })
    overlap = sorted(set(chosen) & s01_files)
    assert not overlap, overlap
    corpus = {"schema": "genesis.gate4.fresh_open_library_corpus.v1", "doc_count": len(docs), "docs": docs}
    blob = json.dumps(corpus, indent=2, ensure_ascii=False) + "\n"
    manifest = {
        "schema": "genesis.gate4.corpus_manifest.v1",
        "status": "CORPUS_FROZEN_CANDIDATE__AWAITING_OWNER_SOURCE_AUTHORIZATION",
        "seed": SEED,
        "builder_sha256": h(open(__file__, encoding="utf-8").read()),
        "rules": {
            "source": "top-level Markdown files of experiments/* workspace directories",
            "excluded_dirs": ["all NEON S01 origin directories"] + list(EXCLUDED_DIR_PREFIXES),
            "protected_tokens": list(PROTECTED_TOKENS),
            "credential_patterns": [r.pattern for r in CREDENTIAL_PATTERNS],
            "excerpt_chars": [MIN_CHARS, MAX_CHARS],
            "files": TARGET_FILES, "excerpts_per_file": EXCERPTS_PER_FILE,
            "max_files_per_directory": 2, "revision_siblings_max": REVISION_SIBLINGS_MAX, "revision_families_seeded_max": REVISION_FAMILIES,
        },
        "s01_origin_dirs_excluded": sorted(s01_dirs),
        "candidate_files": len(files),
        "excluded_counts": {**excluded, **rejected},
        "chosen_files": chosen,
        "revision_siblings_added": siblings_added,
        "doc_count": len(docs),
        "corpus_sha256": h(blob),
        "exposure_note": "Builder printed counts and hashes only. The GEN-ACQ developer did not read excerpt text. Fresh to GEN-ACQ development; not guaranteed unseen by every agent in the workspace.",
    }
    print(json.dumps({k: manifest[k] for k in ("candidate_files", "excluded_counts", "revision_siblings_added", "doc_count", "corpus_sha256")}, indent=1))
    print("chosen files:", len(chosen), "directories:", len(seen_dirs))
    if write:
        here = os.path.dirname(os.path.abspath(__file__))
        for name in ("gate4_corpus_v01.json", "GATE4_CORPUS_MANIFEST_V01.json"):
            assert not os.path.exists(os.path.join(here, name)), f"append-only: {name} exists"
        with open(os.path.join(here, "gate4_corpus_v01.json"), "w", encoding="utf-8", newline="\n") as f:
            f.write(blob)
        with open(os.path.join(here, "GATE4_CORPUS_MANIFEST_V01.json"), "w", encoding="utf-8", newline="\n") as f:
            json.dump(manifest, f, indent=2)
            f.write("\n")
        print("written")
    else:
        print("dry run; pass --write to freeze")


if __name__ == "__main__":
    main()
