# AXON · The Living Bus (`axon-living-bus-a001`) Results

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `axon-living-bus-a001` (Python zero-float simulation; **no** native Odin changes)
- **Workspace:** `C:/code land/clean-rust/Orraea-Odin/axon/python_v01/`
- **Target / Outputs:** `C:/orraea-odin-target/axon/a001/`
- **Authority:** `proposed`
- **Scientific Qualification:** **`HOLD`**
- **Review Class:** `ai_only` (`reviewers: []`; automated self-audit + independent clean-room verifier `verify_axon.py`)
- **Hygiene:** `files_scanned = 8`, `float_or_div_hits = 0` (AST scan banning float literals, `float()`, `math`/`numpy`/`scipy`/`statistics`, and `ast.Div`), `0` edits to any frozen Odin package, `0` new `ocellus_abi_v2` slots.
- **Verification:** `verify_axon.py`: **`15/15` PASS, `0` mismatches**, byte-identical dual-pass `RUN-01 == RUN-02`.

---

## 1. Existing Native Binding Discovered Read-Only

Contrary to the draft's unsuccessful Foundry search at gen 1516, **`Twin_Tile_Bus_64` exists on disk** in [cs_types.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/chronospindle/src/cs_types.odin#L134-L172) (`64 B`, `#align(64)`, zero padding, `CS_BUS_MAGIC = 0x4353_0001`). AXON maps onto existing message kinds (`0..6`) and tile IDs (`0..4`) without altering any frozen Odin file; see [ABI-AUDIT.md](file:///C:/code%20land/clean-rust/Orraea-Odin/axon/python_v01/attempts/a001/ABI-AUDIT.md).

---

## 2. Pass-by-Pass Summary (Passes 1–7)

### Pass 1 · Sparse Shared-Event Transport (`32` seeds, `16` tiles, `65,536` events)

- **Draft reproduction (exact):** Broadcast `80,777,088 B`, Unicast `27,334,592 B`, Shared `8,657,544 B` (`9.33×` vs broadcast, `3.15×` truncated int / `3.16×` rounded vs unicast); `352,697` unique deliveries, `70,568` duplicates suppressed, `3,838` stale rejected.
- **Hardened (bounded `16×16` `Axon_Window_16` = `4,096 B` fixed, `u32` wrap start `0xFFFF_FC00`, billed `16 B` `FENCE`/delta ctrl + consumer reads):**
  - Write+Ctrl only: **`9.26×`** vs broadcast, **`3.13×`** vs unicast.
  - **Total Read+Write+Ctrl (`161,554,176` / `54,669,184` / `39,440,208 B`):** **`4.09×`** vs broadcast, **`1.38×`** vs unicast *(honest shared-memory read cost — see `NEGATIVE-RESULTS.md`)*.
  - `shared_no_fence` negative control: **`3,838` silent stale-generation mutations** vs **`0`** for `shared_fenced`.

### Pass 2 · Bounded Causal Frontier (`32` seeds)

- **Draft batch-32 repro (exact):** `W=8` (`1 B`): `88,069` retries; `W=16` (`2 B`): `33,481` retries; `W=32` (`4 B`): **`0` retries**; `W=64` (`8 B`): `0`; `W=128` (`16 B`): `0` (`65,536` unique accepts each).
- **Arbitrary reorder batch-96:** `W=64` (`8 B`, single `u64`): `22,303` retries; **`W=128` (`16 B`, two `u64` words): `0` retries**.
- **`5%` permanent loss (`1,024` events/seed × `32`):**
  - `NaiveWindow(64)`: **`32/32` seeds deadlocked**, accepted `2,567`, `1,061,487` retries.
  - `HardenedWindow(64, gap_ttl=16)`: **`0/32` deadlocked**, accepted **`31,180`**, **`1,588` explicit `LOSS_GAP` receipts == `1,588` dropped truth**, **`0` silent losses**.
- **`u32` wraparound (`0xFFFF_FE00..0x0000_05FF`, `2,048` unique):**
  - `NaiveWindow`: accepted `512`, falsely dropped **`1,536`** post-wrap packets as duplicates.
  - `HardenedWindow` (RFC 1982 signed modular delta): accepted **`2,048/2,048`**, `512` real duplicates, `0` retries, exact final `base = 0x600`.

### Pass 3 · Credit Flow Control, Deadlock & Anti-Starvation (`32` seeds)

- **4-Tile Cyclic Backpressure Ring (`0→1→2→3→0`, `1,632` data+ctrl injected):**
  - `no_credit_drop`: `0/32` deadlocked, **`1,216` dropped**, `31/96` ctrl.
  - `blocking_naive`: **`32/32` deadlocked**, `0/1,632` delivered.
  - `credit_single_pool`: **`32/32` deadlocked**, `114/1,632` delivered, `0/96` ctrl.
  - **`axon_vc_credit` (VC0 Data / VC1 Ctrl / VC2 Dateline Escape):** **`0/32` deadlocked**, **`1,632/1,632` delivered**, **`0` dropped**, **`96/96` ctrl (`max_ctrl_latency = 3 ticks`)**, **`0` credit invariant violations**.
- **Starvation (`14` flooders + `1` sparse sender + `1` urgent ctrl → sink `0`):**
  - Active overload (`160` ticks): `no_credit_drop` `26,816` dropped (`0/128` sparse, `0/160` ctrl); `shared_fifo_no_vc` `0/128` sparse, `0/160` ctrl; `axon_vc_credit_age` (`P3a`) `32/128` sparse, `160/160` ctrl (`max=1`); **`axon_vc_credit_rr` (`P3b`) `128/128` sparse (`max=15`), `160/160` ctrl (`max=1`), `0` dropped**.
  - Full drain (`960` ticks): `shared_fifo_no_vc` `max_sparse = 897`, `max_ctrl = 897`; `P3a` `max_sparse = 642`, `max_ctrl = 1`; **`P3b` `max_sparse = 15` (`59.8×` better than shared FIFO, `42.8×` better than `P3a`), `max_ctrl = 1`**.

