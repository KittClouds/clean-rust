"""Stage 01: Acquire pinned non-test candidate sources for DV-BANKV2-00 strictly onto Drive D."""

import hashlib
import json
import os
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

BANK_D_ROOT = Path(r"D:\Kinetic-Kammi\Research-Banks\DV-BANKV2-00")
RAW_ROOT = BANK_D_ROOT / "sources" / "raw"
MANIFEST_ROOT = BANK_D_ROOT / "sources" / "manifests"
LA02_RAW_ROOT = Path(r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\sources\raw")
WS_ROOT = Path(r"C:\code land\clean-rust\experiments\dv-bankv2-00")

DISK_CEILING_BYTES = 512 * 1024 * 1024  # 512 MiB

os.environ["TMP"] = str(BANK_D_ROOT / "scratch" / "tmp")
os.environ["TEMP"] = str(BANK_D_ROOT / "scratch" / "tmp")

PINS = {
    "fantasycoref": {
        "repo": "emorynlp/FantasyCoref",
        "sha": "241a1dc99c28975c0df424ea1c6d2d2040a97d09",
        "files": [
            "README.md",
            "data/GFT_split1/train.english.v4_gold_conll",
            "data/GFT_split1/dev.english.v4_gold_conll",
            "data/GFT_split2/dev.english.v4_gold_conll",
        ],
        "excluded": [
            "data/GFT_split1/test.english.v4_gold_conll",
            "data/GFT_split2/test.english.v4_gold_conll",
            "data/AFT_split3/test.english.v4_gold_conll",
            "data/AFT_original/test.english.v4_gold_conll",
        ],
    },
    "scier": {
        "repo": "edzq/SciER",
        "sha": "db347813de379eb200e0813bbfee350d67e7c701",
        "files": [
            "LICENSE",
            "README.md",
            "SciER/PLM/train.jsonl",
            "SciER/PLM/dev.jsonl",
        ],
        "excluded": [
            "SciER/PLM/test.jsonl",
            "SciER/PLM/test_ood.jsonl",
            "SciER/LLM/test.jsonl",
            "SciER/LLM/test_ood.jsonl",
        ],
    },
    "re2_docred": {
        "repo": "klassessg/re2-docred",
        "sha": "006412ef599a3fd6039b3746cc2d1e22fc600d62",
        "files": [
            "LICENSE",
            "README.md",
            "dataset/re2docred_train_re.json",
            "dataset/re2docred_dev_re.json",
        ],
        "excluded": [
            "dataset/re2docred_test_gn+sl.json",
            "dataset/re2docred_test_gn.json",
            "dataset/re2docred_test_re.json",
            "dataset/re2redfm_test_zh.json",
        ],
    },
    "uner_english_ewt": {
        "repo": "UniversalNER/UNER_English-EWT",
        "sha": "8ed072de2fd24022cc62458997fe96a8fe191ea4",
        "files": [
            "LICENSE.txt",
            "README.md",
            "en_ewt-ud-train.iob2",
            "en_ewt-ud-dev.iob2",
        ],
        "excluded": [
            "en_ewt-ud-test.iob2",
            "en_ewt-ud-test.stats",
        ],
    },
}


def fetch_bytes(url: str, timeout: int = 60) -> bytes:
    for attempt in range(3):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "Kammi-DV-BANKV2/1.0"})
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read()
        except Exception:
            if attempt == 2:
                raise
            time.sleep(1.0 + attempt)
    return b""


def download_pinned(source_key: str, repo: str, sha: str, rel_file: str) -> dict:
    assert "test" not in Path(rel_file).name.lower(), f"Refusing test file: {rel_file}"
    dst = RAW_ROOT / source_key / rel_file
    dst.parent.mkdir(parents=True, exist_ok=True)
    if dst.exists() and dst.stat().st_size > 0:
        data = dst.read_bytes()
    else:
        url = f"https://raw.githubusercontent.com/{repo}/{sha}/{rel_file}"
        data = fetch_bytes(url, timeout=90)
        dst.write_bytes(data)
    return {
        "source_key": source_key,
        "repo": repo,
        "commit_sha": sha,
        "rel_path": str(dst.relative_to(BANK_D_ROOT)),
        "bytes": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
    }


def dir_bytes(root: Path) -> int:
    return sum(p.stat().st_size for p in root.rglob("*") if p.is_file())


