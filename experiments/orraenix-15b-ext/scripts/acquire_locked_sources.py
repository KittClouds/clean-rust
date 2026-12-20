"""Acquire only the source files frozen for 15B-ext a001 and verify Git blobs."""
from __future__ import annotations

import hashlib
import json
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "data" / "source-cache-v01"
UA = "FrozenFabrique-15B-ext-a001/1.0"
REPOS = {
    "ewt": ("UniversalDependencies/UD_English-EWT", "491be069d36e378f67c29f183699eea88308ea42", [
        "LICENSE.txt", "README.md", "en_ewt-ud-train.conllu", "en_ewt-ud-dev.conllu", "en_ewt-ud-test.conllu"]),
    "gum": ("UniversalDependencies/UD_English-GUM", "8e168382a25686ca6253deb7c4ef839494ddb154", [
        "LICENSE.txt", "README.md", "en_gum-ud-train.conllu", "en_gum-ud-dev.conllu", "en_gum-ud-test.conllu"]),
    "med": ("verypluming/MED", "860ba36ce95ecba9f1ebe348d3d8cf1b3cba435a", [
        "LICENSE", "README.md", "MED.tsv"]),
    "marvin": ("BeckyMarvin/LM_syneval", "edb737877a02092807ac55e165d653108b8e1509", [
        "LICENSE.md", "README.md", "data/templates/all_test_sents.txt"]),
    "syntaxgym": ("cpllab/syntactic-generalization", "2f42038477a9f03ab66f308a963ed49864cd8111", [
        "LICENSE", "README.md", "test_suites/README.md"]),
}
DIRECT = {
    "fracas/fracas.xml": "https://nlp.stanford.edu/~wcmac/downloads/fracas.xml",
    "fracas/fracas-problems.dtd": "https://nlp.stanford.edu/~wcmac/downloads/fracas-problems.dtd",
    "wsc273/WSCollection.xml": "https://cs.nyu.edu/faculty/davise/papers/WinogradSchemas/WSCollection.xml",
}


def fetch(url: str) -> tuple[bytes, dict[str, str]]:
    request = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(request, timeout=30) as response:
        return response.read(), {k.lower(): v for k, v in response.headers.items()}


def git_blob_sha1(data: bytes) -> str:
    return hashlib.sha1(b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest()


def save(rel: str, data: bytes) -> dict[str, object]:
    path = OUT / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    return {"path": str(path.relative_to(ROOT)).replace("\\", "/"),
            "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}


def main() -> None:
    if OUT.exists():
        raise SystemExit(f"Refusing to overwrite existing source cache: {OUT}")
    entries: list[dict[str, object]] = []
    for name, (repo, commit, paths) in REPOS.items():
        tree_url = f"https://api.github.com/repos/{repo}/git/trees/{commit}?recursive=1"
        tree_bytes, _ = fetch(tree_url)
        tree = json.loads(tree_bytes)
        if tree.get("sha") != commit:
            raise RuntimeError(f"Pinned tree mismatch for {repo}: {tree.get('sha')}")
        blobs = {x["path"]: x["sha"] for x in tree["tree"] if x.get("type") == "blob"}
        if name == "syntaxgym":
            paths = paths + sorted(p for p in blobs if p.startswith("test_suites/csv/") and p.endswith(".csv"))
        for rel in paths:
            expected = blobs.get(rel)
            if not expected:
                raise RuntimeError(f"Pinned file absent: {repo}@{commit}:{rel}")
            raw_url = f"https://raw.githubusercontent.com/{repo}/{commit}/{rel}"
            data, headers = fetch(raw_url)
            actual_blob = git_blob_sha1(data)
            if actual_blob != expected:
                raise RuntimeError(f"Git blob mismatch: {repo}@{commit}:{rel}: {actual_blob} != {expected}")
            rec = save(f"{name}/{rel}", data)
            rec.update({"source": f"{repo}@{commit}:{rel}", "git_blob_sha1": expected})
            entries.append(rec)
    for rel, url in DIRECT.items():
        data, headers = fetch(url)
        rec = save(rel, data)
        rec.update({"source": url, "last_modified": headers.get("last-modified"),
                    "etag": headers.get("etag"), "identity": "acquired-byte-hash; no immutable upstream revision"})
        entries.append(rec)
    manifest = {
        "schema_version": "15B-EXT-SOURCE-MANIFEST-v1",
        "attempt": "15B-ext-a001",
        "authority": "Owner GO Amendment 01",
        "created_epoch_seconds": int(time.time()),
        "source_count": len(entries),
        "sources": entries,
        "retention": "Local developmental evidence only; source texts are not copied into Library metadata records.",
    }
    path = ROOT / "results" / "15B-EXT-SOURCE-MANIFEST-V01.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"source_count": len(entries), "manifest": str(path),
                      "manifest_sha256": hashlib.sha256(path.read_bytes()).hexdigest()}, indent=2))


if __name__ == "__main__":
    main()
