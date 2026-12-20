import json
import os
import pathlib
import subprocess
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import eval_bonsai25 as base

ART = base.ART
MODEL_PATH = base.MODEL_PATH
PRISM_DIR = base.PRISM_DIR
LLAMA_PPL = PRISM_DIR / "llama-perplexity.exe"
KV_BIAS_ROT = ART / "bonsai25_heretic_kv_bias_q4rot.gguf"
KV_BIAS_NOROT = ART / "bonsai25_heretic_kv_bias_fa.gguf"
PPL_CORPUS = ART / "ppl_eval_corpus.txt"
SLOT_SAVE_DIR = base.SLOT_SAVE_DIR


def build_heldout_ppl_corpus(path: pathlib.Path) -> None:
    sections = [
        """fn binary_search_interval(ranges: &[(u64, u64)], target: u64) -> Option<usize> {
    let mut lo = 0usize;
    let mut hi = ranges.len();
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        if ranges[mid].1 <= target {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    if lo < ranges.len() && ranges[lo].0 <= target && target < ranges[lo].1 {
        Some(lo)
    } else {
        None
    }
}
""",
        """In hybrid linear-plus-softmax state-space transformers, seventy-five percent of the layer depth maintains fixed-rank recurrent matrix memory whose resident footprint remains strictly independent of conversation turn count, whereas the remaining one-fourth full attention blocks dominate long-horizon memory bandwidth across host-device buses.
""",
        """CREATE TABLE experiment_runs (run_id TEXT PRIMARY KEY, hardware_profile TEXT NOT NULL, context_tokens INTEGER NOT NULL, kv_format TEXT NOT NULL, accept_rate REAL NOT NULL, median_decode_tok_s REAL NOT NULL, recorded_at TEXT NOT NULL);
SELECT kv_format, AVG(median_decode_tok_s) FROM experiment_runs WHERE context_tokens >= 32768 GROUP BY kv_format;
""",
        """When transferring partial online-softmax statistics (running maximum m_i, unnormalized sum l_i, and numerator vectors O_i) from CPU prefix workers back to GPU merge kernels, coalescing all 16 full-attention layers reduces PCIe round-trip synchronization barriers from 32 small transfers down to two compact batched DMA operations.
""",
    ]
    text = "\n\n".join(f"### Document Block {i}\n{sections[i % len(sections)]}" for i in range(16))
    path.write_text(text, encoding="utf-8")


def run_ppl(label: str, extra_args: list[str], env_override: dict | None = None) -> dict:
    env = os.environ.copy()
    env["PATH"] = str(PRISM_DIR) + ";" + env.get("PATH", "")
    if env_override:
        env.update(env_override)
    cmd = [
        str(LLAMA_PPL),
        "-m", str(MODEL_PATH),
        "-f", str(PPL_CORPUS),
        "-c", "512",
        "--chunks", "4",
        "-ngl", "99",
        "-fa", "on",
        *extra_args,
    ]
    t0 = time.perf_counter()
    res = subprocess.run(cmd, capture_output=True, text=True, env=env, timeout=180)
    dt = time.perf_counter() - t0
    ppl_line = ""
    for line in (res.stdout + "\n" + res.stderr).splitlines():
        if "Final estimate" in line or "PPL =" in line:
            ppl_line = line.strip()
    return {
        "label": label,
        "returncode": res.returncode,
        "wall_s": round(dt, 2),
        "ppl_line": ppl_line,
        "stdout_tail": res.stdout[-500:],
        "stderr_tail": res.stderr[-500:] if res.returncode != 0 else "",
    }


