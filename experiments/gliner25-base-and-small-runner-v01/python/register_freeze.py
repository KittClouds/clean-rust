"""Register the GLiNER 2.5 Candidate Freeze (Preferred #1 + Next Best 3) in Live Kammi V3."""
import hashlib
import json
import os
import urllib.request
from pathlib import Path

FROZEN = Path(r"C:\code land\clean-rust\experiments\gliner25-base-and-small-runner-v01\frozen")
TOK_PATH = Path(os.environ["LOCALAPPDATA"]) / "KammiV3" / "worker.token"


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()


def main():
    token = TOK_PATH.read_text(encoding="utf-8").strip()
    req_id = 0

    def mcp_call(tool: str, arguments: dict):
        nonlocal req_id
        req_id += 1
        body = json.dumps({
            "jsonrpc": "2.0",
            "id": req_id,
            "method": "tools/call",
            "params": {"name": tool, "arguments": arguments},
        }).encode("utf-8")
        req = urllib.request.Request(
            "http://127.0.0.1:4193/mcp",
            data=body,
            headers={
                "Authorization": f"Bearer {token}",
                "Host": "127.0.0.1:4193",
                "Content-Type": "application/json",
            },
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=15) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        if "error" in data:
            raise RuntimeError(f"MCP error on {tool}: {data}")
        content = data.get("result", {}).get("content", [])
        txt = content[0].get("text", "") if content else ""
        if data.get("result", {}).get("isError", False):
            raise RuntimeError(f"Tool error on {tool}: {txt}")
        try:
            return json.loads(txt)
        except Exception:
            return txt

    parent_key = "research:experiment:gliner25-base-and-small-runner-v01:20261210"
    freeze_id = "note:gliner25-base-small-v01-candidate-freeze:20261210"
    freeze_key = f"research:{freeze_id}"

    mcp_call("graph_upsert_node", {
        "id": freeze_id,
        "namespace": "research",
        "kind": "note",
        "authority_status": "proposed",
        "title": "GLiNER 2.5 Candidate Freeze v01 (Owner Default FREEZE-01 + Next Best 3)",
        "summary": (
            "Immutable SHA-256 candidate freeze (40/40 unique files verified, 0 failed) for GLiNER 2.5 FastBoundaryEngine. "
            "Owner-selected preferred default: FREEZE-01-SMALL-HYBRID-ARMD (GLiNER 2.5 Small, Hybrid FP16 encoder + FP32 boundary head, "
            "configurable B8/B16, Arm D deterministic rescue, full 100% neural coverage default; selective routing n=1 optional, n=2/3 experimental; "
            "179.70 MiB disk, +1,296 MiB VRAM at B8, 678.24 ms Shortrun at B16). "
            "Next best 3 frozen fallbacks: FREEZE-02-BASE-HYBRID-RESCUE (high-capacity cold-start fallback, 405.75 MiB, 1,125 ms B8), "
            "FREEZE-03-SMALL-FP32-STRICT (strict IEEE FP32 zero-batch-drift Small + 2.40x faster CPU fallback, 313.67 MiB, 996.6 ms GPU / 23.76 s CPU), "
            "and FREEZE-04-BASE-FP32-STRICT (audit-grade reference oracle matching 2,438/2,438 CPU A1 within 2.98e-6 at 1,686.4 ms). "
            "Read-only frozen binary staged at D:\\phoenix-models\\gliner25-frozen-v01\\bin\\gliner25-fast-runner.exe. Proposed frozen candidates only."
        ),
        "tags": ["gliner25", "candidate-freeze", "small-model", "arm-d", "hybrid-fp16", "reality-v-input", "proposed"],
        "metadata": {
            "freeze_pack_id": "gliner25-base-and-small-runner-freeze-v01",
            "owner_selected_default": "FREEZE-01-SMALL-HYBRID-ARMD",
            "next_best_3": [
                "FREEZE-02-BASE-HYBRID-RESCUE",
                "FREEZE-03-SMALL-FP32-STRICT",
                "FREEZE-04-BASE-FP32-STRICT",
            ],
            "verified_unique_files": 40,
            "frozen_binary_sha256": "a16e6bfed5d9bda2518d6f7bb62438e9e791429118d76c8648a7c89876b32cfb",
        },
    })
    mcp_call("graph_link", {"source_key": freeze_key, "target_key": parent_key, "kind": "derived_from"})
    mcp_call("graph_link", {"source_key": parent_key, "target_key": freeze_key, "kind": "produced"})

    deliverables = [
        ("gliner25-base-small-v01-freeze-manifest", "receipt", "GLiNER 2.5 Candidate Freeze v01 Master SHA-256 Manifest", FROZEN / "FREEZE-MANIFEST.json"),
        ("gliner25-base-small-v01-freeze-spec", "artifact", "GLiNER 2.5 Candidate Freeze v01 Specification & Recipes", FROZEN / "FREEZE-SPEC.md"),
    ]
    for did, dkind, dtitle, dpath in deliverables:
        dkey = f"research:{did}"
        sha = sha256_file(dpath)
        sz = dpath.stat().st_size
        mcp_call("graph_upsert_node", {
            "id": did,
            "namespace": "research",
            "kind": dkind,
            "authority_status": "proposed",
            "title": dtitle,
            "summary": f"{dtitle} ({sz} bytes, sha256={sha[:16]}...)",
            "source_uri": str(dpath),
            "evidence_sha256": sha,
            "tags": ["gliner25", "candidate-freeze", "proposed"],
            "metadata": {"byte_length": sz, "sha256": sha},
        })
        mcp_call("graph_link", {"source_key": freeze_key, "target_key": dkey, "kind": "produced"})
        print(f"Upserted {dkey}: {sz} B, sha256={sha}")

    cons = mcp_call("graph_verify_consistency", {})
    chk = mcp_call("graph_checkpoint", {})
    print("Consistency:", cons)
    print("Checkpoint:", chk)


if __name__ == "__main__":
    main()