### Pass 4 · Causal Evidence Lineage (`16 B` `Axon_Lineage_16`, `32` seeds)

- **Amplification, Diamond & Retraction (`threshold = 3`):**
  - `none_msg_id`: **`32/32` false confirms** (1-root 9-msg echo & 2-root echo), **`32/32` zombie support** post-retract, **`32/32` cycle inflations**, `0/32` oracle match.
  - `fixed_single_root`: `32/32` on simple cases, **fails diamond primary retract** (`0` surviving vs expected `1`).
  - **`axon_lineage_64`:** **`32/32` exact match vs unbounded oracle**, **`0` false confirms**, **`0` zombie support**, **`0` cycle inflations**, **`1/1` surviving root on diamond primary retract**.
- **Epoch Overflow & Phantomwing Shared-Source Poison:**
  - `naive_mod64`: **`32/32` silent collisions** across epochs (`root` vs `root+64`).
  - **`axon_lineage_64`:** **`32/32` honest `BELNAP_CONTESTED` abstains (`0` false claims)**; **`32/32` shared-source poison echoes blocked** (vs `32/32` fooled under `none_msg_id`).

### Pass 5 · Live Topology Mutation & DENDRITE Crucible (`32` seeds, `1,024` ticks)

| Arm | Total Bytes | Dormant Data Bytes | Rebuilds | In-Flight Dropped | Stale Leaked / Rejected | Burst False Wakes | Dup Graft Suppressed | Repairs OK / Unaffected Kept |
| --- | ---: | ---: | ---: | ---: | --- | ---: | ---: | --- |
| `static_mesh` | `6,291,456` | `1,869,824` | `0` | `0` | `96 / 0` | `0` | `0` | `0/32` (`32/32`) |
| `rebuild_on_change` | `2,689,200` | `0` | `128` | `224` | `0 / 0` | `92` | `0` | `32/32` (`0/32`) |
| **`axon_live_plastic`** | **`2,661,040`** (`2.36×`) | **`0`** | **`0`** | **`0`** | **`0 / 99`** | **`0`** | **`64`** | **`32/32` (`32/32`)** |

### Pass 6 · Adaptive Routing Tournament (`100%` Billed Control & Probe Plane, `32` seeds)

| Arm | `phase128` Total Bytes | `phase128` Hit | `phase128` Wasted | `phase8` Thrash Total Bytes | `phase8` Hit | `phase8` Switches |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `static_broadcast` | `6,291,456` | `100.00%` | `458,752` | `6,291,456` | `100.00%` | `0` |
| `static_sub` *(unbilled miss!)* | `2,621,440` | `25.00%` | `49,152` | `2,621,440` | `25.00%` | `0` |
| `static_sub_fallback` | `6,553,600` | `25.00%` | `49,152` | `6,553,600` | `25.00%` | `0` |
| `axon_adaptive_heat2` (`P6a`) | `4,518,528` | `78.12%` | `81,416` | `4,660,240` | `87.31%` | `0` |
| `axon_adaptive_1shot_lru` (`P6b`) | `3,424,256` | `89.06%` | `7,168` | `7,258,208` *(loss!)* | `20.37%` | `0` |
| **`axon_adaptive_regime_switch` (`P6c-v2`)** | **`3,424,256`** | **`89.06%`** | **`7,168`** | **`4,645,072`** | **`90.60%`** | **`512` (`1`/tile)** |
| `direct_oracle_upper` *(ceiling)* | `2,621,440` | `100.00%` | `0` | `2,621,440` | `100.00%` | `0` |

### Pass 7 · Child-Process `Cold-H` Continuation (`TOTAL = 96` ticks, zero shared memory)

- Baseline: `state_digest = 14c641ed21cb229758c3c1a88b6218a5c8d0858b1d477cc3e55dc37aa3fc0ffc`, `log_hash = df5c6d93a28366a28f3a604664d60d0acaa48976a941270d8ba958ff2fdd3f6a`, `delivered = 65`, `stale_rejected = 1`.
- `H0` (`1,056 B`, `inflight=0`, `nz_bitmaps=0`, `inc=2`): **`exact_digest_match = true`**.
- `H1` (`1,055 B`, `inflight=0`, `nz_bitmaps=0`, `inc=2`, `post_restore_dup_caught=true`): **`exact_digest_match = true`**.
- `H32` (`1,215 B`, **`inflight=4`, `nz_bitmaps=8`**, `inc=2`, `post_restore_dup_caught=true`): **`exact_digest_match = true`**.
- Refusal controls (all `exit = 4`): `byte_flip_refused = true`, `truncated_refused = true`, `mother_tamper_refused = true`.

---

## 3. Receipt Digests

- `C:/orraea-odin-target/axon/a001/AXON-A001-RECEIPT.json`: on-disk SHA-256 `780b3c9befacbc72e272d31aa69a40511fc3182cea51d30a6231ac009f7d3d6a` (LF-normalized payload SHA-256 verified by `verify_axon.py`: `30280cf9e960cd7f6f0ae53c74d056f4ae82c1d6d688d04e7e63bdc4dfdecb89`, `28,136` LF bytes).
- `C:/orraea-odin-target/axon/a001/AXON-A001-ORACLE-VERIFY.json`: `15/15` PASS, `0` mismatches, `dual_pass_byte_identical = true`.
