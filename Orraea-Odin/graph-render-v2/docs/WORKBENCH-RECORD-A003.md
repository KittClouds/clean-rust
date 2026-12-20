# Workbench run record: graph-render-v2 Pass 3 (a003)

- campaign: graph-render-v2
- run: research-run-graph-render-v2-pass3-a001
- attempt: a003-pass3 (first Pass 3 attempt; follows a002-pass2-retry02, run key research:run:graph-render-v2:a002-pass2-retry02:18ec0d4bc9134c5b4768)
- status: succeeded (all builds, tests and runs completed). Gate outcome: PARTIAL.
- authority: proposed
- retention: metadata only (identifiers, paths, sizes, hashes, status, summary). No source text or receipts stored here.
- review: AI only (Claude, single agent). Not human-adjudicated or independently verified.
- produced by: Claude Code (Opus 5.5) under an owner GO in chat on 2026-12-17 ("handle pass 3 and tighten up those last gates"). No written Pass 3 contract was found, so scope = the six gates a002 left open.
- package: C:\code land\clean-rust\Orraea-Odin\graph-render-v2 (untracked in git; a002 tree preserved at C:\orraea-odin-target\graph-render-v2\a002-source-snapshot)
- toolchain: Odin dev-2026-12, -o:speed -microarch:native -vet -vet-packages:graph_render_v2 -define:WGPU_SHARED=true, bounds checks on; RTX 3080 12 GiB, Windows 11; Vulkan + DX12
- archive: C:\orraenix-data\graph-v2-lab\synth-100m.phxg2 (reused, sha256 720d757f66f6d82825a3fd73e929bb6a3306e663c4325cabb13c4ad114f8b4cc)
- frozen WGSL unchanged: cull c02e342796b63833d2b76ceecc107d45b0fef4e0c58549b1f4a2ba7dc91001f7, render 684514d7e4d7d37130e7c325eb44554a84428e680f9bacea5214b65dc012652b

## Summary
1. Node-sphere picker p99 <= 0.10 ms is met only once bricks are resident.
   - SIMD 8-lane discriminant prefilter with an exact scalar re-test, plus an optional read-only node-section mapping.
   - Parity: 500/500 exact on both archives and backends. Audit: 6,144,000 lanes, 0 missed accepts, 0 bitwise mismatches.
   - 100M p99 under the a002 first-touch protocol: 0.1386 ms Vulkan, 0.1436 ms DX12 (a002: 0.2432 / 0.1735).
   - Same rays with bricks resident: 0.0718 / 0.0715 ms.
   - The cold remainder is first-touch I/O of about 3 bricks per ray. Prefetching did not help.
2. GPU timestamps: closed. TimestampQuery on both backends, 120/120 frames ordered on every pose, period 1 ns.
3. Validation-error count: closed. Uncaptured-error and device-lost callbacks on every device. Positive control counted 1 of 1; all real runs had 0 errors on both backends.
4. Per-process VRAM: closed at block granularity. DXGI QueryVideoMemoryInfo moves in 256 MiB steps with the pool tier. Peak 713 MiB Vulkan, 686 MiB DX12.
5. Per-pose persistent pixel readback: closed.
   - Pose A (macro only) is bit-stable, and equals the a002 one-shot digests: Vulkan e337519d..., DX12 10d8da19....
   - NEW FINDING: micro poses (B, C, D) are not bit-stable from frame to frame. Same micro set, different order, because of the atomicAdd append in the frozen cull shader combined with order-dependent blending.
6. rust/ and systems/ status digest unchanged across the run: 6e26c51050f280e54111953e036968c03ca4a03d30967af6234df447643a8a82. Its 4 untracked entries are pre-existing, all under systems/. "Empty" still cannot be claimed.

Measurement correction: a002 frame-to-fence was quantised by Sleep(1), at about 15.6 ms per tick. That is the cause of the DX12 ~31 ms figure. With a blocking DevicePoll, Pose C p50 is 6.53 ms CPU / 6.08 ms GPU on Vulkan and 6.50 / 5.79 ms on DX12. Odin allocator activity in the frame path stayed at 0. Tests pass 11/11 with 0 leaks.

Superseded inside this pass (no separate attempts): a gather-based SIMD prefilter (slower than scalar), a cross-product bound prefilter (too loose for far rays), and PrefetchVirtualMemory (no effect).

