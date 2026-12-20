# Graph Render V2 — Pass 3 (a003) engineering closeout

Date: 2026-12-17
Campaign: `graph-render-v2`, attempt `a003-pass3`
Authority: owner GO in chat ("handle pass 3 and tighten up those last gates"). No written Pass 3 contract was found in the repository or the Library, so Pass 3 is scoped to the gates a002 left open.
Status: **proposed evidence, PARTIAL**. Five of the six open a002 gates are now measured. The node-sphere picker p99 target is met only once the touched bricks are resident. Review: AI only (Claude); no human or independent review.
Machine: Windows 11, NVIDIA GeForce RTX 3080 12 GiB. Compiler: Odin `dev-2026-12`. Flags: `-o:speed -microarch:native -vet -vet-packages:graph_render_v2 -define:WGPU_SHARED=true`, bounds checks on.
Outputs: `C:\orraea-odin-target\graph-render-v2`. Archive: `C:\orraenix-data\graph-v2-lab\synth-100m.phxg2` (reused, SHA-256 `720d757f…`).

## Gate outcomes

| a002 open gate | a003 result | Status |
|---|---|---|
| Node-sphere BVH p99 ≤ 0.10 ms (100M archive) | a002 paired protocol (first touch per ray): **0.1386 ms** Vulkan, **0.1436 ms** DX12 (a002: 0.2432 / 0.1735). Same 500 rays, bricks resident: **0.0718 / 0.0715 ms**. Parity 500/500 exact. | **Met only with bricks resident**; the cold first-touch p99 still misses |
| GPU timestamp queries | `TimestampQuery` enabled on both backends; per-frame cull begin to render end; 120/120 frames ordered on every pose; period 1 ns | **Closed** |
| Explicit validation-error count | Uncaptured-error and device-lost callbacks on every device. Positive control: 1 deliberate error counted 1. Surface smoke, depth probe and persistent run: **0 errors** on both backends | **Closed** |
| Per-process GPU memory | DXGI `IAdapter3::QueryVideoMemoryInfo`, current-process local usage. It moves with pool tiers on both backends; granularity is 256 MiB allocator blocks | **Closed, block granularity** |
| Persistent per-pose pixel readback | Each pose's color target is read back and BLAKE3-hashed after its 120 measured frames, then once more after one extra frame | **Closed: readback runs.** New finding below |
| `rust/`, `systems/` empty-status hygiene | The status digest is identical before and after the build and all runs (`6e26c510…`). The 4 untracked entries are pre-existing, all under `systems/`, none under `rust/` | **Unchanged by this work.** "Empty" still cannot be claimed |

## What changed (source)

All under `Orraea-Odin/graph-render-v2`. The WGSL files are unchanged: cull `c02e3427…`, render `684514d7…`. `rust/` and `systems/` were not touched. The a002 tree is preserved at `C:\orraea-odin-target\graph-render-v2\a002-source-snapshot`, and its file list is hashed in `A002-SOURCE-SNAPSHOT-SHA256SUMS.txt` (`5d1c9428…`).

- **`src/bvh_picker.odin`.** Adds the Pass 3 node test, `ray_test_brick_nodes_simd`:
  - It loads 8 nodes as one 128-byte vector and shuffles out `qx`, `qy`, `qz` and `qrad`.
  - It evaluates the scalar discriminant with the same operation sequence as the scalar path, padded by an 8-ulp band.
  - It re-tests only the accepted lanes with the unchanged scalar routine, `ray_test_one_node`. Every hit, distance and tie-break therefore still comes from the scalar code.
  - `ray_prefilter_audit_brick` checks mask inclusion and bitwise discriminant equality.
  - The linear reference path is unchanged.
- **`src/phxg2_io.odin`.** Adds optional `archive_map_nodes` and `archive_unmap_nodes`, a read-only file mapping of the node section. Only the fast picker uses it, and it falls back to the a002 `OVERLAPPED` reads. a002 said "no mmap is used"; that is no longer true for the picker.
- **`src/gpu_telemetry.odin` (new).**
  - Instrumented device request: error and device-lost counters, with `TimestampQuery` when the adapter supports it.
  - `gpu_wait_queue`: `DevicePoll(wait=true)`.
  - Timestamp frame timer, the DXGI VRAM probe and RGBA8 readback with hashing.
