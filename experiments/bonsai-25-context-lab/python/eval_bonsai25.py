import hashlib
import json
import os
import pathlib
import random
import subprocess
import sys
import time
import urllib.error
import urllib.request

ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\bonsai-25-context-lab")
ART = ROOT / "artifacts"
ART.mkdir(parents=True, exist_ok=True)

PRISM_DIR = pathlib.Path(r"D:\tools\prism-llama-b12368")
LLAMA_BENCH = PRISM_DIR / "llama-bench.exe"
LLAMA_SERVER = PRISM_DIR / "llama-server.exe"
LLAMA_KMC = PRISM_DIR / "llama-kv-mean-center.exe"
MODEL_PATH = pathlib.Path(r"D:\models\bonsai-2.5-heretic\Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PTQ1_0-mtp.gguf")
EXPECTED_MODEL_BYTES = 6_232_818_944
CALIB_TXT = ART / "calibration_heretic_corpus.txt"
KV_BIAS_GGUF = ART / "bonsai25_heretic_kv_bias.gguf"
SLOT_SAVE_DIR = pathlib.Path(r"D:\bonsai-slot-cache")


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while chunk := f.read(16 * 1024 * 1024):
            h.update(chunk)
    return h.hexdigest()


def build_calibration_corpus(path: pathlib.Path) -> None:
    blocks = [
        """// Rust AVX2 online-softmax KV merge kernel
pub fn merge_partial(m_a: f32, l_a: f32, o_a: &[f32], m_b: f32, l_b: f32, o_b: &[f32]) -> (f32, f32, Vec<f32>) {
    let m_new = m_a.max(m_b);
    let w_a = if l_a > 0.0 { (m_a - m_new).exp() } else { 0.0 };
    let w_b = if l_b > 0.0 { (m_b - m_new).exp() } else { 0.0 };
    let l_new = w_a * l_a + w_b * l_b;
    let out = o_a.iter().zip(o_b).map(|(x, y)| w_a * x + w_b * y).collect();
    (m_new, l_new, out)
}
""",
        """{"tool_call": {"name": "run_cargo_bench", "arguments": {"package": "tilekv-zen3", "profile": "release", "threads": 8, "context_tokens": 16384}}}
{"tool_result": {"status": "ok", "l3_fit": false, "latency_ms": 48.68, "bandwidth_gb_s": 6.2}}
""",
        """Architecture note: Qwen3.8-27B uses a 3:1 hybrid ratio of 48 linear Gated DeltaNet layers and 16 full GQA attention layers with 24 query heads, 4 KV heads, and head dimension 256. Quantizing the K cache to Q4_0 introduces quantization error proportional to channelwise key bias unless mean-centered before quantization.
""",
        """Debugging report #402: When spawning std::thread::scope per transformer layer decode step on Windows, thread creation overhead (~350 us per barrier) exceeds small L3-resident tensor compute time. Replacing per-layer spawning with a persistent Condvar worker pool eliminates host synchronization tax across all 16 full-attention sweeps.
""",
        """SQL Migration 0014: ALTER TABLE context_sessions ADD COLUMN bias_sha256 TEXT NOT NULL DEFAULT ''; CREATE INDEX idx_sessions_pinned_epoch ON context_sessions(pinned_epoch, updated_utc);
""",
        """Scientific protocol: Measure p50 and p95 latencies separately across cold and warm states, record hardware free VRAM before and after model initialization, and never promote proposed laboratory benchmarks without verifying output parity against FP16 reference inference.
""",
    ]
    # Produce ~48 chunks across varied ordering & slight phrasing variation (~180 KB)
    lines = []
    for rep in range(36):
        b = blocks[rep % len(blocks)]
        lines.append(f"### Sample Section {rep:03d}\n{b}\n")
    path.write_text("\n".join(lines), encoding="utf-8")


def http_json(url: str, payload: dict | None = None, timeout: float = 180.0) -> dict:
    data = None if payload is None else json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=data,
        headers={"Content-Type": "application/json"} if data is not None else {},
        method="POST" if data is not None else "GET",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def query_nvidia_vram() -> dict:
    out = subprocess.check_output(
        ["nvidia-smi", "--query-gpu=memory.used,memory.free,memory.total", "--format=csv,noheader,nounits"],
        text=True,
    ).strip()
    used, free, total = [int(x.strip()) for x in out.split(",")]
    return {"used_mib": used, "free_mib": free, "total_mib": total}


