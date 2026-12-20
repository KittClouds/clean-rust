import hashlib
import json
import os
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

EXT_ROOT = Path(r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01")
RAW_ROOT = EXT_ROOT / "sources" / "raw"
DISK_CEILING_BYTES = 512 * 1024 * 1024

# Enforce Drive D temp env
os.environ["TMP"] = str(EXT_ROOT / "receipts")
os.environ["TEMP"] = str(EXT_ROOT / "receipts")

GUM_REV = "1d999e5a0327ecb83015007774f6a9be23ecbc41"
LITBANK_REV = "3e50db0ffc033d7ccbb94f4d88f6b99210328ed8"
REDOCRED_REV = "e0ab3489edfe72c968261bffed5243b6fefddd22"
CRAFT_REV = "aa33f367b13eae8d50d2c312d6204e9b90ee43bf"


def fetch_bytes(url: str, timeout: int = 30) -> bytes:
    for attempt in range(3):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "Kammi-LA02-Acquire/1.0"})
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read()
        except Exception:
            if attempt == 2:
                raise
            time.sleep(1.0 + attempt)
    return b""


def download_file(url: str, dst: Path) -> tuple[str, int, str]:
    dst.parent.mkdir(parents=True, exist_ok=True)
    if dst.exists() and dst.stat().st_size > 0:
        data = dst.read_bytes()
    else:
        data = fetch_bytes(url, timeout=45)
        dst.write_bytes(data)
    return str(dst.relative_to(EXT_ROOT)), len(data), hashlib.sha256(data).hexdigest()


def dir_bytes(root: Path) -> int:
    return sum(p.stat().st_size for p in root.rglob("*") if p.is_file())


t0 = time.time()
records = []

# 1. GUM V12.2.0 coref/gum/tsv/ + coref/wiki_map.tab + LICENSE.md (DA-REG extension)
gum_dir = RAW_ROOT / "gum_coref"
gum_tree_url = f"https://api.github.com/repos/amir-zeldes/gum/git/trees/{GUM_REV}?recursive=1"
gum_tree = json.loads(fetch_bytes(gum_tree_url).decode("utf-8"))["tree"]
gum_targets = []
for node in gum_tree:
    path = node["path"]
    if node["type"] != "blob":
        continue
    if path in ("LICENSE.md", "coref/README.md", "coref/wiki_map.tab") or path.startswith("coref/gum/tsv/"):
        if "GENTLE" in Path(path).name:
            # Exclude GENTLE even from auxiliary download per Section 2.2
            continue
        gum_targets.append((f"https://raw.githubusercontent.com/amir-zeldes/gum/{GUM_REV}/{path}", gum_dir / path))

print(f"Downloading GUM coref files: {len(gum_targets)}")
with ThreadPoolExecutor(max_workers=4) as ex:
    futs = [ex.submit(download_file, u, p) for u, p in gum_targets]
    for fut in as_completed(futs):
        rel, sz, sha = fut.result()
        records.append({"source": "gum_v12.2.0_coref", "rel_path": rel, "bytes": sz, "sha256": sha})

# 2. LitBank coref/brat/ + README.md (DA-REG extension)
lb_dir = RAW_ROOT / "litbank_coref"
lb_tree = json.loads(fetch_bytes(f"https://api.github.com/repos/dbamman/litbank/git/trees/{LITBANK_REV}?recursive=1").decode("utf-8"))["tree"]
lb_targets = []
for node in lb_tree:
    path = node["path"]
    if node["type"] != "blob":
        continue
    if path in ("README.md",) or path.startswith("coref/brat/") or path.startswith("coref/conll/"):
        lb_targets.append((f"https://raw.githubusercontent.com/dbamman/litbank/{LITBANK_REV}/{path}", lb_dir / path))

print(f"Downloading LitBank coref files: {len(lb_targets)}")
with ThreadPoolExecutor(max_workers=4) as ex:
    futs = [ex.submit(download_file, u, p) for u, p in lb_targets]
    for fut in as_completed(futs):
        rel, sz, sha = fut.result()
        records.append({"source": "litbank_v1_coref", "rel_path": rel, "bytes": sz, "sha256": sha})

# 3. Re-DocRED (ONLY train_revised.json & dev_revised.json + README; NO test_revised.json) + rel_info.json.gz
rd_dir = RAW_ROOT / "re_docred"
for fname in ["README.md", "train_revised.json", "dev_revised.json"]:
    u = f"https://huggingface.co/datasets/tonytan48/Re-DocRED/resolve/{REDOCRED_REV}/{fname}"
    rel, sz, sha = download_file(u, rd_dir / fname)
    records.append({"source": "re_docred", "rel_path": rel, "bytes": sz, "sha256": sha})
    print(f"  Re-DocRED {fname}: {sz} B")

rel_info_u = "https://huggingface.co/datasets/thunlp/docred/resolve/7985b4e0371e6c61a756feb41b7b27becf71c666/data/rel_info.json.gz"
rel, sz, sha = download_file(rel_info_u, rd_dir / "rel_info.json.gz")
records.append({"source": "docred_rel_info", "rel_path": rel, "bytes": sz, "sha256": sha})