- **`src/wgpu_engine.odin`.** `gpu_wait_process_events` now yields with `SwitchToThread` instead of `Sleep(1)`. Odin's `time.sleep` on Windows is `Sleep(ms)` at the default ~15.6 ms tick, so every a002 wait was quantised.
- **`src/brick_engine.odin`.**
  - Adds an optional `compute_timestamp_writes` on the cull pass.
  - The micro list buffer gains `CopySrc` usage, for the order diagnostic below.
  - The frame path still allocates nothing.
- **`bench/main.odin`.** The picker receipt is now `RAY-PICKER-A003-*`. It records the mapping, per-ray brick and prefilter counts, the prefilter audit, and a resident second pass.
- **`bench/persistent.odin`.** Rewritten around the instrumented session:
  - The error-counter positive control.
  - The VRAM probe across tier changes.
  - Timestamped measured frames.
  - Per-pose readback twice, with pixel and micro-list comparisons.
  - Single a003 receipts.
- **`src/graph_render_v2_test.odin`.** New test, `test_pass3_simd_picker_matches_scalar_reference`. It runs 480 rays, including grazing rays at r and r·(1+5e-7), normalised and unnormalised directions, and both the read and mapped paths, and checks exact parity and 0 missed accepts. The suite passes **11/11** with 0 leaks.

## Picker detail (100M archive, 500-ray a002 bank, both backends)

- Linear node-sphere reference: p50/p99 0.211/0.624 ms (Vulkan), 0.242/0.726 ms (DX12).
- BVH, a002 protocol: p50/p99 0.0543/0.1386 ms and 0.0556/0.1436 ms. The maxima are 0.176 and 0.304 ms.
- BVH, resident pass: p50/p99 0.0419/0.0718 ms and 0.0390/0.0715 ms.
- Per ray: 2.85 bricks tested and 669 lanes re-tested exactly.
- Prefilter audit: 6,144,000 lanes, 161,463 scalar accepts, **0 missed** and **0 bitwise discriminant mismatches**.
- Brick-AABB BVH p99: 0.0070 / 0.0063 ms.
- Per-brick cost (probe): 4,096-node test from 15–18 µs scalar to 5–6 µs SIMD. The read copy was about 7 µs and is now zero copy through the mapping.
- What remains is first-touch cost. Each a002 ray targets a different brick, so the 3–4 bricks it tests are touched for the first time inside the timed call. That costs about the same whether through `ReadFile` (cold p99 0.133 ms) or the mapping (0.140 ms). `PrefetchVirtualMemory` over the node section took 578 ms and did not change the working set (6 MiB) or the cold p99 (0.165 ms). A cold-cache p99 below 0.10 ms needs fewer bricks per ray, for example a spatially coherent sub-cluster index. The current one is bound by the ≤ 8 KiB BVH assertion; it is not attempted here.

## Persistent results (1920×1080, Standard pool, 120 measured frames per pose)

p50/p99 in ms. "CPU" is submit to fence with a blocking `DevicePoll`. "GPU" is the timestamp span from cull begin to render end.

| Pose | Vulkan CPU | Vulkan GPU | DX12 CPU | DX12 GPU | Pixels stable on repeat |
|---|---:|---:|---:|---:|---|
| A (macro only) | 5.166 / 5.516 | 4.659 / 5.013 | 5.655 / 6.092 | 4.841 / 5.274 | yes (0 px differ) |
| B | 6.673 / 7.128 | 6.066 / 6.433 | 7.237 / 7.813 | 6.230 / 7.013 | no (7,031 / 7,916 px) |
| C | 6.534 / 7.659 | 6.075 / 7.063 | 6.495 / 7.260 | 5.794 / 6.518 | no (400,057 / 516,661 px) |
| D, 8 uploads | 2.115 / 2.841 | 1.375 / 2.012 | 2.420 / 3.157 | 1.202 / 1.965 | no |
| D, 16 uploads | 3.384 / 4.821 | 2.260 / 3.351 | 3.981 / 5.871 | 1.998 / 3.345 | no |

