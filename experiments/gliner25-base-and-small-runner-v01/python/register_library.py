"""Register GLiNER 2.5 Base & Small Runner experiment + artifacts + pain signals in Live Kammi V3."""
import hashlib
import json
import os
import urllib.request
from pathlib import Path

EXP = Path(r"C:\code land\clean-rust\experiments\gliner25-base-and-small-runner-v01")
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

    run_id = "experiment:gliner25-base-and-small-runner-v01:20261210"
    run_key = f"research:{run_id}"
    try:
        existing = mcp_call("graph_get_node", {"key": run_key})
        print("Existing node check:", existing)
    except Exception:
        print("Fresh key confirmed (not found).")

    r_run = mcp_call("graph_upsert_node", {
        "id": run_id,
        "namespace": "research",
        "kind": "experiment",
        "authority_status": "proposed",
        "title": "GLiNER 2.5 Base Optimization & GLiNER 2.5 Small Custom Rust Runner (Arms A-E)",
        "summary": (
            "Optimized GLiNER 2.5 Base (194M) and built a custom Rust FastBoundaryEngine for GLiNER 2.5 Small (74M) "
            "on RTX 3080 (ORT 1.30 CUDA 13 + cuDNN 9). Fused gather_boundary + length-sorted dynamic batching + "
            "GPU IoBinding + Hybrid FP16 encoder/FP32 head accelerated Base from 56.98s CPU / 4.70s CUDA to 1.125s (B=8) "
            "with zero batch drift in strict FP32 and zero gold-probe F1 loss. Small cut disk bundle -76.2% (179.70 MiB), "
            "VRAM delta -58.2% (+1296 MiB), and ran Shortrun 110 windows in 725.86ms (B=16, 78.5x vs CPU A1, 6.48x vs CUDA A2). "
            "On the single-annotator 36-passage exploratory gold probe (160 entities), Small+Rescue (Arm D) achieved R=0.919 / "
            "P=0.572 / F1=0.705 (beating raw Base R=0.831 / F1=0.548) with identical 21/28 (75.0%) novel recall, and Arm E "
            "selective routing (n=1) skipped 6/36 passages with zero recall or novel-recall loss (F1=0.739). Proposed evidence only."
        ),
        "tags": ["gliner25", "ner", "optimization", "small-model", "rust-runner", "cuda", "hybrid-fp16", "pharos-routing", "shortrun", "proposed"],
        "metadata": {
            "campaign": "gliner25-base-and-small-runner-v01",
            "disposition": "PROPOSED_EVIDENCE_DROP_IN_CONDITIONAL_ON_BATCHING_AND_RESCUE",
            "execution_authorized": True,
            "gold_probe_review_status": "single_annotator_exploratory_not_ground_truth",
            "shortrun_windows": 110,
            "base_cpu_ms": 56979.38,
            "base_cuda_baseline_ms": 4704.18,
            "base_opt_hybrid_b8_ms": 1124.98,
            "small_cpu_ms": 23757.18,
            "small_opt_hybrid_b8_ms": 821.84,
            "small_opt_hybrid_b16_ms": 725.86,
            "small_armD_b16_ms": 678.24,
            "small_armE_n1_b8_ms": 727.08,
            "small_disk_bundle_mib": 179.70,
            "base_disk_bundle_mib": 755.06,
            "small_vram_delta_b8_mib": 1296,
            "base_vram_delta_b8_mib": 3102,
        },
    })
    print("Upserted run:", r_run.get("key") if isinstance(r_run, dict) else r_run)

    artifacts = [
        ("gliner25-base-small-v01-report-md", "artifact", "GLiNER 2.5 Base & Small Runner Report", EXP / "REPORT.md"),
        ("gliner25-base-small-v01-receipt-summary", "receipt", "GLiNER 2.5 Base & Small Consolidated Receipt Summary", EXP / "RECEIPT-SUMMARY.json"),
        ("gliner25-base-small-v01-gold-probe-scores", "receipt", "GLiNER 2.5 Exploratory 36-Passage Gold Probe Scores (Arms A-E)", EXP / "receipts" / "gold_probe_scores.json"),
        ("gliner25-base-small-v01-vram-measurements", "receipt", "GLiNER 2.5 Live RTX 3080 VRAM & Disk Footprint Measurements", EXP / "receipts" / "vram_measurements.json"),
    ]

    for aid, akind, atitle, apath in artifacts:
        akey = f"research:{aid}"
        sha = sha256_file(apath)
        sz = apath.stat().st_size
        mcp_call("graph_upsert_node", {
            "id": aid,
            "namespace": "research",
            "kind": akind,
            "authority_status": "proposed",
            "title": atitle,
            "summary": f"{atitle} ({sz} bytes, sha256={sha[:16]}...)",
            "source_uri": str(apath),
            "evidence_sha256": sha,
            "tags": ["gliner25", "ner", "small-model", "proposed"],
            "metadata": {"byte_length": sz, "sha256": sha},
        })
        print(f"Upserted {akey}: {sz} B, sha256={sha}")
        mcp_call("graph_link", {"source_key": run_key, "target_key": akey, "kind": "produced"})

    pains = [
        (
            "gliner25-fp16-boundary-head-overflow-20261210",
            "Full FP16 conversion of GLiNER 2.5 gather_boundary head causes catastrophic logit overflow",
            "Converting gather_boundary_L{bucket} to FP16 dropped Shortrun mentions from 2,438 to 1,148 (Jaccard 0.465; Head16 vs Head32 logit_max_diff=205.26) due to -1e9 mask/scatter overflow. Keep gather_boundary in FP32 and use Hybrid encoder_fp16 (keep_io_types=True) + FP32 head instead (restores 0.9951 Jaccard and 0.000 gold-probe F1 delta).",
            ["gliner25", "fp16", "onnx", "numerical-overflow"],
        ),
        (
            "gliner25-deberta-cudagraph-if-node-20261210",
            "ORT CUDA Graph capture rejected on DeBERTa-v3 ONNX If control-flow nodes",
            "Enabling ORT CUDAExecutionProvider cuda_graph=true fails at Session::Initialize on DeBERTa-v3 encoder exports because the graph contains If control-flow nodes unsupported by CUDA graph capture. Use fused gather_boundary + length-sorted dynamic batching + GPU IoBinding instead.",
            ["gliner25", "cuda-graph", "deberta-v3", "onnxruntime"],
        ),
        (
            "gliner25-small-b1-gpu-launch-floor-20261210",
            "GLiNER 2.5 Small is slower than Base on GPU at batch_size=1 due to 12-layer launch latency",
            "GLiNER 2.5 Small narrows hidden_size (768->384) while retaining all 12 encoder layers. At B=1 on RTX 3080, Small (3,825 ms FP32 / 4,723 ms Hybrid FP16) is slower than Base (3,491 ms / 4,228 ms) because execution is kernel-launch bound. Always run Small with batched windows (B=8 or B=16) on GPU to realize its 1.52x speedup.",
            ["gliner25", "small-model", "batching", "gpu-latency"],
        ),
    ]
    for pid, ptitle, plesson, ptags in pains:
        pr = mcp_call("graph_record_pain", {
            "id": pid,
            "title": ptitle,
            "lesson": plesson,
            "tags": ptags,
            "targets": [run_key],
        })
        print("Recorded pain:", pid, pr if isinstance(pr, str) else pr.get("key"))

    cons = mcp_call("graph_verify_consistency", {})
    chk = mcp_call("graph_checkpoint", {})
    print("Consistency:", cons)
    print("Checkpoint:", chk)

    with urllib.request.urlopen("http://127.0.0.1:4196/health", timeout=5) as hr:
        print("Kammi-Link health:", hr.read().decode("utf-8"))


if __name__ == "__main__":
    main()
