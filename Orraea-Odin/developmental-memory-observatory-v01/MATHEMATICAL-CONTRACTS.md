# DMO-00A Mathematical Contracts

All authoritative counts, transitions, partitions, joint distributions, and updates execute in pure integer arithmetic (`src/*.odin`: zero `f32`/`f64`/`f16`, zero `do`, zero hardware `/` or `%`). Host-side `log2` floats appear strictly in `oracle/verify_dmo.py` for human-readable bit reporting.

## 1. Exact Division & Scaling (`src/state_space.odin`)

- `exact_floor_div_u64(an, d)`: exact `floor(an / d)` over all `u64 x u64`. Uses table-seeded 2-step Newton reciprocal with `u128` verification for `an < 2^45`, and exact 64-step binary restoring long division for `an >= 2^45` (zero wrap/overflow).
- `exact_scaled_round_i64(num, scale, den)`: exact rounded integer scaling `(num * scale) / den` without hardware division.
- `Dmo_Receipt_64`: `#align(64)`, `size_of == 64`, `origin_root` at offset `40`, chained via `mix64` from seed `0xD00A_0001_2026_1225`.

## 2. Observational Quotient & Developmental Spectrum (`M0`–`M2`)

- **Reachability (`M0`):** BFS from `init_s`; unreachable states are excluded from `n_reachable`, `n_obs`, and `n_dyn` (negative control: `11` physical → `9` reachable, `2` obs).
- **Refinement (`M1`):** `P_fine` refines `P_coarse` iff `P_fine(x) == P_fine(y) => P_coarse(x) == P_coarse(y)`. Checked exhaustively over 8-bit registers (`Q_agg + Q_coord` refines both `Q_agg` and `Q_coord`).
- **Dynamic Right-Congruence (`M2`):** Collision-free exact tuple Moore refinement:
  $$P_{k+1}(m) = \bigl(P_k(m), (P_k(T_u(m)))_{u \in U}\bigr)$$
  Zero lossy hashing. Stops at exact stabilization `|P_{k+1}| == |P_k|` or explicit cap `max_k`. Shortest distinguishing input sequence recovered via BFS on the product graph `(s1, s2)`.

## 3. Exact Information Accounting (`M3`)

For uniform `(a, b) in {0, 1}^2` and secret key `z in {0, 1}` (8 equiprobable triples), Odin emits exact integer joint counts `[x, y, m', count]`. The Python oracle verifies:
$$H(X) = I(X; Y) + I(X; M' \mid Y) + H(X \mid Y, M')$$
with `identity_err == 0.0` for all 6 mechanisms. Physical substrate mutation counter `m_changed` distinguishes `COPY_A` (`0`) from `MOVE_A` (`4`) even when both achieve `I(X;Y) = 1.0`, `I(X;M'|Y) = 1.0`, `L = 0.0`.

## 4. Accessibility Topology (`M4`)

Enumerates all deterministic probe sequences of length `1..budget` while tracking `(orig_state, cur_state, transcript_sig)` separately. Recoverability bitmask `recov_subset_mask` sets bit `1 << sub` iff every pair `(x1, x2)` differing on subset `sub` yields distinct transcripts.
- `W3_HOLLOW_TRI`: 3 bits, 2-read lifetime → `sub_mask = 0b1111110 = 126` (all singletons `{1,2,4}` and all pairs `{3,5,6}` recoverable; triple `{7}` = `0`).

## 5. Replacement & Coordinate Alignment (`M5`–`M6`)

- **`M5`:** Order-8 permutation (`8! = 40,320`), direct substrate invocation (`recon_len = 0`, `proc_bytes = 0` for virgin/alternate processors).
- **`M6`:** Exact enumeration of `GL(3, F_2)` (`|GL(3, F_2)| = 168`) and row-independence count of `GL(4, F_2)` (`15 * 14 * 12 * 8 = 20,160`).
  For `M = 0b110_001_010` (rows `[0,1,0], [1,0,0], [0,1,1]`, single $3 \times 3$ Jordan block for `lambda = 1`, char poly `(x + 1)^3`), the centralizer is `{I + bN + cN^2 : b, c in F_2}` of exact order `4`. Blind conjugation search over all `168` elements recovers a valid coset representative `G_hat != G_true` achieving `8/8` behavioral equivalence.

## 6. Amputation, Scaling, Recovery & Beneficial Forgetting (`M7`–`M9`)

- **`M7`:** Exact Beta-Bernoulli scaling starting at `p_0 = 1/2` for both `a` and `b` (`d0 == 0`). Analytic peak divergence:
  $$t_* = \sqrt{ab}, \qquad \Delta_{\max} = \frac{\sqrt{b} - \sqrt{a}}{2(\sqrt{b} + \sqrt{a})}$$
  Redundant dual-counter subset deletion checks single-counter vs joint-counter ablation (`V_del_r1 = (0, 0)`, `V_del_r2 = (0, 0)`, `V_del_both = (0, 3501951)`).
- **`M8`:** Exhaustive BFS shortest-path distances into `R_state`, `R_function`, `R_development` under all legal inputs vs ordinary input `u = 0` only.
- **`M9`:** Strictly prequential evaluation (predict before update) over `128` seeds × `256` ticks × `5` environments (`E_STATIONARY`, `E_ABRUPT`, `E_GRADUAL`, `E_RECURRING`, `E_HELDOUT_MIX`). All 7 arms (`D0..D6`) initialize to exact `p_0 = 500,000` ppm. Metric: mean cumulative `|p_t - p*_t|` (ppm / 1000, lower better).