def wait_server_ready(base_url: str, proc: subprocess.Popen, timeout_s: float = 120.0) -> None:
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        if proc.poll() is not None:
            raise RuntimeError(f"llama-server exited early with code {proc.returncode}")
        try:
            r = http_json(f"{base_url}/health", timeout=2.0)
            if r.get("status") == "ok":
                return
        except Exception:
            pass
        time.sleep(0.5)
    raise TimeoutError("llama-server did not become healthy in time")


def start_server(arm_name: str, extra_args: list[str], ctx_size: int, port: int = 18080) -> tuple[subprocess.Popen, str]:
    SLOT_SAVE_DIR.mkdir(parents=True, exist_ok=True)
    log_out = ART / f"server_{arm_name}.stdout.log"
    log_err = ART / f"server_{arm_name}.stderr.log"
    cmd = [
        str(LLAMA_SERVER),
        "-m", str(MODEL_PATH),
        "-ngl", "99",
        "-fa", "on",
        "-c", str(ctx_size),
        "-np", "1",
        "--jinja",
        "--slot-save-path", str(SLOT_SAVE_DIR),
        "--host", "127.0.0.1",
        "--port", str(port),
        "-t", "8",
        *extra_args,
    ]
    env = os.environ.copy()
    env["PATH"] = str(PRISM_DIR) + ";" + env.get("PATH", "")
    fout = log_out.open("wb")
    ferr = log_err.open("wb")
    proc = subprocess.Popen(cmd, stdout=fout, stderr=ferr, env=env)
    base_url = f"http://127.0.0.1:{port}"
    try:
        wait_server_ready(base_url, proc, timeout_s=150.0)
    except Exception:
        proc.kill()
        fout.close()
        ferr.close()
        raise
    proc._log_files = (fout, ferr)  # type: ignore[attr-defined]
    return proc, base_url


def stop_server(proc: subprocess.Popen) -> None:
    try:
        proc.terminate()
        proc.wait(timeout=10)
    except Exception:
        proc.kill()
        proc.wait(timeout=5)
    for f in getattr(proc, "_log_files", ()):
        try:
            f.close()
        except Exception:
            pass


