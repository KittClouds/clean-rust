# Graph Render V2 — Odin clean-room engine

This package implements the PHXG2 archive reader/writer, a persistent WGPU brick engine, a bounded streaming residency pool, and headless/live-surface validation. PHXG2 uses Windows positional `OVERLAPPED` reads; the engine does not use `mmap`. Local WGSL shaders are byte-identical to the frozen Rust V2.1 shaders. `rust/` and `systems/` are reference-only and were not edited by this work.

## Build

Requires Odin `dev-2026-12` and the bundled `wgpu-native` Windows DLL. Outputs go to `C:\orraea-odin-target\graph-render-v2`; the existing 100M archive is reused from `C:\orraenix-data\graph-v2-lab\synth-100m.phxg2`.

```powershell
cd 'C:\code land\clean-rust\Orraea-Odin\graph-render-v2'
.\build.ps1
```

The test and build commands use `-o:speed -microarch:native -vet -vet-packages:graph_render_v2 -define:WGPU_SHARED=true`. Bounds checks remain enabled. The latest build passed 10/10 Odin tests.

## Validation

```powershell
C:\orraea-odin-target\graph-render-v2\graph-render-v2-smoke.exe --backend vulkan
C:\orraea-odin-target\graph-render-v2\graph-render-v2-smoke.exe --backend dx12
C:\orraea-odin-target\graph-render-v2\graph-render-v2-smoke.exe --persistent --backend vulkan
C:\orraea-odin-target\graph-render-v2\graph-render-v2-smoke.exe --persistent --backend dx12
```

The first two commands validate the live and 100M archives, run 500 brick-AABB and 500 node-sphere picker comparisons against linear scans, and render/read back poses A/B/C. They also write paired ray-picker timing receipts. The picker index is built by archive_open and uses 5,124 bytes for 128 clusters on the 100M archive. The current 500-ray bank is split evenly between Pose B and C camera origins, aimed at targets in the nearest metadata-flag cluster, with sky controls and paired call order. Exact linear parity passed. Node-sphere BVH p50/p99 was 0.0954/0.2432 ms (Vulkan) and 0.0959/0.1735 ms (DX12), so both miss the 0.10 ms p99 target. Brick-AABB BVH p99 was 0.0108 ms and 0.0058 ms.

The persistent command adds the ten-frame HWND acquire/present/resize smoke, Depth32Float occlusion proof, 120-frame A/B/C measurements, and 16-cluster LRU fly-through runs at upload limits 8 and 16. Odin allocator instrumentation observed zero allocations, resizes, or bytes in `engine_prepare_frame` and `engine_render_in_pass` for each measured frame. It does not observe allocations inside WGPU or the native driver. Persistent JSON receipts are written under `C:\orraea-odin-target\graph-render-v2`.

Latest 120-frame full frame-to-fence p50/p95/p99 (ms):

| Backend | Pose A | Pose B | Pose C |
|---|---:|---:|---:|
| Vulkan | 8.073 / 9.621 / 10.057 | 9.978 / 11.036 / 11.226 | 9.655 / 11.248 / 11.997 |
| DX12 | 31.198 / 32.135 / 32.364 | 31.200 / 32.194 / 45.966 | 31.104 / 32.147 / 32.325 |

Both backends rendered 24,415 macro instances in A/B, then 256 micro-bricks with 1,048,576 node and edge instances in B/C. In D, both upload limits converged to zero pending after stopping; 8 uploaded 1,216 and evicted 192, while 16 uploaded 2,176 and evicted 1,152.

## Current limits

The a002 work remains partial. Actual per-process WGPU VRAM residency, persistent per-pose pixel readback, GPU timestamp queries, and an explicit validation-error count are not available. The current 500-ray parity/timing bank is split between Pose B/C camera origins. Its BVH p99 remains above the 0.10 ms target on both backends. See [`docs/IMPLEMENTATION-STATUS.md`](docs/IMPLEMENTATION-STATUS.md) and [`docs/ENGINEERING-CLOSEOUT-A002-2026-12-17.md`](docs/ENGINEERING-CLOSEOUT-A002-2026-12-17.md) for receipts and remaining limits.