def main() -> None:
    build_heldout_ppl_corpus(PPL_CORPUS)
    report: dict = {"perplexity_checks": [], "arms": []}

    # 1) Held-out perplexity comparison across F16, Q4_0 uncalibrated, and Q4_0 + Heretic bias centering
    ppl_configs = [
        ("f16_kv_ref", ["-ctk", "f16", "-ctv", "f16"], None),
        ("q4_0_rot_uncal", ["-ctk", "q4_0", "-ctv", "q4_0"], None),
        ("q4_0_rot_kmc", ["-ctk", "q4_0", "-ctv", "q4_0", "--kv-mean-center", str(KV_BIAS_ROT)], None),
        ("q4_0_norot_uncal", ["-ctk", "q4_0", "-ctv", "q4_0"], {"LLAMA_ATTN_ROT_DISABLE": "1"}),
        ("q4_0_norot_kmc", ["-ctk", "q4_0", "-ctv", "q4_0", "--kv-mean-center", str(KV_BIAS_NOROT)], {"LLAMA_ATTN_ROT_DISABLE": "1"}),
    ]
    for lbl, args, eov in ppl_configs:
        print(f"=== PPL: {lbl} ===", flush=True)
        report["perplexity_checks"].append(run_ppl(lbl, args, eov))

    # 2) Server Arm B25-B1 (Q4_0 + Heretic mean-center K-bias + MTP + slot save/restore)
    print("=== Server Arm B25-B1_q4_heretic_bias_mtp ===", flush=True)
    try:
        proc, base_url = base.start_server(
            "B25-B1_q4_heretic_bias_mtp",
            ["-ctk", "q4_0", "-ctv", "q4_0", "--kv-mean-center", str(KV_BIAS_ROT), "--spec-type", "draft-mtp", "--spec-draft-n-min", "0", "--spec-draft-n-max", "3", "--spec-draft-p-min", "0.1"],
            65536,
        )
        try:
            vram_loaded = base.query_nvidia_vram()
            eval_off = base.run_chat_eval(base_url, "B25-B1_q4_heretic_bias_mtp", enable_thinking=False, haystack_tokens=20000)

            deep_hay, deep_exp = base.make_haystack(31000, seed=4242)
            t0_d = time.perf_counter()
            deep_resp = base.http_json(
                f"{base_url}/v1/chat/completions",
                {
                    "model": "bonsai-2.5",
                    "messages": [{"role": "user", "content": f"{deep_hay}\n\nOutput ONLY JSON {{\"alpha\", \"beta\", \"gamma\"}} from the log entries."}],
                    "max_tokens": 96,
                    "chat_template_kwargs": {"enable_thinking": False},
                    "temperature": 0.7,
                    "top_p": 0.8,
                    "top_k": 20,
                    "min_p": 0.0,
                    "presence_penalty": 1.5,
                },
                timeout=300.0,
            )
            dt_d = time.perf_counter() - t0_d
            d_msg = deep_resp["choices"][0]["message"].get("content") or ""
            d_hits = sum(1 for v in deep_exp.values() if v in d_msg)

            slot_file = "B25-B1_42k_slot0.bin"
            ts0 = time.perf_counter()
            sv = base.http_json(f"{base_url}/slots/0?action=save", {"filename": slot_file}, timeout=90.0)
            sv_ms = (time.perf_counter() - ts0) * 1000.0
            tr0 = time.perf_counter()
            rs = base.http_json(f"{base_url}/slots/0?action=restore", {"filename": slot_file}, timeout=90.0)
            rs_ms = (time.perf_counter() - tr0) * 1000.0
            fpath = SLOT_SAVE_DIR / slot_file
            slot_park = {
                "save_ms": round(sv_ms, 2),
                "restore_ms": round(rs_ms, 2),
                "file_bytes": fpath.stat().st_size if fpath.exists() else 0,
                "save_resp": sv,
                "restore_resp": rs,
            }
            report["arms"].append({
                "arm": "B25-B1_q4_heretic_bias_mtp",
                "vram_loaded": vram_loaded,
                "thinking_off": eval_off,
                "deep_42k_needle": {
                    "hits_of_3": d_hits,
                    "pass": d_hits == 3,
                    "expected": deep_exp,
                    "wall_s": round(dt_d, 3),
                    "timings": deep_resp.get("timings", {}),
                    "usage": deep_resp.get("usage", {}),
                    "snippet": d_msg[:220],
                },
                "slot_park_restore": slot_park,
            })
        finally:
            base.stop_server(proc)
    except Exception as exc:
        report["arms"].append({"arm": "B25-B1_q4_heretic_bias_mtp", "error": str(exc)})

    (ART / "bonsai25_kmc_and_128k_eval.json").write_text(json.dumps(report, indent=2), encoding="utf-8")

    # 3) Server Arm B25-TIERED_4k_q4_pcie_128k: 131,072 ctx on 12 GB RTX 3080 via Q4_0 + --kv-vram-cells 4096 + Heretic bias + MTP!
    print("=== Server Arm B25-TIERED_4k_q4_pcie_128k (ctx=131072, needle ~95K tok) ===", flush=True)
    try:
        proc, base_url = base.start_server(
            "B25-TIERED_4k_q4_pcie_128k",
            ["-ctk", "q4_0", "-ctv", "q4_0", "--kv-mean-center", str(KV_BIAS_ROT), "--kv-vram-cells", "4096", "--spec-type", "draft-mtp", "--spec-draft-n-min", "0", "--spec-draft-n-max", "3", "--spec-draft-p-min", "0.1"],
            131072,
        )
        try:
            vram_loaded = base.query_nvidia_vram()
            # Also benchmark 42K tokens on tiered Q4_0 for direct apples-to-apples comparison vs B25-B1 and B25-TIERED_4k_fp16!
            hay_42, exp_42 = base.make_haystack(31000, seed=4242)
            t0_42 = time.perf_counter()
            resp_42 = base.http_json(
                f"{base_url}/v1/chat/completions",
                {
                    "model": "bonsai-2.5",
                    "messages": [{"role": "user", "content": f"{hay_42}\n\nOutput ONLY JSON {{\"alpha\", \"beta\", \"gamma\"}} from the log entries."}],
                    "max_tokens": 96,
                    "chat_template_kwargs": {"enable_thinking": False},
                    "temperature": 0.7,
                    "top_p": 0.8,
                    "top_k": 20,
                    "min_p": 0.0,
                    "presence_penalty": 1.5,
                },
                timeout=300.0,
            )
            dt_42 = time.perf_counter() - t0_42
            m42 = resp_42["choices"][0]["message"].get("content") or ""

            # And ~95K tokens (haystack=70000 words -> ~95K tokens) on a 12 GB RTX 3080!
            hay_95, exp_95 = base.make_haystack(70000, seed=9595)
            t0_95 = time.perf_counter()
            resp_95 = base.http_json(
                f"{base_url}/v1/chat/completions",
                {
                    "model": "bonsai-2.5",
                    "messages": [{"role": "user", "content": f"{hay_95}\n\nOutput ONLY JSON {{\"alpha\", \"beta\", \"gamma\"}} from the log entries."}],
                    "max_tokens": 96,
                    "chat_template_kwargs": {"enable_thinking": False},
                    "temperature": 0.7,
                    "top_p": 0.8,
                    "top_k": 20,
                    "min_p": 0.0,
                    "presence_penalty": 1.5,
                },
                timeout=420.0,
            )
            dt_95 = time.perf_counter() - t0_95
            m95 = resp_95["choices"][0]["message"].get("content") or ""
            vram_after_95 = base.query_nvidia_vram()

            report["arms"].append({
                "arm": "B25-TIERED_4k_q4_pcie_128k",
                "vram_loaded": vram_loaded,
                "vram_after_95k": vram_after_95,
                "needle_42k": {
                    "hits_of_3": sum(1 for v in exp_42.values() if v in m42),
                    "expected": exp_42,
                    "wall_s": round(dt_42, 3),
                    "timings": resp_42.get("timings", {}),
                    "usage": resp_42.get("usage", {}),
                    "snippet": m42[:220],
                },
                "needle_95k": {
                    "hits_of_3": sum(1 for v in exp_95.values() if v in m95),
                    "expected": exp_95,
                    "wall_s": round(dt_95, 3),
                    "timings": resp_95.get("timings", {}),
                    "usage": resp_95.get("usage", {}),
                    "snippet": m95[:220],
                },
            })
        finally:
            base.stop_server(proc)
    except Exception as exc:
        report["arms"].append({"arm": "B25-TIERED_4k_q4_pcie_128k", "error": str(exc)})

    (ART / "bonsai25_kmc_and_128k_eval.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print("Complete -> bonsai25_kmc_and_128k_eval.json", flush=True)


if __name__ == "__main__":
    main()