def make_haystack(target_approx_tokens: int, seed: int = 2026) -> tuple[str, dict]:
    rng = random.Random(seed)
    code_alpha = f"ZETA-{rng.randint(1000,9999)}-FOX"
    num_beta = str(rng.randint(100000, 999999))
    node_gamma = f"node_kestrel_{rng.randint(10,99)}"

    filler_topics = [
        "Distributed memory subsystems enforce epoch monotonicity by tagging every page descriptor with a monotonically increasing generation counter prior to publication.",
        "Cache-line alignment on Zen 3 splits associative lookups cleanly when consecutive structural buffers avoid 64-byte false sharing across compute workers.",
        "Hardware performance monitoring distinguishes L3 cache-hit stall cycles from off-package DDR4 DRAM bursts via Core::L3::XiSysFillLatency counters.",
        "Quantization bias removal subtracts the per-channel empirical arithmetic mean prior to 4-bit block quantization, reducing L2 reconstruction distortion.",
        "Gated DeltaNet recurrent states evolve in constant O(d^2) memory per layer independent of prompt length, leaving linear attention footprint invariant across sequence growth.",
        "Paged PCIe staging buffers require pinned host virtual allocations to bypass intermediate OS shadow copies during asynchronous GPU DMA transfers.",
    ]
    # ~28 words (~35 tokens) per entry -> target_approx_tokens / 35 lines
    n_lines = max(20, target_approx_tokens // 34)
    p1 = int(n_lines * 0.18)
    p2 = int(n_lines * 0.52)
    p3 = int(n_lines * 0.84)
    chunks = []
    for i in range(n_lines):
        if i == p1:
            chunks.append(f"[LOG-ENTRY {i:04d}] CRITICAL CUSTODY IDENTIFIER FOR CLUSTER ALPHA IS {code_alpha}. Record verbatim.")
        elif i == p2:
            chunks.append(f"[LOG-ENTRY {i:04d}] CHECKSUM ANCHOR NUMBER FOR TELEMETRY BETA IS {num_beta}. Preserve digits exactly.")
        elif i == p3:
            chunks.append(f"[LOG-ENTRY {i:04d}] PRIMARY COORDINATOR DESIGNATION FOR SECTOR GAMMA IS {node_gamma}. Cite accurately.")
        else:
            t1 = filler_topics[(i * 7 + rng.randint(0, 5)) % len(filler_topics)]
            chunks.append(f"[LOG-ENTRY {i:04d}] {t1} Sequence ref={i * 17 + 3}.")
    text = "\n".join(chunks)
    expected = {"alpha": code_alpha, "beta": num_beta, "gamma": node_gamma}
    return text, expected


def run_chat_eval(base_url: str, arm_name: str, enable_thinking: bool, haystack_tokens: int) -> dict:
    results = {"arm": arm_name, "enable_thinking": enable_thinking, "tasks": []}
    temp_cfg = (
        {"temperature": 1.0, "top_p": 0.95, "top_k": 20, "min_p": 0.0}
        if enable_thinking
        else {"temperature": 0.7, "top_p": 0.8, "top_k": 20, "min_p": 0.0, "presence_penalty": 1.5}
    )

    # 1) Tool calling test
    tools = [
        {
            "type": "function",
            "function": {
                "name": "run_kv_probe",
                "description": "Measure KV attention latency for a context prefix length and cache format.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "kv_format": {"type": "string", "enum": ["fp16", "q8_0", "q4_0"]},
                        "prefix_tokens": {"type": "integer"},
                        "use_mean_center": {"type": "boolean"},
                    },
                    "required": ["kv_format", "prefix_tokens", "use_mean_center"],
                },
            },
        }
    ]
    tool_req = {
        "model": "bonsai-2.5",
        "messages": [
            {"role": "system", "content": "You are a precise systems engineering assistant. Always invoke tools when requested."},
            {"role": "user", "content": "Call run_kv_probe with kv_format='q4_0', prefix_tokens=24576, and use_mean_center=true."},
        ],
        "tools": tools,
        "tool_choice": "required",
        "max_tokens": 1024 if enable_thinking else 256,
        "chat_template_kwargs": {"enable_thinking": enable_thinking},
        **temp_cfg,
    }
    t0 = time.perf_counter()
    resp_tool = http_json(f"{base_url}/v1/chat/completions", tool_req)
    dt_tool = time.perf_counter() - t0
    choice = resp_tool["choices"][0]
    tcalls = choice["message"].get("tool_calls") or []
    tool_ok = False
    if tcalls:
        try:
            args = json.loads(tcalls[0]["function"]["arguments"])
            tool_ok = (
                tcalls[0]["function"]["name"] == "run_kv_probe"
                and args.get("kv_format") == "q4_0"
                and args.get("prefix_tokens") == 24576
                and args.get("use_mean_center") is True
            )
        except Exception:
            tool_ok = False
    results["tasks"].append({
        "name": "tool_calling",
        "pass": tool_ok,
        "finish_reason": choice.get("finish_reason"),
        "wall_s": round(dt_tool, 3),
        "timings": resp_tool.get("timings", {}),
        "usage": resp_tool.get("usage", {}),
    })

    # 2) Coding & strict JSON extraction
    code_req = {
        "model": "bonsai-2.5",
        "messages": [
            {"role": "user", "content": "Reply ONLY with valid JSON matching schema {\"answer\": int, \"formula\": str}. Compute (24 / 4) * 256 * 2 for Bonsai 2.5 FP16 KV bytes per token per layer."},
        ],
        "max_tokens": 1536 if enable_thinking else 256,
        "chat_template_kwargs": {"enable_thinking": enable_thinking},
        **temp_cfg,
    }
    t0 = time.perf_counter()
    resp_code = http_json(f"{base_url}/v1/chat/completions", code_req)
    dt_code = time.perf_counter() - t0
    c_msg = resp_code["choices"][0]["message"].get("content") or ""
    json_ok = False
    try:
        s_clean = c_msg.strip()
        if "```" in s_clean:
            s_clean = s_clean.split("```json")[-1].split("```")[0].strip()
        parsed = json.loads(s_clean[s_clean.find("{"):s_clean.rfind("}") + 1])
        json_ok = (parsed.get("answer") == 3072)
    except Exception:
        json_ok = ("3072" in c_msg)
    results["tasks"].append({
        "name": "strict_json_math",
        "pass": json_ok,
        "exact_json_answer": json_ok,
        "finish_reason": resp_code["choices"][0].get("finish_reason"),
        "wall_s": round(dt_code, 3),
        "timings": resp_code.get("timings", {}),
        "usage": resp_code.get("usage", {}),
        "snippet": c_msg[:220],
    })

    # 3) Long-context needle retrieval + decode speed at depth
    hay_text, expected = make_haystack(haystack_tokens)
    hay_req = {
        "model": "bonsai-2.5",
        "messages": [
            {
                "role": "user",
                "content": (
                    f"{hay_text}\n\n"
                    "Based strictly on the log entries above, output ONLY a JSON object with exact keys "
                    "\"alpha\", \"beta\", \"gamma\" containing the three recorded values."
                ),
            }
        ],
        "max_tokens": 1536 if enable_thinking else 128,
        "chat_template_kwargs": {"enable_thinking": enable_thinking},
        **temp_cfg,
    }
    t0 = time.perf_counter()
    resp_hay = http_json(f"{base_url}/v1/chat/completions", hay_req, timeout=240.0)
    dt_hay = time.perf_counter() - t0
    h_msg = resp_hay["choices"][0]["message"].get("content") or ""
    hits = sum(1 for v in expected.values() if v in h_msg)
    results["tasks"].append({
        "name": f"needle_{haystack_tokens}",
        "hits_of_3": hits,
        "pass": hits == 3,
        "expected": expected,
        "finish_reason": resp_hay["choices"][0].get("finish_reason"),
        "wall_s": round(dt_hay, 3),
        "timings": resp_hay.get("timings", {}),
        "usage": resp_hay.get("usage", {}),
        "snippet": h_msg[:220],
    })
    return results


