# Stage 0B.2A Transition Novelty Audit & Witness Atlas

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01`
- **Source Generator Audited:** Stage `0A.3-T` / `0B.1` `exact_regime_phase` (`fpi_0a3t_env.py`) vs `Stage 0B.2A` `A1_0`..`A1_3` (`fpi_0b2a_env.py`)

---

## 1. Historical `0A.3-T` / `0B.1` Transition Structure

Across all `8` historical regime families (`STABLE`, `SINGLE_SWITCH`, `RETURN`, `CYCLIC`, `GRADUAL_DRIFT`, `TEMPORARY_RULE`, `CONTRADICTORY_NOISE`, `POISON_BURST`) and all `5` schedule perturbations `s_delta in {-4,-2,0,2,4}`:
- **Observed non-self edges:** `['0->1', '1->0', '1->2', '2->0']` (`switch_edge_counts`: `0->1: 25`, `1->0: 10`, `1->2: 5`, `2->0: 5`).
- **Critical negative audit finding:** Historical `CYCLIC` *already* executes a deterministic three-state cycle `0 -> 1 -> 2 -> 0` with dwell `8` per phase; therefore a deterministic `A -> B -> C -> A` cycle alone is **NOT** novel.
- **Forbidden historical edges:** `0->2` (`0` occurrences) and `2->1` (`0` occurrences). Dwell range `[4, 64]`, mean `1.125` switches/world.
- **Historical disturbance:** `CONTRADICTORY_NOISE` (`step % 9 == 0`) and `POISON_BURST` (`12 <= step < 18`) applied false observations symmetrically across both contexts without coupling to mutable context transitions.

---

## 2. Verified Novelty Witnesses Across `A1_GRAPH_STRUCT` (`576` Worlds)

| Condition | Mean Switches / World | Observed Edges | New Unseen Edges vs `0B.1` | Dwell `[min, max]` (Mean) | `ctx1` / `ctx0` False-Obs Rate | Primary Novelty Class |
|---|---|---|---|---|---|---|
| `A1_0_ORIG_REF` | `2.000` | `0->1, 1->0, 1->2, 2->0` | **None (`[]`)** | `[8, 36]` (`21.33`) | `0.000` / `0.000` | Baseline reference only (no graph novelty) |
| **`A1_1_STOCH_3STATE`** | `2.347` | All `6` directed edges | **`0->2` (`56`), `2->1` (`18`)** | `[8, 64]` (`19.12`) | `0.000` / `0.000` | **New permitted edges + row-stochastic Markov kernel `K` dwell** (`t in {16,24,32,40,48}`) |
| **`A1_2_IRREGULAR_3SWITCH`** | `3.000` | All `6` directed edges | **`0->2` (`112`), `2->1` (`67`)** | `[8, 34]` (`16.00`) | `0.000` / `0.000` | **New temporal sequencing & `3`-switch multiplicity** inside `[10..50]` (`min_dwell >= 8`) |
| **`A1_3_CTX_COUPLED_DIST`** | `1.000` | `0->1` (`144`) | `[]` | `[28, 36]` (`32.00`) | **`0.183` / `0.000`** | **New observation-channel coupling:** `ctx0` switch triggers `[t_sw, t_sw+16)` false-obs burst selectively in protected `ctx1` (`CONTEXT_BOUND` true `ctx1` target unchanged) |
