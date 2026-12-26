# AXON · `axon-living-bus-a001` Negative Results & Boundaries

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only`.

1. **Shared-event read bandwidth is much smaller than write-only savings (`P1`):**
   - Write+Ctrl savings of `shared_fenced` are `9.26×` vs broadcast and `3.13×` vs unicast. When honest consumer reads (`64 B + 8 B` per recipient) and `16 B` `FENCE`/route-delta control messages are billed, **total RW+Ctrl savings drop to `4.09×` vs broadcast and `1.38×` vs unicast**.
2. **Omitting destination-generation `FENCE` corrupts state silently (`P1`):**
   - `shared_no_fence` admitted all `3,838` delayed stale-generation packets (`stale_mutated = 3,838`, `stale_rejected = 0`).
3. **Single-word `64`-bit window retries on `96`-message arbitrary reorders (`P2`):**
   - `W=64` (`8 B`) incurred `22,303` retries on `batch=96` bursts; `W=128` (`16 B`, two `u64` words) is required for `0` retries.
4. **Naive sliding window deadlocks permanently on packet loss & breaks on `u32` wrap (`P2`):**
   - `5%` permanent loss deadlocked `32/32` seeds (`2,567` accepted, `1,061,487` retries).
   - `u32` wraparound (`0xFFFF_FE00..0x0000_05FF`) caused `1,536` false duplicate drops (`512/2,048` accepted).
5. **Single-pool credits still deadlock on cyclic backpressure (`P3`):**
   - Both `blocking_naive` (`0/1,632`) and `credit_single_pool` (`114/1,632`, `0/96` ctrl) deadlocked `32/32` seeds on the 4-tile ring; `no_credit_drop` lost `1,216/1,632` packets (`74.5%`).
6. **Global oldest-age scheduling starves sparse senders behind flood backlog (`P3a`):**
   - Under `14`-flooder overload (`160t`), `axon_vc_credit_age` delivered only `32/128` sparse packets and reached `642t` max sparse wait on full drain (`960t`). Per-source Round-Robin (`P3b`) fixed both (`128/128`, `max = 15t`).
7. **Message IDs, single-root tracking, and mod-64 bitsets all break epistemic integrity (`P4`):**
   - `none_msg_id`: `32/32` false confirms, `32/32` post-retract zombies, `32/32` poison fooled.
   - `fixed_single_root`: lost independent secondary root `r1` on diamond primary retract (`0` vs `1`).
   - `naive_mod64`: `32/32` silent cross-epoch hash collisions (`root` vs `root+64`).
   - *Limitation of `axon_lineage_64`:* cross-epoch merges conservatively abstain (`BELNAP_CONTESTED`) instead of tracking >64 active roots simultaneously; a production multi-epoch horizon needs an explicit epoch-rollover ledger.
8. **Static mesh leaks poison & wastes dormant traffic; full rebuild drops in-flight packets (`P5`):**
   - `static_mesh`: `1,869,824 B` wasted on sleeping tiles, `96` pre-lesion poison leaks, `0/32` repairs.
   - `rebuild_on_change`: `128` full rebuilds, `224` in-flight packets dropped, `92` noise-burst false wakes/grafts, `0/32` unaffected edges preserved.
9. **`P6b` `1-shot LRU` blew up on fast thrash; `P6c-v1` hit lease-shrink bug; `phase128` still `1.31×` above oracle (`P6`):**
   - On `phase8` fast thrash, `P6b` surged to **`7,258,208 B` (`20.37%` hit)** — worse than `static_broadcast` (`6,291,456 B`).
   - `P6c-v1` suffered `1,305` false mode switches on `phase128` and `1,545` switches on `phase8` (and the first `P6c-v2` attempt shrank `wide_until` from `t+1024` to `t+512`, causing `1,023` switches).
   - After fixing `max(wide_until, t+512)`, `P6c-v2` beats every deployable baseline on both regimes, while still carrying `1.31×` overhead over the non-deployable `direct_oracle_upper` on `phase128` (and `1.77×` on `phase8`).
10. **Python simulation scope boundary:**
    - Zero hardware latency, cache-coherency, atomic CAS, or multi-threaded contention measurements exist in `axon-living-bus-a001`. Native Odin transport benchmarking (Roadmap Pass 08) remains pending.
