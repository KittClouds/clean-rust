# Graph Render V2 — a002 engineering closeout

Date: 2026-12-17  
Status: **partial engineering run**  
Lifecycle: proposed evidence  
Scientific qualification: HOLD  
Archive: existing 100M PHXG2 reused; no regeneration

## Result

The Pass 2 implementation now has a persistent `Brick_Engine_V2`, three fixed residency-pool tiers, bounded per-frame positional reads with LRU eviction, dirty residency uploads, Depth32Float parity states, an `archive_open`-built compact two-level ray index, and a Win32 HWND surface seam. The new tests and benchmark compile under the requested Odin flags; all 10 tests pass.

Vulkan and DX12 both passed the A/B/C one-shot render and pixel-readback checks. Indirect counts matched: A 24,415 macros; B 24,415 macros plus 256 micro-bricks and 1,048,576 node/edge instances; C 382 macros, 24,033 culled, 256 micro-bricks and 1,048,576 node/edge instances. All three were nonblank on both backends.

Both backends passed the Depth32Float occlusion probe (foreground center RGB red 206, blue 1) and ten hidden-HWND present frames with a resize from 640×360 to 800×450. The persistent 1920×1080 sweep completed 120 frames each for A, B and C, then a 120-frame flight across 16 clusters at upload limits 8 and 16. Both LRU trials converged to zero pending after stopping. Standard pool node/edge buffer sizes were 64 MiB / 32 MiB. Odin allocation instrumentation observed zero allocations, resizes, or bytes in `engine_prepare_frame` and `engine_render_in_pass` through warmup and measured frames; WGPU/native-driver allocations are outside its scope.

| Backend | Pose A frame p50/p95/p99 ms | Pose B frame p50/p95/p99 ms | Pose C frame p50/p95/p99 ms |
|---|---:|---:|---:|
| Vulkan | 8.073 / 9.621 / 10.057 | 9.978 / 11.036 / 11.226 | 9.655 / 11.248 / 11.997 |
| DX12 | 31.198 / 32.135 / 32.364 | 31.200 / 32.194 / 45.966 | 31.104 / 32.147 / 32.325 |

At upload limits 8 and 16, each backend streamed 1,216 / 2,176 bricks, evicted 192 / 1,152 bricks, and converged after the final camera stop. D frame p50/p95/p99 at limits 8 and 16 was 4.635/6.551/7.079 and 6.040/8.022/8.805 ms on Vulkan; 31.160/32.072/32.369 and 31.275/46.264/47.166 ms on DX12. Full-sweep Windows working-set peaks were 289,497,088 bytes (Vulkan) and 398,704,640 bytes (DX12). Per-run NVMe and queue-write times are recorded in the sweep receipts.

The picker index is 5,124 bytes with 128 clusters on the 100M archive. The updated 500-ray bank is split between Pose B/C camera origins and matched target clusters. BVH and linear node results matched exactly on all 500 rays. Node-sphere BVH p50/p99 was 0.0954/0.2432 ms on Vulkan and 0.0959/0.1735 ms on DX12; both miss the 0.10 ms p99 target. Brick-AABB BVH p99 was 0.0108 ms on Vulkan and 0.0058 ms on DX12.

## Evidence and limits

The canonical run outputs are:

- `C:\orraea-odin-target\graph-render-v2\RENDER-V2-100M-RECEIPT-A002-PERSISTENT-vulkan.json`
- `C:\orraea-odin-target\graph-render-v2\RENDER-V2-100M-RECEIPT-A002-PERSISTENT-dx12.json`
- `C:\orraea-odin-target\graph-render-v2\RENDER-V2-100M-RECEIPT-A002-SWEEP-vulkan.json`
- `C:\orraea-odin-target\graph-render-v2\RENDER-V2-100M-RECEIPT-A002-SWEEP-dx12.json`
- `C:\orraea-odin-target\graph-render-v2\RAY-PICKER-A002-<backend>-<archive>.json`
- Paired one-shot receipts and `.rgba` files are in the same output directory.

The result remains partial for concrete reasons: WGPU per-process VRAM residency and GPU timestamp queries are unavailable; persistent per-pose pixel readback and an explicit validation-error count are not captured; and the camera-pose-stratified node-sphere p99 target was missed on both backends. `git diff --name-only -- rust systems` is empty, and no work in this run changed those trees. The post-run `nvidia-smi` reading was device-global and is not attributed to this process.

The existing A001 closeout remains unchanged. This a002 result does not claim full victory-contract completion or scientific qualification.
