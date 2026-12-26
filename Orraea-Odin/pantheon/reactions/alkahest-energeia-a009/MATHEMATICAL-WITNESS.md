# PANTHEON-ALKAHEST-a009 · ENERGEIA — Mathematical Witness

## 1. Stationary Break-Even & Discrete Ski-Rental Theorem

Let `A > 0` be activation cost (construction + certification), `d` be authoritative direct evaluation cost, and `c < d` be catalyzed evaluation cost (`s = d - c > 0` per-eval savings). For an evaluation horizon `E`:

$$\mathrm{OPT}(E) = \min(dE,\; A + cE)$$

**Crucial discrete-time finding verified exhaustively in `energeia_verify.py`:**

- **Buy *after* step `k` (`onl = d·k + A + c·(E - k)`):** Overshoots by 1 discrete step. Across `(A, d, c)` in `{10, 40, 100, 250} × {(4,1), (8,2), (10,1), (20,4)}`:
  - `k = ceil(A/s)`: worst ratio **`2.500`** (`7` violations of `≤ 2`).
  - `k = floor(A/s)`: worst ratio **`2.250`** (`2` violations).
  - `k = ceil(A/d)`: worst ratio **`2.142`** (`1` violation).
- **Rent `k* = floor(A/s)` steps, activate *before* step `k* + 1` (`onl = d·k* + A + c·(E - k*)` for `E > k*`, else `d·E`):**
  - Across all tested tuples and horizons `E ∈ [0, 4(k* + 1)]`: **`0` violations**, worst ratio **`1.883 ≤ 2.000`** (`ONLINE-COMPETITIVE-ATLAS.csv`).

## 2. Adversarial Counterexamples (`ADVERSARIAL-SCHEDULES.json`)

When stationary assumptions are violated, the `2-competitive` bound fails:

1. **Immediate invalidation after activation:** Wasted activation every cycle; ratio degrades as `1 + A/(d·k*)` and grows unboundedly when `c → 0` or `A ≫ d·k*`.
2. **Variable activation cost spike (`10×`):** Breaks `2-competitive` guarantee immediately (`exceeds_2_competitive: true`).
3. **Savings collapse (`s: 4 → 0` post-activation):** Activation cost is never repaid.
4. **Near-threshold oscillation (`E = k* + 1`):** Repeated wasted activations without `E04` maintenance inhibition / hysteresis.

## 3. Version Custody & Stale-Plan Safety (`E01`/`E02`)

Across `1,567` mutations and `2,433` interleaved evaluations in Python:
- `stale_rejections = 2,387`
- `stale_eval_escapes = 0`
- `eval_mismatches = 0`
- `activations = 30`, `invalidations = 1,564`