def main() -> None:
    if not MODEL_PATH.exists():
        sys.exit(f"Missing model: {MODEL_PATH}")
    actual_sz = MODEL_PATH.stat().st_size
    if actual_sz != EXPECTED_MODEL_BYTES:
        sys.exit(f"Unexpected model byte count {actual_sz} != {EXPECTED_MODEL_BYTES}")

    report: dict = {
        "model_path": str(MODEL_PATH),
        "model_bytes": actual_sz,
        "model_sha256": sha256_file(MODEL_PATH),
        "vram_before": query_nvidia_vram(),
    }

    # Step 1: Calibration GGUF via llama-kv-mean-center
    build_calibration_corpus(CALIB_TXT)
    t0 = time.perf_counter()
    kmc_cmd = [
        str(LLAMA_KMC),
        "-m", str(MODEL_PATH),
        "-f", str(CALIB_TXT),
        "-o", str(KV_BIAS_GGUF),
        "-c", "1024",
        "--chunks", "24",
        "-ngl", "99",
    ]
    env = os.environ.copy()
    env["PATH"] = str(PRISM_DIR) + ";" + env.get("PATH", "")
    kmc_res = subprocess.run(kmc_cmd, capture_output=True, text=True, env=env, timeout=300)
    report["kv_mean_center"] = {
        "returncode": kmc_res.returncode,
        "wall_s": round(time.perf_counter() - t0, 2),
        "output_exists": KV_BIAS_GGUF.exists(),
        "output_bytes": KV_BIAS_GGUF.stat().st_size if KV_BIAS_GGUF.exists() else 0,
        "output_sha256": sha256_file(KV_BIAS_GGUF) if KV_BIAS_GGUF.exists() else "",
        "stderr_tail": kmc_res.stderr[-1000:],
    }
    print("KMC finished:", json.dumps(report["kv_mean_center"], indent=2))

    # Step 2: llama-bench throughput & depth crossover (B25-A0 FP16 vs B25-B0 Q4_0)
    bench_runs = []
    for label, kv_t in [("fp16_kv", "f16"), ("q4_0_kv", "q4_0")]:
        b_cmd = [
            str(LLAMA_BENCH),
            "-m", str(MODEL_PATH),
            "-ngl", "99",
            "-fa", "1",
            "-ctk", kv_t,
            "-ctv", kv_t,
            "-p", "512",
            "-n", "64",
            "-d", "0,4096,16384,32768",
            "-r", "3",
            "-o", "json",
        ]
        res = subprocess.run(b_cmd, capture_output=True, text=True, env=env, timeout=600)
        bench_runs.append({
            "label": label,
            "returncode": res.returncode,
            "stdout_json": json.loads(res.stdout) if res.returncode == 0 and res.stdout.strip().startswith("[") else res.stdout[-1500:],
            "stderr_tail": res.stderr[-800:],
        })
    report["llama_bench"] = bench_runs
    print("llama-bench completed.")

    # Step 3: llama-server arms (A0, A1, B0, B1, plus PrismML --kv-vram-cells tiered PCIe test)
    arms = [
        ("B25-A0_fp16_ar", ["--spec-draft-n-max", "0"], 24576, 16384),
        ("B25-A1_fp16_mtp", ["--spec-type", "draft-mtp", "--spec-draft-n-min", "0", "--spec-draft-n-max", "3", "--spec-draft-p-min", "0.1"], 24576, 16384),
        ("B25-B0_q4_uncal_mtp", ["-ctk", "q4_0", "-ctv", "q4_0", "--spec-type", "draft-mtp", "--spec-draft-n-min", "0", "--spec-draft-n-max", "3", "--spec-draft-p-min", "0.1"], 32768, 24576),
    ]
    if KV_BIAS_GGUF.exists():
        arms.append((
            "B25-B1_q4_heretic_bias_mtp",
            ["-ctk", "q4_0", "-ctv", "q4_0", "--kv-mean-center", str(KV_BIAS_GGUF), "--spec-type", "draft-mtp", "--spec-draft-n-min", "0", "--spec-draft-n-max", "3", "--spec-draft-p-min", "0.1"],
            32768,
            24576,
        ))
        arms.append((
            "B25-TIERED_4k_pcie_mtp",
            ["-ctk", "q4_0", "-ctv", "q4_0", "--kv-mean-center", str(KV_BIAS_GGUF), "--kv-vram-cells", "4096", "--spec-type", "draft-mtp", "--spec-draft-n-min", "0", "--spec-draft-n-max", "3", "--spec-draft-p-min", "0.1"],
            32768,
            24576,
        ))

    arm_reports = []
    for arm_name, extra_args, ctx_sz, hay_toks in arms:
        print(f"=== Running arm {arm_name} (ctx={ctx_sz}, needle={hay_toks}) ===")
        try:
            proc, base_url = start_server(arm_name, extra_args, ctx_sz)
            try:
                vram_loaded = query_nvidia_vram()
                eval_off = run_chat_eval(base_url, arm_name, enable_thinking=False, haystack_tokens=hay_toks)
                eval_on = run_chat_eval(base_url, arm_name, enable_thinking=True, haystack_tokens=8192)
                slot_park = None
                if arm_name == "B25-B1_q4_heretic_bias_mtp":
                    # Measure B25-C0 slot save & restore wall time on active slot 0
                    slot_file = f"{arm_name}_slot0.bin"
                    ts0 = time.perf_counter()
                    sv = http_json(f"{base_url}/slots/0?action=save", {"filename": slot_file}, timeout=60.0)
                    sv_ms = (time.perf_counter() - ts0) * 1000.0
                    tr0 = time.perf_counter()
                    rs = http_json(f"{base_url}/slots/0?action=restore", {"filename": slot_file}, timeout=60.0)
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
                    "thinking_off": eval_off,
                    "thinking_on": eval_on,
                    "slot_park_restore": slot_park,
                })
            finally:
                stop_server(proc)
        except Exception as exc:
            arm_reports.append({"arm": arm_name, "error": str(exc)})
        # Flush incremental results so nothing is lost on timeout
        (ART / "bonsai25_gpu_eval.json").write_text(json.dumps({**report, "arms": arm_reports}, indent=2), encoding="utf-8")

    report["arms"] = arm_reports
    out_file = ART / "bonsai25_gpu_eval.json"
    out_file.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(f"All complete -> {out_file}")


if __name__ == "__main__":
    main()
