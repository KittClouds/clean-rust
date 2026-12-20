"""Build the immutable v02 clone manifest after the 15B-00 smoke receipt exists."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path


PACKAGE = Path(__file__).resolve().parents[1]
PARENT_MANIFEST = (
    PACKAGE.parent
    / "orraenix-agent-frozen-clone-v01"
    / "manifests"
    / "FROZEN-CLONE-MANIFEST-V01.json"
)
MANIFEST = PACKAGE / "manifests" / "FROZEN-CLONE-MANIFEST-V02.json"
SMOKE_RECEIPT = PACKAGE / "receipts" / "15B-00-CLONE-SMOKE-ATTEMPT-02.json"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def main() -> None:
    parent_bytes = PARENT_MANIFEST.read_bytes()
    manifest = json.loads(parent_bytes)
    smoke = (
        json.loads(SMOKE_RECEIPT.read_text(encoding="utf-8"))
        if SMOKE_RECEIPT.is_file()
        else {"status": "NOT_RUN"}
    )
    manifest.update(
        {
            "clone_id": "orraenix-agent-frozen-clone-v02",
            "staged_utc_date": "2026-12-16",
            "clone_state": (
                "STAGED_SMOKE_PASSED_NOT_QUALIFIED"
                if smoke.get("status") == "PASS"
                else "STAGED_SMOKE_NOT_PASSED"
            ),
            "parent_clone_manifest_sha256": hashlib.sha256(parent_bytes).hexdigest(),
            "interface": {
                **manifest["interface"],
                "mcp_tool_count": 14,
                "published_tools_are_read_only": True,
                "state_isolation": "mandatory ORRAENIX_FDR11_CLONE_STATE_DIR with per-process child directory",
                "embedding_dependency": "live Jina disabled via --fixture-embed; neural, hybrid, and adaptive search denied",
                "deterministic_search_modes": ["exact", "fuzzy", "lexical"],
                "default_search_mode": "lexical",
                "host_tool_prefix_translation": "orraenix_ MCP names mapped to unprefixed host tools",
            },
            "clean_room_scope": {
                "allowed_search_modes": ["exact", "fuzzy", "lexical"],
                "blocked_search_modes": ["semantic", "hybrid", "adaptive"],
                "witness_calculus_lanes": [
                    "Chrysalis exact/FST",
                    "Dragonfly fuzzy automata",
                    "GENESIS positional BM25F",
                    "exact byte-slice source reads",
                    "Pharos CSR graph operations",
                ],
                "live_jina_enabled": False,
                "live_workbench_hall_liber_phoenix_ner_access": False,
            },
        }
    )
    manifest["smoke_gate"] = smoke
    manifest["artifacts"] = [
        {
            "path": path.relative_to(PACKAGE).as_posix(),
            "bytes": path.stat().st_size,
            "sha256": sha256(path),
        }
        for path in sorted(PACKAGE.rglob("*"))
        if path.is_file() and path != MANIFEST
    ]
    manifest["manifest_self_hash_excluded"] = True
    MANIFEST.write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
        newline="\n",
    )
    print(
        json.dumps(
            {
                "manifest": MANIFEST.as_posix(),
                "artifact_count": len(manifest["artifacts"]),
                "manifest_sha256": sha256(MANIFEST),
                "smoke_status": manifest["smoke_gate"].get("status"),
            },
            indent=2,
        )
    )


if __name__ == "__main__":
    main()
