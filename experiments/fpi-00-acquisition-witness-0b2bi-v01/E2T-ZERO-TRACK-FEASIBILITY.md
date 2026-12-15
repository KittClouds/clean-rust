# Track A (`0B.2B-Zero`) Interface Feasibility Determination

- **Campaign:** `fpi-00-acquisition-witness-0b2bi-v01` (`FPI-00-0B2B-I-INSTRUMENT-V01`)
- **Authorization:** `ACQUISITION_INSTRUMENT_PREFLIGHT_ONLY` · **Qualification:** `HOLD`
- **Determination:** **`ZERO_TRACK_NOT_REPRESENTABLE_UNDER_EXISTING_ABI`**

---

## 1. Existing `E2-T` ABI Constraints (Verified from Source)

Per [`fpi_0a3t_baselines.py`](file:///C:/code%20land/clean-rust/experiments/fpi-00-adaptive-frontier-0a3t-v01/scripts/fpi_0a3t_baselines.py#L80-L118), `encode_e2t_event(ev)` maps every event into a fixed `x_t in R^{32}` with:
- `[0:1]`: `obs_present` (`1` scalar)
- `[1:9]`: `obs_addr` one-hot (`8` slots = `2 contexts x 2 entities x 2 relations`)
- `[9:12]`: `obs_val` one-hot (`3` values `{0, 1, 2}`)
- `[12:20]`: `qry_addr` one-hot (`8` slots = `2 contexts x 2 entities x 2 relations`)
- `[20:24]`: `correspondence` one-hot (`4` flags: `MATCH, SWAP, MISMATCH, NO_OBS`)
- `[24:26]`: metadata flags (`marker`, `qry_ctx_first`)
- `[26:32]`: partial match flags (`3`) + matched `obs_val` one-hot (`3`)

All frozen Stage `0B.1` architectures (`R1`, `CMM_*`, `PlasticCTM_FastP_T4`) allocate fixed `8` address slots (`M_payload[B, 8, 8]`) and `2` context fast-weight blocks (`P_blocks[B, 2, 16, 16]`), with frozen encoder weights `proj_z`, `gru_obs`, `m_write_obs`, `out_head`.

---

## 2. Constructive Impossibility Proof for `GF(3)^4 -> GF(3)` Operation Acquisition

To faithfully encode Gate 03's ternary affine acquisition task (`x in GF(3)^4`, `f(x) = (w . x + b) mod 3`) without modifying encoder weights or leaking `(w, b)`:
1. **Pigeonhole Violation (`8` Slots vs `81` Operands / `24–48` Disjoint Points):**
   - `GF(3)^4` contains **`81`** distinct input vectors, and even a single episode in rank-`5` support cells requires **`k_supp in {8, 16, 24, 32}` distinct support inputs PLUS `k_qry = 16` disjoint query inputs = `24` to `48` distinct mathematical input combinations** with disjoint support and query surface identities.
   - `E2-T` exposes only **`8`** addressable slots (`[1:9]` and `[12:20]`). Mapping `24..48` distinct inputs onto `8` discrete slots is mathematically non-injective (`48 > 8`, `24 > 8`) — aliasing distinct operands onto shared `M_payload` addresses and colliding support and query surface identities.
2. **Coordinate Absence:** No coordinates exist anywhere in `x_t in R^{32}` to pass a `4`-trit operand vector `x = (x_0, x_1, x_2, x_3) in {0, 1, 2}^4` cleanly alongside `3`-class feedback without redefining `encode_e2t_event` and retraining encoder weights `gru_obs` / `proj_z`.
3. **Checkpoint Conservation:** Re-purposing bits inside `[24:32]` or reinterpreting `[1:9]` one-hots as multi-hot ternary features changes the semantic coordinate distribution and alters encoder semantics, violating the rule *"no changed encoder weights; do not disguise a new interface as zero-retraining transfer."*

**Conclusion:** Track `0B.2B-Zero` is formally closed as non-executable under the existing `E2-T` ABI:
**`ZERO_TRACK_NOT_REPRESENTABLE_UNDER_EXISTING_ABI`** (`0` parent checkpoints evaluated).
