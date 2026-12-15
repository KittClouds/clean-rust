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
LLAMA_KMC = base.LLAMA_KMC
LLAMA_BENCH = base.LLAMA_BENCH
CALIB_TXT = base.CALIB_TXT
KV_BIAS_GGUF = ART / "bonsai25_heretic_kv_bias_fa.gguf"
SLOT_SAVE_DIR = base.SLOT_SAVE_DIR


def main() -> None:
    env = os.environ.copy()
    env["PATH"] = str(PRISM_DIR) + ";" + env.get("PATH", "")

    # 1) Recalibrate K mean-center bias WITH -fa on so K-rotation matches llama-server -fa on
    if not CALIB_TXT.exists():
        base.build_calibration_corpus(CALIB_TXT)
    t0 = time.perf_counter()
    kmc_cmd = [
        str(LLAMA_KMC),
        "-m", str(MODEL_PATH),
        "-f", str(CALIB_TXT),
        "-o", str(KV_BIAS_GGUF),
        "-c", "1024",
        "--chunks", "24",
        "-fa", "on",
        "-ngl", "99",
    ]
    kmc_res = subprocess.run(kmc_cmd, capture_output=True, text=True, env=env, timeout=300)
    out_report: dict = {
        "vram_before": base.query_nvidia_vram(),
        "kv_mean_center_fa": {
            "returncode": kmc_res.returncode,
            "wall_s": round(time.perf_counter() - t0, 2),
            "output_bytes": KV_BIAS_GGUF.stat().st_size if KV_BIAS_GGUF.exists() else 0,
            "output_sha256": base.sha256_file(KV_BIAS_GGUF) if KV_BIAS_GGUF.exists() else "",
            "stderr_tail": kmc_res.stderr[-1200:],
        },
    }
    print("KMC -fa on rc=", kmc_res.returncode, flush=True)

    # 2) Quick Q4_0 deep context llama-bench at d=65536 (and d=98304 if VRAM admits)
    b_cmd = [
        str(LLAMA_BENCH),
        "-m", str(MODEL_PATH),
        "-ngl", "99",
        "-fa", "1",
        "-ctk", "q4_0",
        "-ctv", "q4_0",
        "-p", "512",
        "-n", "64",
        "-d", "65536,98304",
        "-r", "2",
        "-o", "json",
    ]
    b_res = subprocess.run(b_cmd, capture_output=True, text=True, env=env, timeout=600)
    out_report["llama_bench_q4_deep"] = {
        "returncode": b_res.returncode,
        "stdout_json": json.loads(b_res.stdout) if b_res.returncode == 0 and b_res.stdout.strip().startswith("[") else b_res.stdout[-1500:],
        "stderr_tail": b_res.stderr[-800:],
    }

    # 3) Server arms: B0 (uncal Q4_0), B1 (calibrated Heretic Q4_0), Tiered Q4_0 (--kv-vram-cells 4096), Tiered FP16 (--kv-vram-cells 4096)
    arms = [
        ("B25-B0_q4_uncal_mtp", ["-ctk", "q4_0", "-ctv", "q4_0", "--spec-type", "draft-mtp", "--spec-draft-n-min", "0", "--spec-draft-n-max", "3", "--spec-draft-p-min", "0.1"], 65536, 20000),
    ]
    if KV_BIAS_GGUF.exists() and kmc_res.returncode == 0:
        arms.append((
            "B25-B1_q4_heretic_bias_mtp",
            ["-ctk", "q4_0", "-ctv", "q4_0", "--kv-mean-center", str(KV_BIAS_GGUF), "--spec-type", "draft-mtp", "--spec-draft-n-min", "0", "--spec-draft-n-max", "3", "--spec-draft-p-min", "0.1"],
            65536,
            20000,
        ))
        arms.append((
            "B25-TIERED_4k_q4_pcie_mtp",
            ["-ctk", "q4_0", "-ctv", "q4_0", "--kv-mean-center", str(KV_BIAS_GGUF), "--kv-vram-cells", "4096", "--spec-type", "draft-mtp", "--spec-draft-n-min", "0", "--spec-draft-n-max", "3", "--spec-draft-p-min", "0.1"],
            65536,
            20000,
        ))
    arms.append((
        "B25-TIERED_4k_fp16_pcie_mtp",
        ["--kv-vram-cells", "4096", "--spec-type", "draft-mtp", "--spec-draft-n-min", "0", "--spec-draft-n-max", "3", "--spec-draft-p-min", "0.1"],
        65536,
        20000,
    ))

    arm_reports = []
    for arm_name, extra_args, ctx_sz, hay_toks in arms:
        print(f"=== Running arm {arm_name} (ctx={ctx_sz}, needle={hay_toks}) ===", flush=True)
        try:
            proc, base_url = base.start_server(arm_name, extra_args, ctx_sz)
            try:
                vram_loaded = base.query_nvidia_vram()
                eval_off = base.run_chat_eval(base_url, arm_name, enable_thinking=False, haystack_tokens=hay_toks)
                # Also test deep 42K tokens (needle=31000) to measure long-context accuracy & PCIe spillover throughput!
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
                vram_after_42k = base.query_nvidia_vram()

                slot_park = None
                if arm_name == "B25-B1_q4_heretic_bias_mtp":
                    slot_file = f"{arm_name}_slot0.bin"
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

                arm_reports.append({
                    "arm": arm_name,
                    "vram_loaded": vram_loaded,
                    "vram_after_42k": vram_after_42k,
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
            arm_reports.append({"arm": arm_name, "error": str(exc)})
        (ART / "bonsai25_q4_and_tiered_eval.json").write_text(
            json.dumps({**out_report, "arms": arm_reports}, indent=2), encoding="utf-8"
        )

    print("All Q4 & tiered evals complete.", flush=True)


if __name__ == "__main__":
    main()
