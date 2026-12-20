# mnemosyne-bc01 a007 closeout

Disposition: **completed, proposed evidence, scientific qualification HOLD**.

Build: Odin dev-2026-12 with -o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks remained enabled. Two independent runs and the canonical final executable passed 55/55. The inherited a006 suite remained 49/49. Tracking reported 0 leaks, 0 bad frees, and the exercised warm query paths allocated 0 bytes.

The 64-generation cold-H fixture measured **18395648 bytes**, exceeding the 16 MiB floor by 1618432 bytes. Reopen read 0 payload bytes and computed 0 payload hashes. The handle LRU reached four live handles and evicted 60 while visiting G0–G63. Cache plus scratch at eight slots was 37,440 bytes. Cluster-1 replay included the G63→G61 retraction; the pre-retraction cursor excluded it. The independent cluster-2 query read only its authenticated chunks. A one-bit payload mutation in uncached G17 was refused before cache admission, and the fixture directory deleted after close.

Two separately executed benchmark passes covered both chunk caps, both I/O modes, and cache sizes 0/8/32. Their functional rows matched exactly; each pass's timings are retained in the separate sidecar:

| Cap | Mode | Cache | File B | Chunks | Payload reopen B/SHA | Logical B | Aligned B | SHA | Hits | Misses | Hot bytes | Open ms | Query ms |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1024 | buffered | 0 | 5259776 | 8128 | 0/0 | 9952256 | 0 | 16256 | 0 | 16256 | 4160 | 62.94 | 126.712 |
| 1024 | buffered | 8 | 5259776 | 8128 | 0/0 | 4976128 | 0 | 8128 | 8128 | 8128 | 37440 | 53.137 | 55.039 |
| 1024 | buffered | 32 | 5259776 | 8128 | 0/0 | 4976128 | 0 | 8128 | 8128 | 8128 | 137280 | 47.959 | 61.121 |
| 1024 | unbuffered | 0 | 5259776 | 8128 | 0/0 | 9952256 | 76021760 | 16256 | 0 | 16256 | 4160 | 58.21 | 10126.306 |
| 1024 | unbuffered | 8 | 5259776 | 8128 | 0/0 | 4976128 | 38010880 | 8128 | 8128 | 8128 | 37440 | 395.901 | 1395.371 |
| 1024 | unbuffered | 32 | 5259776 | 8128 | 0/0 | 4976128 | 38010880 | 8128 | 8128 | 8128 | 137280 | 308.849 | 1474.157 |
| 4096 | buffered | 0 | 4596224 | 1216 | 0/0 | 9067520 | 0 | 2432 | 0 | 2432 | 4160 | 12.009 | 29.831 |
| 4096 | buffered | 8 | 4596224 | 1216 | 0/0 | 4533760 | 0 | 1216 | 1216 | 1216 | 37440 | 10.642 | 17.104 |
| 4096 | buffered | 32 | 4596224 | 1216 | 0/0 | 4533760 | 0 | 1216 | 1216 | 1216 | 137280 | 10.988 | 17.212 |
| 4096 | unbuffered | 0 | 4596224 | 1216 | 0/0 | 9067520 | 18874368 | 2432 | 0 | 2432 | 4160 | 10.568 | 585.162 |
| 4096 | unbuffered | 8 | 4596224 | 1216 | 0/0 | 4533760 | 9437184 | 1216 | 1216 | 1216 | 37440 | 278.876 | 256.79 |
| 4096 | unbuffered | 32 | 4596224 | 1216 | 0/0 | 4533760 | 9437184 | 1216 | 1216 | 1216 | 137280 | 257.35 | 236.106 |


FILE_FLAG_NO_BUFFERING used 4 KiB aligned offsets, buffers and lengths. Its aligned-byte totals show sector amplification, especially when 1 KiB chunks map to 4 KiB I/O. Timings are OS-cache eligible for buffered rows; unbuffered rows bypass the Windows file cache but do not establish physical media latency because device cache state was not controlled.

The demand-paged KAIROS integration changed from Allow to Deny_Non_Viable_Glass_Corridor after the G1-to-G0 cluster retraction. The C1–C5 recovery matrix passed, including torn-tail truncation/refusal, midstream corruption refusal in both modes, orphan-temp cleanup, post-rename seal adoption and tamper refusal, stale-WAL cleanup, and corrupt active-manifest refusal. The published attempt pin was read-only; 233 inherited identities matched before and after.

Artifacts: A007-RECEIPT.json, A007-TIMING-SIDECAR.json, source and artifact manifests, deterministic check, logs, and the G: binaries listed in the manifest. No Northstar data was ingested or modified.