# 4. CRAFT v5.0.2 (ONLY train+dev 67 articles; STRICTLY EXCLUDE craft-ids-test.txt)
craft_dir = RAW_ROOT / "craft_v5"
for meta_file in [
    "LICENSE.txt",
    "README.md",
    "articles/ids/README.txt",
    "articles/ids/craft-ids-train.txt",
    "articles/ids/craft-ids-dev.txt",
    "articles/ids/craft-ids-test.txt",
    "articles/ids/craft-idmappings.txt",
]:
    download_file(f"https://raw.githubusercontent.com/lhunter-lab/CRAFT/{CRAFT_REV}/{meta_file}", craft_dir / meta_file)

train_ids = [x.strip() for x in (craft_dir / "articles/ids/craft-ids-train.txt").read_text(encoding="utf-8").splitlines() if x.strip()]
dev_ids = [x.strip() for x in (craft_dir / "articles/ids/craft-ids-dev.txt").read_text(encoding="utf-8").splitlines() if x.strip()]
test_ids = {x.strip() for x in (craft_dir / "articles/ids/craft-ids-test.txt").read_text(encoding="utf-8").splitlines() if x.strip()}
allowed_ids = sorted(set(train_ids + dev_ids) - test_ids)
assert len(allowed_ids) == 67, f"Expected 67 train+dev CRAFT IDs, got {len(allowed_ids)}"
assert not (set(allowed_ids) & test_ids)

craft_targets = []
# Text, copyright, structural sentences, coref xml, and human concept annotations (non-OWL)
concept_paths = [
    ("CHEBI", "concept-annotation/CHEBI/CHEBI/Annotations"),
    ("CL", "concept-annotation/CL/CL/Annotations"),
    ("NCBITaxon", "concept-annotation/NCBITaxon/NCBITaxon/Annotations"),
    ("PR", "concept-annotation/PR/PR/Annotations"),
    ("SO", "concept-annotation/SO/SO/Annotations"),
    ("UBERON", "concept-annotation/UBERON/UBERON/Annotations"),
    ("MONDO", "concept-annotation/MONDO/MONDO_without_genotype_annotations/Annotations"),
]
# Verify MONDO directory existence from CRAFT tree once
craft_tree = json.loads(fetch_bytes(f"https://api.github.com/repos/lhunter-lab/CRAFT/git/trees/{CRAFT_REV}?recursive=1").decode("utf-8"))["tree"]
craft_blobs = {n["path"] for n in craft_tree if n["type"] == "blob"}

for pid in allowed_ids:
    candidates = [
        f"articles/txt/{pid}.txt",
        f"articles/txt/{pid}.copyright",
        f"coreference-annotation/knowtator-2/{pid}.xml",
        f"structural-annotation/sections-and-typography/knowtator-2/{pid}.xml",
    ]
    for _, cdir in concept_paths:
        candidates.append(f"{cdir}/{pid}.xml")
    for p in candidates:
        if p in craft_blobs:
            craft_targets.append((f"https://raw.githubusercontent.com/lhunter-lab/CRAFT/{CRAFT_REV}/{p}", craft_dir / p))

print(f"Downloading CRAFT train+dev files ({len(allowed_ids)} articles, 0 test): {len(craft_targets)} files")
with ThreadPoolExecutor(max_workers=4) as ex:
    futs = [ex.submit(download_file, u, p) for u, p in craft_targets]
    for fut in as_completed(futs):
        rel, sz, sha = fut.result()
        records.append({"source": "craft_v5_train_dev", "rel_path": rel, "bytes": sz, "sha256": sha})

total_bytes = dir_bytes(EXT_ROOT)
assert total_bytes <= DISK_CEILING_BYTES, f"Disk ceiling exceeded: {total_bytes}"

manifest = {
    "contract": "la02.raw-source-download-manifest/v1",
    "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    "elapsed_sec": round(time.time() - t0, 3),
    "drive_d_extension_bytes": total_bytes,
    "drive_d_disk_ceiling_bytes": DISK_CEILING_BYTES,
    "file_count": len(records),
    "excluded_official_test_splits": [
        "GENTLE (excluded from primary and regression)",
        "Re-DocRED test_revised.json",
        "DocRED test.json.gz / train_distant.json",
        "CRAFT craft-ids-test.txt (30 articles excluded)",
    ],
    "craft_allowed_ids_count": len(allowed_ids),
    "craft_excluded_test_ids_count": len(test_ids),
    "files_sha256_summary": {
        "total_bytes": sum(r["bytes"] for r in records),
        "per_source": {
            src: {
                "files": sum(1 for r in records if r["source"] == src),
                "bytes": sum(r["bytes"] for r in records if r["source"] == src),
            }
            for src in sorted({r["source"] for r in records})
        },
    },
}
(EXT_ROOT / "sources" / "manifests" / "RAW-DOWNLOAD-MANIFEST.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
(EXT_ROOT / "sources" / "manifests" / "RAW-FILES-SHA256.jsonl").write_text(
    "\n".join(json.dumps(r) for r in sorted(records, key=lambda x: x["rel_path"])) + "\n", encoding="utf-8"
)
print(f"DONE in {time.time()-t0:.2f}s | Drive D extension bytes={total_bytes/1024/1024:.2f} MiB | files={len(records)}")
print(json.dumps(manifest["files_sha256_summary"], indent=2))
