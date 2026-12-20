# Graph Render V2 engineering closeout

Date: 2026-12-17  
Campaign: `graph-render-v2-odin-phxg2-100m-a001`  
Status: partial, headless Vulkan validation  
Authority: proposed evidence; qualification remains HOLD

## What ran

- Pinned Odin `dev-2026-12-nightly:709b1cf`, `-o:speed -vet -microarch:native`; bounds checks were not disabled.
- Nine Odin tests passed.
- Generated and reopened a deterministic-layout 100,000,000-node / 100,000,000-edge PHXG2 archive with 24,415 bricks, 99,500,000 intra edges and 500,000 cross edges.
- The original Rust `GraphArchiveV2::open` accepted both `orraenix-live.phxg2` and the generated 100M archive. The compatibility harness checked all generated intra-edge endpoints, all brick edge caps and the cross-edge count.
- The WGPU adapter was NVIDIA GeForce RTX 3080 / Vulkan. Three single 1920×1080 RGBA8 render submissions were read back and hashed. A: 24,415 macro instances and 909,999 non-background pixels in 46.690 ms. B: 24,415 macros, 256 micro-bricks, 1,048,576 micro-node and padded micro-edge instances, 891,820 pixels in 45.191 ms. C: 382 macros, 24,033 culled bricks, 256 micro-bricks, 1,048,576 node/edge instances, 1,587,699 pixels in 44.464 ms.
- Both WGSL copies match their original Rust-system shader files byte-for-byte.
- The generated archive is stored on C: at `C:\orraenix-data\graph-v2-lab\synth-100m.phxg2` (2,413,562,752 bytes). Build output and receipts are under `C:\orraea-odin-target\graph-render-v2`.

## Limits and outstanding work

This is not the complete V1–V5 plan. The run does not establish deterministic regeneration by comparing two full archive hashes, generator peak RSS, actual VRAM residency totals, 48/96/192 MiB pool tiers, persistent engine lifetime, zero allocations over steady-state frames, dirty-slot uploads, LRU/fly-through behavior, 120-frame p50/p99 timing, DX12, a live surface, or depth parity. GPU timing is submit plus full readback, not a frame-time result. The picker matched its linear oracle on 500 rays per current archive; that is not a broad picker qualification. No files under `rust/` or `systems/` were changed.

## Artifact hashes

SHA-256 values below are client-computed. The full artifact list is in `C:\orraea-odin-target\graph-render-v2\SHA256SUMS.txt`.

| Artifact | Bytes | SHA-256 |
|---|---:|---|
| `C:\orraenix-data\graph-v2-lab\synth-100m.phxg2` | 2,413,562,752 | `720d757f66f6d82825a3fd73e929bb6a3306e663c4325cabb13c4ad114f8b4cc` |
| `RENDER-V2-100M-RECEIPT.json` | 535 | `34d98118332dc5cae0c7af40218ca349300fe7b180047e44c7736f94f0ae6557` |
| `RENDER-V2-100M-POSE-A-RECEIPT.json` | 768 | `5950601c9496d0a4a042dc3fb08745ce76d6dc59d00da78a23dc770d2c94dcc0` |
| `RENDER-V2-100M-POSE-B-RECEIPT.json` | 782 | `41beeb58ff976d6717f15a76b59b121c0e423f7b258b6fe30b1227809591c5ae` |
| `RENDER-V2-100M-POSE-C-RECEIPT.json` | 785 | `74eefd382efc310384e14bc59607af3e5eb176f6e1df74e0f2580409fe5f63d0` |
| `RUST-PHXG2-COMPAT-RECEIPT.txt` | 270 | `725256be994e4a99449551fe8fd03b297b71c6fb4597c0e8e9a36fb393d5aea5` |
| `v2_cull_bricks.wgsl` | 4,774 | `c02e342796b63833d2b76ceecc107d45b0fef4e0c58549b1f4a2ba7dc91001f7` |
| `v2_render_bricks.wgsl` | 11,813 | `684514d7e4d7d37130e7c325eb44554a84428e680f9bacea5214b65dc012652b` |

The package-local validation command is `scripts\Invoke-Render100mValidation.ps1`. It builds, runs tests, validates both archives through Odin and Rust, performs the three Vulkan readbacks, and rewrites the SHA-256 manifest.
