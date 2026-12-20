#!/usr/bin/env python3
"""Hash every file in the bounded predecessor campaign census."""
from __future__ import annotations

import hashlib
import json
import pathlib
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]
CENSUS_PATH = ROOT / "results" / "GF07-CAMPAIGN-CENSUS-V01.json"
OUTPUT = ROOT / "results" / "GF07-ARTIFACT-CUSTODY-MATRIX-V01.json"


def digest(path: pathlib.Path) -> tuple[int, str]:
    hasher = hashlib.sha256()
    total = 0
    with path.open("rb", buffering=1024 * 1024) as stream:
        while block := stream.read(1024 * 1024):
            total += len(block)
            hasher.update(block)
    return total, hasher.hexdigest()


def expected_hashes(workspace: pathlib.Path, campaign: str) -> dict[str, tuple[int, str]]:
    names = {
        "GF00+GF01": "SOURCE-MANIFEST-V01.json",
        "GF02": "SOURCE-MANIFEST-GF02-V02.json",
        "GF03": "sources/SOURCE-MANIFEST-GF03-V01.json",
        "GF04": "SOURCE-MANIFEST-GF04-V01.json",
        "GF05": "SOURCE-MANIFEST-GF05-V01.json",
        "GF05R": "SOURCE-MANIFEST-GF05R-V02.json",
        "GF06": "SOURCE-MANIFEST-GF06-V01.json",
    }
    path = workspace / names[campaign]
    if campaign != "GF06":
        return {}
    manifest = json.loads(path.read_bytes())
    return {row["path"]: (row["bytes"], row["sha256"]) for row in manifest["files"]}


def main() -> None:
    census = json.loads(CENSUS_PATH.read_bytes())
    rows = []
    expected_seen = 0
    missing = 0
    changed_size = 0
    manifest_hash_checks = 0
    start = time.perf_counter()
    for campaign in census["campaigns"]:
        workspace = pathlib.Path(campaign["workspace"]).resolve()
        expected = expected_hashes(workspace, campaign["campaign"])
        for item in campaign["file_listing"]:
            relative = pathlib.PurePosixPath(item["path"])
            path = workspace.joinpath(*relative.parts)
            try:
                resolved = path.resolve(strict=True)
                resolved.relative_to(workspace)
            except (FileNotFoundError, ValueError, OSError):
                missing += 1
                rows.append({"campaign": campaign["campaign"], "path": item["path"],
                             "expected_census_bytes": item["bytes"], "observed_bytes": None,
                             "sha256": None, "custody_class": "MISSING_CONFIRMED",
                             "basis": "Present in the frozen local census listing; path is absent or escapes the scoped workspace."})
                continue
            size, value = digest(resolved)
            status = "MATCH"
            base = expected.get(item["path"])
            if base:
                expected_seen += 1
                manifest_hash_checks += 1
                if (size, value) != base:
                    status = "SOURCE_MANIFEST_MISMATCH"
            elif size != item["bytes"]:
                status = "CENSUS_SIZE_CHANGED"
                changed_size += 1
            rows.append({"campaign": campaign["campaign"], "path": item["path"],
                         "expected_census_bytes": item["bytes"], "observed_bytes": size,
                         "sha256": value, "custody_class": "LOCALLY_VERIFIED",
                         "census_size_status": "MATCH" if size == item["bytes"] else "CHANGED",
                         "source_manifest_status": status if base else "NO_PER_FILE_HASH_IN_PREDECESSOR_MANIFEST",
                         "expected_sha256": base[1] if base else None,
                         "expected_manifest_bytes": base[0] if base else None})
    by_campaign = {}
    for row in rows:
        agg = by_campaign.setdefault(row["campaign"], {"files": 0, "bytes_hashed": 0, "missing": 0,
                                                          "source_manifest_checks": 0, "mismatches": 0})
        agg["files"] += 1
        if row["observed_bytes"] is None:
            agg["missing"] += 1
        else:
            agg["bytes_hashed"] += row["observed_bytes"]
            agg["source_manifest_checks"] += int(row.get("expected_sha256") is not None)
            agg["mismatches"] += int(row.get("source_manifest_status") == "SOURCE_MANIFEST_MISMATCH")
    result = {"schema": "gf07.artifact-custody-matrix.v1", "campaign": census["campaign"],
              "bounded_scope": "All file paths enumerated by GF07-CAMPAIGN-CENSUS-V01 across local GF00/01 through GF06 workspaces, including GF05R; no new archive traversal.",
              "entries": len(rows), "hashed_bytes": sum(r["observed_bytes"] or 0 for r in rows),
              "missing_confirmed_within_census": missing, "census_size_changes": changed_size,
              "per_file_predecessor_manifest_hash_checks": manifest_hash_checks,
              "manifest_hash_mismatches": sum(v["mismatches"] for v in by_campaign.values()),
              "elapsed_seconds": round(time.perf_counter() - start, 3), "by_campaign": by_campaign,
              "entries_detail": rows,
              "interpretation": "LOCALLY_VERIFIED means current bytes were read and SHA-256 hashed. For files without a predecessor per-file digest this verifies present content identity only; it does not prove identity to an earlier run. GF06 per-file hashes were compared to its frozen source manifest."}
    OUTPUT.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({k: v for k, v in result.items() if k != "entries_detail"}, separators=(",", ":")))


if __name__ == "__main__":
    main()
