import json
import pathlib
import subprocess
import time
import torch

def measure_h2d_d2h(num_bytes: int, iters: int = 200, warmup: int = 30) -> dict:
    host_buf = torch.empty(num_bytes, dtype=torch.uint8, pin_memory=True)
    dev_buf = torch.empty(num_bytes, dtype=torch.uint8, device="cuda")

    for _ in range(warmup):
        dev_buf.copy_(host_buf, non_blocking=False)
        host_buf.copy_(dev_buf, non_blocking=False)
    torch.cuda.synchronize()

    h2d_us = []
    d2h_us = []
    for _ in range(iters):
        t0 = time.perf_counter_ns()
        dev_buf.copy_(host_buf, non_blocking=False)
        torch.cuda.synchronize()
        t1 = time.perf_counter_ns()
        h2d_us.append((t1 - t0) / 1000.0)

        t2 = time.perf_counter_ns()
        host_buf.copy_(dev_buf, non_blocking=False)
        torch.cuda.synchronize()
        t3 = time.perf_counter_ns()
        d2h_us.append((t3 - t2) / 1000.0)

    h2d_us.sort()
    d2h_us.sort()
    p50_h2d = h2d_us[len(h2d_us) // 2]
    p50_d2h = d2h_us[len(d2h_us) // 2]
    return {
        "bytes": num_bytes,
        "h2d_p50_us": p50_h2d,
        "h2d_p95_us": h2d_us[int(len(h2d_us) * 0.95)],
        "h2d_gb_s": (num_bytes / (p50_h2d * 1e-6)) / 1e9 if p50_h2d > 0 else 0.0,
        "d2h_p50_us": p50_d2h,
        "d2h_p95_us": d2h_us[int(len(d2h_us) * 0.95)],
        "d2h_gb_s": (num_bytes / (p50_d2h * 1e-6)) / 1e9 if p50_d2h > 0 else 0.0,
    }

def main():
    out = {
        "torch_version": torch.__version__,
        "cuda_available": torch.cuda.is_available(),
        "device_name": torch.cuda.get_device_name(0),
    }
    free_b, total_b = torch.cuda.mem_get_info(0)
    out["vram_free_bytes"] = int(free_b)
    out["vram_total_bytes"] = int(total_b)

    # Probe exact Bonsai 2.5 transfer payloads:
    # - 1 layer K=0 (1 Q tok): 24 heads * (256+1) * 4B = 24,672 B (~24 KiB)
    # - 1 layer K=3 (4 Q tok): 4 * 24 * 257 * 4B = 98,688 B (~96 KiB)
    # - 16 layers Q only: 16 * 24,576 = 393,216 B (~384 KiB)
    # - Q4_0 1K tok 16 layers KV park: 18,432 * 1024 = 18,874,368 B (18 MiB)
    # - Q4_0 16K tok 16 layers KV park: 18,432 * 16384 = 301,989,888 B (288 MiB)
    sizes = [12_288, 24_672, 98_688, 393_216, 16 * 1024 * 1024, 288 * 1024 * 1024]
    out["pcie_transfers"] = [
        measure_h2d_d2h(sz, iters=(40 if sz >= 16_000_000 else 300), warmup=10)
        for sz in sizes
    ]

    smi = subprocess.check_output(
        ["nvidia-smi", "--query-gpu=name,memory.total,memory.free,memory.used,pcie.link.gen.current,pcie.link.width.current,driver_version", "--format=csv,noheader"],
        text=True,
    ).strip()
    out["nvidia_smi_summary"] = smi

    procs = subprocess.check_output(
        ["nvidia-smi", "--query-compute-apps=pid,process_name,used_memory", "--format=csv,noheader"],
        text=True,
    ).strip()
    out["gpu_compute_apps"] = procs

    art_dir = pathlib.Path(r"C:\code land\clean-rust\experiments\bonsai-25-context-lab\artifacts")
    art_dir.mkdir(parents=True, exist_ok=True)
    out_path = art_dir / "hw_observatory.json"
    out_path.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"Wrote {out_path}")
    print(json.dumps(out, indent=2))

if __name__ == "__main__":
    main()