def main() -> None:
    t0 = time.perf_counter()
    MANIFEST_ROOT.mkdir(parents=True, exist_ok=True)
    tasks = []
    for sk, spec in PINS.items():
        for rf in spec["files"]:
            tasks.append((sk, spec["repo"], spec["sha"], rf))

    records = []
    with ThreadPoolExecutor(max_workers=4) as ex:
        futs = [ex.submit(download_pinned, *t) for t in tasks]
        for fut in as_completed(futs):
            records.append(fut.result())

    records.sort(key=lambda r: r["rel_path"])
    total_d_bytes = dir_bytes(BANK_D_ROOT)
    la02_bytes = dir_bytes(LA02_RAW_ROOT.parent.parent) if LA02_RAW_ROOT.exists() else 0
    assert total_d_bytes <= DISK_CEILING_BYTES, f"Disk ceiling exceeded: {total_d_bytes}"

    # Check FRAME manual drop presence
    frame_drop = BANK_D_ROOT / "sources" / "manual_drop" / "frame_curated_21981061"
    frame_zips = sorted(frame_drop.glob("*.zip"))

    per_src = {}
    for sk in PINS:
        sub = [r for r in records if r["source_key"] == sk]
        per_src[sk] = {
            "files": len(sub),
            "bytes": sum(r["bytes"] for r in sub),
            "commit_sha": PINS[sk]["sha"],
            "excluded_splits": PINS[sk]["excluded"],
        }

    manifest = {
        "contract": "dv-bankv2.raw-acquisition-manifest/v1",
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "elapsed_sec": round(time.perf_counter() - t0, 3),
        "drive_d_bankv2_bytes": total_d_bytes,
        "drive_d_disk_ceiling_bytes": DISK_CEILING_BYTES,
        "la02_shared_parent_bytes_note": la02_bytes,
        "file_count": len(records),
        "per_source": per_src,
        "reused_read_only_la02_raw_sources": {
            "craft_v5_train_dev": str(LA02_RAW_ROOT / "craft_v5"),
            "re_docred": str(LA02_RAW_ROOT / "re_docred"),
            "gum_coref": str(LA02_RAW_ROOT / "gum_coref"),
            "litbank_coref": str(LA02_RAW_ROOT / "litbank_coref"),
        },
        "frame_curated_21981061_status": {
            "status": "PRESENT_READY" if frame_zips else "PENDING_MANUAL_DROP_ZENODO_TIMEOUT_OR_BOT_GATE",
            "expected_drop_dir": str(frame_drop),
            "found_zips": [str(p.name) for p in frame_zips],
            "note": "Zenodo API/HTTPS timed out for automated CLI fetch in this environment; manual browser download of curated ~4 MB data.zip from https://zenodo.org/records/21981061 (CC-BY-4.0, NO images, NO restricted 18724632) may be placed in expected_drop_dir and ingested deterministically.",
        },
        "quarantined_zero_download_sources": [
            "freethenation/conll-crossner-ner-with-context (LA2-QX protected test exclusion)",
            "kowndinya23/flan2021-coreference (LA2-X provenance investigation required)",
            "kowndinya23/flan2021-coreference-held-out (LA2-X quarantine)",
            "NovelCR (LA2-X CC-BY-NC + ChatGPT candidate generation + unverified text rights)",
            "FiNERweb / NuNER / Pile-NER / Euro-GLiNER-X (LA2-X generated supervision)",
            "DWIE (LA2-X unresolved text rights)",
            "uCDCR / MCECR (FUTURE_CROSS_DOC_BANK)",
        ],
    }

    (MANIFEST_ROOT / "RAW-DOWNLOAD-MANIFEST.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    (MANIFEST_ROOT / "RAW-FILES-SHA256.jsonl").write_text(
        "\n".join(json.dumps(r) for r in records) + "\n", encoding="utf-8"
    )
    (WS_ROOT / "receipts" / "RAW-DOWNLOAD-MANIFEST.json").write_text(
        json.dumps(manifest, indent=2) + "\n", encoding="utf-8"
    )

    # UNER vs CorefUD 1.4 intersection audit
    uner_corefud_audit = {
        "contract": "dv-bankv2.uner-corefud-intersection-audit/v1",
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "language_scope": "en",
        "uner_english_corpora": [
            {"repo": "UniversalNER/UNER_English-EWT", "license": "CC-BY-SA-4.0", "splits_acquired": ["train", "dev"]},
            {"repo": "UniversalNER/UNER_English-PUD", "license": "NOASSERTION/Other", "splits_acquired": []},
        ],
        "corefud_1_4_english_corpora": [
            {"name": "English-GUM", "status": "ALREADY_EXPOSED_IN_LA01R_REGRESSION_ONLY"},
            {"name": "English-LitBank", "status": "ALREADY_EXPOSED_IN_LA01R_REGRESSION_ONLY"},
            {"name": "English-FantasyCoref", "status": "ACQUIRED_DIRECTLY_FROM_EMORYNLP_NON_TEST"},
            {"name": "English-ParCorFull", "status": "PARALLEL_EN_DE_SMALL_SEPARATE_LICENSE_DEFERRED"},
        ],
        "english_intersection_count": 0,
        "verdict": "NO_ENGLISH_UNER_COREFUD_INTERSECTION_IN_1_4",
        "rationale": "English UNER treebanks (EWT, PUD) have zero overlap with CorefUD 1.4 English treebanks (GUM, LitBank, FantasyCoref, ParCorFull). UNER_English-EWT (train+dev) is retained in LA2-T as grounded UD typed NER (PER/ORG/LOC), never falsely joined with CorefUD.",
    }
    (WS_ROOT / "receipts" / "UNER-COREFUD-INTERSECTION-AUDIT.json").write_text(
        json.dumps(uner_corefud_audit, indent=2) + "\n", encoding="utf-8"
    )

    print(f"Stage 01 DONE in {time.perf_counter() - t0:.2f}s | D: bytes={total_d_bytes / (1024*1024):.2f} MiB | files={len(records)}")
    print(json.dumps(per_src, indent=2))


if __name__ == "__main__":
    main()