## Artifacts (client-computed SHA-256; bytes)
Run outputs, under C:\orraea-odin-target\graph-render-v2\:
- RAY-PICKER-A003-vulkan-synth-100m.json 1646 4eb725a46522fec2ddc0d69829142590b74dbe70ed9018d34de82a65b6f6097f
- RAY-PICKER-A003-dx12-synth-100m.json 1644 7cd54c98e5aaf49a61445705b8509adbc0368a3cc5ae878a05f1e3568fbb9e81
- RAY-PICKER-A003-vulkan-orraenix-live.json 1645 ccb513d0919be1293ee23afc1917124bc86c759b67378bb47ca2864ea04ed8a8
- RAY-PICKER-A003-dx12-orraenix-live.json 1643 891c91d3a8c58c5377aa751eedce911e611fd164a077da5826ad90a9a537a05d
- RENDER-V2-100M-RECEIPT-A003-PERSISTENT-vulkan.json 6330 df92474efd47bea8edfd9696133633fb1a13ccdddd14850a582daecdc082f31f
- RENDER-V2-100M-RECEIPT-A003-PERSISTENT-dx12.json 6333 ee845218f9281941c7ee50edaa582a9f62bf689900d068c4aa8a13899498cdd9
- RENDER-V2-A003-VALIDATION-ERRORS-vulkan.json 345 32b1713241f157492b7fc60dcb36b16ca2b05e9dc5880d91867a45d172a4b90c
- RENDER-V2-A003-VALIDATION-ERRORS-dx12.json 343 e118f26235eec7d51e745235836d536344b5aaec9b5a5b066c62cc4d00a4fbd4
- A003-HEADLESS-vulkan.log 2376 8afb571e934bc11c49c21cac9789d480ad45f5aadc9c08fb0d90e9fd555cc910
- A003-HEADLESS-dx12.log 2352 ef9f9da6bc2771dad39d77e0d7fd7d81192d7e9f0739929b25aae0af81333d9a
- A003-PERSISTENT-vulkan.log 1564 cea266f1094b835df57ee1898aa35eb473f91497353dc2421208a3b0d8f59b43
- A003-PERSISTENT-dx12.log 1552 5ff42bc37f99444d70542d3ddd6fb15787abfe5b5206a36be2870100be1e92a7
- A003-ARTIFACT-SHA256SUMS.txt 1238 8e9b7db8bdeab273199eee24f25c32a4216499baa00dfe9df06ae8755daedb4c
- A003-SOURCE-SHA256SUMS.txt 1204 dac91c812abd70b689e47cd536e9f432bd2028d6c751cb469435e0f62d4358c3
- A002-SOURCE-SNAPSHOT-SHA256SUMS.txt 2343 5d1c9428017a695ee4fab92ce5aeb2dd6f1c020c6ee9c12cdf2b417c041ba4aa

Package files, under Orraea-Odin\graph-render-v2\:
- docs/ENGINEERING-CLOSEOUT-A003-2026-12-17.md 11007 88c16deb07c31dd85816511690dcfdcb61747c2ce1ff3e946b1ac6a9a2a19dc9
- docs/IMPLEMENTATION-STATUS.md 9158 930c30be3723517f8ddb99780d64e11f97efcbd720a5b2077f7369009c204677
- src/bvh_picker.odin 20272 2f4486aaabd7fb81f3b52525ae3cc3ce0896f271fe23855c65c8f58f0136f1ea
- src/gpu_telemetry.odin 14483 d4bfd6ec24845b96f37598e5ba72e62781ec66d5d409211a383b239b61766eab
- src/phxg2_io.odin 8735 d20f8f9ec19c1fee087e64eb9f528dcb2ad1a32f5f8daca917f965eadbfdef2d
- src/wgpu_engine.odin 26392 3bf102a5d9ffd72beeefb3f0f105242d78588f806df6c11f6c05400ec0c10621
- src/brick_engine.odin 22439 72c4459d78c8a5be1cea9270db26fcffc7fa188a153888e733d52b67268814bc
- src/graph_render_v2_test.odin 17367 2ab677954a8070870c0be1140b61b6a9054098a5d0c02d35e924fc59b96be472
- bench/main.odin 19403 b564b794ed96637ac87fa9128d6b6cb0d7dfe0f25095d4cf6a7fac93c56537e7
- bench/persistent.odin 41273 a4066ad8f9f3ab31a1ae789b428247c51c7dd03afaee95daf36637c5672c86bc

## Related
- research:run:graph-render-v2:a002-pass2-retry02:18ec0d4bc9134c5b4768 (Pass 2)

## Open
- Cold-cache picker p99: needs fewer bricks per ray, for example a spatially coherent sub-cluster index; bound by the <= 8 KiB BVH assertion.
- Micro-pose determinism: needs a change outside the frozen WGSL, such as a stable micro_list ordering pass or an order-independent blend.

## Registration (Workbench R02, website-agent identity)
- Notebook: research-run-graph-render-v2-pass3-a001, revision r-orraenix-cc84fe78b997375ff448f568688c15df95afe4ed0a82fd25ad5a6a8cf5895e18, payload sha256 65cd6ab8829b9852c35da3a3a54612e9f17b5f2928264851e5a296fd824d3cfe (6753 bytes, read back byte-identical)
- Library: verified true, lifecycle proposed, qualification HOLD, commit c-lib-5f37213c59b9adb4b0a5856f04913d7982a9fd24c043ac5f3c6d92e0ad0a694b
- Run key: research:run:graph-render-v2:a003-pass3:5f37213c59b9adb4b0a5 (sha256 1e74185b51368f10b50c53d0a053521eec2388e10c3aeedb0bd5e9db2a3a9c4b)
- Artifact: research:artifact:5f37213c59b9adb4b0a5856f04913d7982a9fd24c043ac5f3c6d92e0ad0a694b-1 (sha256 802d3e900cabd1540f16ee4c297dcb60503b841e23b47e2fa2957ad23c9f3b7b)
- Operation ids: op-graph-render-v2-pass3-a001-nb-20261217 (Notebook), op-graph-render-v2-pass3-a001-lib-20261217 (Library)
