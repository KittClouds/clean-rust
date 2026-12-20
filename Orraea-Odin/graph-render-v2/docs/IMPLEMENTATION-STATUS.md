# Graph Render V2 implementation status

Date: 2026-12-17  
Campaign: `graph-render-v2:a002`, updated by Pass 3 (`a003-pass3`)  
Compiler: Odin `dev-2026-12`  
Machine: Windows, NVIDIA RTX 3080 12 GiB  
Outputs: `C:\orraea-odin-target\graph-render-v2`  
Archive reused without regeneration: `C:\orraenix-data\graph-v2-lab\synth-100m.phxg2`

This is a partial engineering result. The persistent renderer, LRU stream path, depth states, both backend paths, and HWND surface seam execute. Several measurement and structure gates remain open; this is not a completed a002 qualification.

## Pass 3 (a003) update

Full detail is in `docs/ENGINEERING-CLOSEOUT-A003-2026-12-17.md`. The a002 version of this file is preserved in `C:\orraea-odin-target\graph-render-v2\a002-source-snapshot` (SHA-256 `5e90636d…`).

- **Superseded a002 figures.** a002 frame-to-fence and readback times were quantised by `Sleep(1)` polling, about 15.6 ms per tick. That is why DX12 showed about 31 ms. Waits now block on `DevicePoll`. Per-frame GPU timestamps give Pose C p50 of 6.08 ms (Vulkan) and 5.79 ms (DX12), and Pose A p50 of 4.66 ms and 4.84 ms. Treat the a002 frame-to-fence table below as superseded.
- **Validation errors.** Counted by callback on every device, with a positive control (1/1). The count is 0 on both backends.
- **Process VRAM.** Measured through DXGI at 256 MiB allocator-block granularity. Peak is 713 MiB (Vulkan) and 686 MiB (DX12).
- **Per-pose persistent readback.** Runs on every pose. Macro-only Pose A is bit-stable and matches the one-shot digests. Micro poses are not bit-stable from frame to frame, because the frozen cull shader appends micro bricks atomically and the order varies. The set is identical, and the blending is order dependent.
- **Node-sphere picker.** A SIMD prefilter with exact scalar re-test, plus an optional read-only node-section mapping. Parity is 500/500, with 0 missed prefilter accepts over 6.1M audited lanes. p99 is 0.139 ms (Vulkan) and 0.144 ms (DX12) under the a002 first-touch protocol, and 0.072 ms on both once bricks are resident. The 0.10 ms target is therefore met only in the resident case.
- **Tests and hygiene.** Tests pass 11/11. The WGSL is unchanged. The `rust/`/`systems/` status digest is unchanged across the run, and its 4 pre-existing untracked entries are all under `systems/`.

## Verified

- The existing 2,413,562,752-byte archive was reused. SHA-256: `720d757f66f6d82825a3fd73e929bb6a3306e663c4325cabb13c4ad114f8b4cc`.
- Both local WGSL files remain byte-identical to the frozen Rust V2.1 copies: cull `c02e342796b63833d2b76ceecc107d45b0fef4e0c58549b1f4a2ba7dc91001f7`; render `684514d7e4d7d37130e7c325eb44554a84428e680f9bacea5214b65dc012652b`.
- PHXG2 positional Windows `OVERLAPPED` reads are used. a003 adds an optional read-only mapping of the node section for the fast picker only. The PHXG2 validator passed on the live archive and the 100M archive. Each run compared 500 brick-AABB rays and 500 node-sphere rays against linear scans with exact hit, ID, position, radius, and distance agreement.
- The Odin test suite passed 10/10 under `-o:speed -microarch:native -vet -vet-packages:graph_render_v2 -define:WGPU_SHARED=true`; bounds checks were left on. The warmed CPU stream-selection test measured zero allocator activity over ten calls. The persistent frame harness also counted zero Odin allocator allocations, resizes, and bytes across warmup and 120 measured frames for each pose/backend in `engine_prepare_frame` and `engine_render_in_pass`. This excludes WGPU/native driver allocations.
- Compact, Standard, and Ultra pool capacities are 512, 1,024, and 2,048 bricks. Standard measured buffer sizes are 67,108,864 node bytes and 33,554,432 edge bytes; each individual WGPU buffer is below 256 MiB. Persistent tier replacement was exercised through Compact → Standard → Ultra → Compact → Standard.
- One-shot Vulkan and DX12 renders of poses A/B/C produced matching indirect counters. Their pixel readbacks were nonblank on both backends:

| Pose | Macro | Culled | Micro bricks | Micro nodes and edges | Vulkan pixels | DX12 pixels |
|---|---:|---:|---:|---:|---:|---:|
| A | 24,415 | 0 | 0 | 0 | 909,999 | 909,258 |
| B | 24,415 | 0 | 256 | 1,048,576 each | 891,820 | 891,103 |
| C | 382 | 24,033 | 256 | 1,048,576 each | 1,587,270 | 1,582,901 |

- Persistent measurements used 1920×1080 render targets, queue completion per frame, and the Standard pool. Each pose ran 120 measured frames. Values below are p50/p95/p99 milliseconds for CPU prepare, then full frame-to-fence:

| Backend | Pose | Prepare ms | Frame-to-fence ms |
|---|---|---:|---:|
| Vulkan | A | 0.270 / 0.320 / 0.375 | 8.073 / 9.621 / 10.057 |
| Vulkan | B | 0.385 / 0.425 / 0.565 | 9.978 / 11.036 / 11.226 |
| Vulkan | C | 0.164 / 0.269 / 0.385 | 9.655 / 11.248 / 11.997 |
| DX12 | A | 0.331 / 0.407 / 0.465 | 31.198 / 32.135 / 32.364 |
| DX12 | B | 0.452 / 0.584 / 0.694 | 31.200 / 32.194 / 45.966 |
| DX12 | C | 0.230 / 0.364 / 0.482 | 31.104 / 32.147 / 32.325 |

- Pose D swept 16 clusters for 120 frames at each upload limit, then streamed the final cluster to zero pending work. At limit 8, Vulkan/DX12 uploaded 1,216 bricks, evicted 192, converged, and measured frame p50/p95/p99 of 4.635/6.551/7.079 ms and 31.160/32.072/32.369 ms. At limit 16, each uploaded 2,176, evicted 1,152 and converged; frame p50/p95/p99 was 6.040/8.022/8.805 ms and 31.275/46.264/47.166 ms. NVMe/queue-write ms were 37.112/15.690 and 52.646/50.799 at limit 8; 66.850/26.498 and 93.108/85.212 at limit 16 (Vulkan then DX12). Full-sweep Windows peak working sets were 289,497,088 bytes (Vulkan) and 398,704,640 bytes (DX12).
- The explicit Depth32Float test passed on Vulkan and DX12: the nearer red SDF node won the center pixel (RGB red 206, blue 1) over a farther blue node.
- A hidden Win32 HWND surface ran ten acquire/render/submit/present frames on each backend, resized from 640×360 to 800×450, and destroyed cleanly.

## Remaining gates and limits

- The frame counter measures Odin `context.allocator` calls inside `engine_prepare_frame` and `engine_render_in_pass`; it observed zero allocations, resizes, and allocated bytes for warmup and measured frames. It cannot see WGPU/native-driver allocations.
- (a003: closed through DXGI, at block granularity.) WGPU does not expose per-process resident VRAM here. The receipts give exact application buffer sizes and full-sweep Windows process working-set peaks, but actual GPU residency remains unmeasured.
- (a003: closed, and micro poses turned out not to be bit-stable.) Persistent pixel readback is not run per pose. Nonblank pixels are confirmed by paired one-shot A/B/C renders; those timings include full-frame readback and are not frame-time measurements.
- (a003: both closed.) GPU timestamp queries and explicit validation-error callback counts are not wired. No validation errors appeared in the smoke output.
- (a003: improved to a p99 of 0.139/0.144 ms with first touch, and 0.072 ms once resident.) archive_open builds a fixed 128-cluster, 5,124-byte picker for the 100M archive. It uses regular flag/stride groups where present and contiguous-range fallback otherwise; clusters and candidate bricks are evaluated near-first. The current 500-ray bank is split evenly between Pose B and C camera origins, aimed at targets in the nearest metadata-flag cluster, with sky controls and paired call order. Exact linear parity passed. Node-sphere BVH p50/p99 was 0.0954/0.2432 ms (Vulkan) and 0.0959/0.1735 ms (DX12), missing the 0.10 ms p99 target on both backends. Brick-AABB BVH p99 was 0.0108 ms and 0.0058 ms.
- Pose D convergence is measured, but the sweep does not establish a broad workload distribution or interactive-shell performance.
- `git diff --name-only -- rust systems` is empty and this work did not edit those trees. `git status --short -- rust systems` still lists pre-existing untracked files, so the requested empty-status hygiene gate cannot be claimed.
- The WGPU device-wide memory reading after the runs was 4,422 MiB of 12,288 MiB total; this is global, not attributable to this process, and is not used as an engine VRAM result.

## Run receipts

- a003: `RAY-PICKER-A003-<backend>-<archive>.json`, `RENDER-V2-100M-RECEIPT-A003-PERSISTENT-<backend>.json`, `RENDER-V2-A003-VALIDATION-ERRORS-<backend>.json`, `A003-*.log`, `A003-ARTIFACT-SHA256SUMS.txt`, `A003-SOURCE-SHA256SUMS.txt`

- `RENDER-V2-100M-RECEIPT-A002-PERSISTENT-vulkan.json`
- `RENDER-V2-100M-RECEIPT-A002-PERSISTENT-dx12.json`
- `RENDER-V2-100M-RECEIPT-A002-SWEEP-vulkan.json`
- `RENDER-V2-100M-RECEIPT-A002-SWEEP-dx12.json`
- `RAY-PICKER-A002-<backend>-<archive>.json`
- Per-backend one-shot A/B/C receipts and RGBA readbacks are also under `C:\orraea-odin-target\graph-render-v2`.

`build.ps1` reproduces the tests and builds the benchmark and generator. Run `graph-render-v2-smoke.exe --backend vulkan|dx12` for one-shot pixel checks, or `graph-render-v2-smoke.exe --persistent --backend vulkan|dx12` for surface/depth smoke plus persistent A/B/C/D sweeps. The original A001 closeout is retained unchanged in `docs/ENGINEERING-CLOSEOUT-2026-12-17.md`.