- **The a002 DX12 ~31 ms frame-to-fence figure was a measurement artefact,** two 15.6 ms `Sleep(1)` ticks. With a blocking fence wait, DX12 is within about 10% of Vulkan, and the GPU timestamps agree.
- The GPU cull pass takes 0.006–0.008 ms; the render pass takes the rest.
- Odin allocator activity in `engine_prepare_frame` and `engine_render_in_pass` stayed at 0 allocations, 0 resizes and 0 bytes on every pose and backend.
- The persistent Pose A digest equals the a002 one-shot headless digest on both backends: Vulkan `e337519d…`, DX12 `10d8da19…`.
- VRAM (process local):
  - Vulkan: device only 201 MiB, Standard 457, Ultra 713 (peak), back to Compact 457.
  - DX12: 174, 430, 686 (peak), 430.
  - The steps are 256 MiB allocator blocks. Freed tier buffers do not return a block. The probe proves attribution and the order of magnitude; it does not give per-buffer residency.
- Peak working set: 293.7 MB (Vulkan) and 400.9 MB (DX12).

### New finding: micro poses do not repeat bit for bit

On every micro pose, on both backends, two consecutive frames of an unchanged pose have **the same micro (brick, slot) set in a different order**. The pixels differ by up to a channel delta of 142–185.

The cause is in the frozen cull shader. It appends micro bricks with `atomicAdd`, so instance order follows GPU scheduling. The micro node pipeline uses alpha-over blending with depth write, and the edge pipelines blend without depth write. Both are draw-order dependent.

This is not a streaming or residency fault: the counters and sets match, and macro-only Pose A is bit-stable. Making it deterministic needs a change outside the frozen WGSL, such as a stable ordering pass over `micro_list` or an order-independent blend. That is not done here.

## Evidence (client-computed SHA-256)

- `RAY-PICKER-A003-vulkan-synth-100m.json` `4eb725a46522fec2ddc0d69829142590b74dbe70ed9018d34de82a65b6f6097f`
- `RAY-PICKER-A003-dx12-synth-100m.json` `7cd54c98e5aaf49a61445705b8509adbc0368a3cc5ae878a05f1e3568fbb9e81`
- `RAY-PICKER-A003-vulkan-orraenix-live.json` `ccb513d0919be1293ee23afc1917124bc86c759b67378bb47ca2864ea04ed8a8`
- `RAY-PICKER-A003-dx12-orraenix-live.json` `891c91d3a8c58c5377aa751eedce911e611fd164a077da5826ad90a9a537a05d`
- `RENDER-V2-100M-RECEIPT-A003-PERSISTENT-vulkan.json` `df92474efd47bea8edfd9696133633fb1a13ccdddd14850a582daecdc082f31f`
- `RENDER-V2-100M-RECEIPT-A003-PERSISTENT-dx12.json` `ee845218f9281941c7ee50edaa582a9f62bf689900d068c4aa8a13899498cdd9`
- `RENDER-V2-A003-VALIDATION-ERRORS-vulkan.json` `32b1713241f157492b7fc60dcb36b16ca2b05e9dc5880d91867a45d172a4b90c`
- `RENDER-V2-A003-VALIDATION-ERRORS-dx12.json` `e118f26235eec7d51e745235836d536344b5aaec9b5a5b066c62cc4d00a4fbd4`
- Logs: `A003-HEADLESS-{vulkan,dx12}.log`, `A003-PERSISTENT-{vulkan,dx12}.log`
- Hash lists: `A003-ARTIFACT-SHA256SUMS.txt`, `A003-SOURCE-SHA256SUMS.txt`
- Key sources:
  - `src/bvh_picker.odin` `2f4486aa…`
  - `src/gpu_telemetry.odin` `d4bfd6ec…`
  - `src/phxg2_io.odin` `d20f8f9e…`
  - `src/wgpu_engine.odin` `3bf102a5…`
  - `src/brick_engine.odin` `72c4459d…`
  - `bench/persistent.odin` `a4066ad8…`
  - `bench/main.odin` `b564b794…`

## Failed or superseded attempts inside this pass (kept for the record)

- First SIMD prefilter: a per-lane field gather with a loose relative band of 4e-6. It was slower than scalar (20.8 µs against 17.4 µs per brick) and admitted about 2,000 lanes per ray.
- Cross-product prefilter with a scalar-error bound. It was correct but loose for far rays (3,000–4,300 lanes per ray on Pose B).
- `PrefetchVirtualMemory` over the mapped node section: no effect on first-touch cost.
- A scripted edit dropped `ray_pick_nodes_linear` for one build; it was restored byte-identical from the a002 snapshot.
