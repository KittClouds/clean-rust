# GF07 · S2-3 · the First Breath exclusion bound

Code: `native-fb/src/lib.rs` (`Codec`, `s_bounds`, `e0`, `fb_frontier`, `fb_ta`), driver `native-fb/src/bin/p_fb.rs`.
The codec is `phoenix-turboquant-owned`, used unmodified from
`experiments/memory-ascent-ii-02d-native-vector-organ-v01/workspace/crates/phoenix-turboquant-owned`:
artifacts written with `write_quantized_artifact_new` (4 bits), opened as `VerifiedQuantizedIndex`, scored
with `prepare_query` + `search_prepared_with_execution_into(k, SearchKernel::Auto, SearchExecution::Serial)`.
The per-row quantities are read from `encode_vectors` on the same input (public fields of `EncodedVectors`).
No live First Breath file is written; artifacts go to `D:/thist-tr01-gf-07-data/fb-scratch`.

## What the bound states

For a unit query q and a stored row x (normalised in the objective), the kernel reports t̃. The rotation R is
orthogonal; X = R x/|x|, Q = R q; the codec stores x̂ (codeword × row scale), with e = x̂ − X.

1. t = Q·x̂ = Q·X + Q·e = s + Q·e, where s = q·x.
2. Split Q into its component along X and the rest: Q·e = s (X·e) + Q⊥·e, with |Q⊥| = √(1 − s²). Hence
   |t − s| ≤ η + r √(1 − s²), where η ≥ |X·e| = |x̂·X − 1| and r ≥ |e|.
3. The kernel's t̃ differs from t by at most E: 384 · lut_scale · row_scale (768 lookup-table entries, each
   rounded to at most half a step; lut_scale = max|Q_i| (c_max − c_min)/127), plus f32 accumulation terms,
   plus EPS_R · |x̂| for the f32 rotation of the query.
4. Inverting step 2: from t̃ ∈ [t_lo, t_hi], s lies between the roots
   s = (t ∓ r √(1 + r² − t²)) / (1 + r²) evaluated at t_lo − η and t_hi + η.
5. The angle floor is θ ≥ acos(s_hi) − 1e-12.

Numerical assumptions. These are stated and audited, not proved for the hardware:

- The f32 rotation (two rounds of signed permutation and an 8-stage 256-block Hadamard with an exact 1/16
  scale) is within EPS_R = 34 u₃₂ ≈ 2.0e-6 of the exact rotation, relative to the input norm.
- The kernel's integer accumulation is exact, and its f32 combination has at most 8 roundings.
- r and η are computed per row from the decoded codeword against the f32 rotation, inflated by EPS_R, the
  deviation of |x| from 1, and 1e-7. A further 1e-3 · r covers |Q| and |X| not being exactly 1. This term was
  added after the first audit found 2 violations in 40,320 row checks, both on a query's own span with
  s = 1.00000004 (attempt record `results/attempts/s3-fb-quick-a001-bound-violation.json`).

Certificate class: **Certified under stated numerical assumptions**. It is not hardware-certified.

## The frontier

The kernel's top-K′ returns rows with t̃ ≥ τ (its K′th score), and every row it did not return has t̃ ≤ τ.
One floor θ₀ = acos(s_hi(τ, τ + E_max; r_max, η_max)) then holds for every unreturned row, and the
structural part of the route bound applies unchanged: an unreturned occurrence at structural distance d is
excluded when F(d e, m*, θ₀) > U. `fb_frontier` evaluates the returned rows exactly, so U comes from
them. Unreturned rows are excluded wholesale or resolved best-first with their exact angle. `fb_ta` uses the
same floor as the semantic stream's frontier inside the incremental structural ball.

## Audits (quick set, seed 31)

| population | rows | row checks | violations | median s-interval width | kernel error / bound (max) |
|---|---|---|---|---|---|
| bin8191 diffuse | 8,191 | 32,764 | 0 | 0.325 | 0.071 |
| bin8191 clustered | 8,191 | 32,764 | 0 | 0.318 | 0.058 |
| GF02 spans (w32) | 5,040 | 20,160 | 0 | 0.312 | 0.058 |
| GF02 spans (w512) | 5,040 | 20,160 | 0 | 0.315 | 0.059 |
| FOX (GF01 foxglove) | 15,932 | 63,728 | 0 | 0.342 | 0.075 |

FOX live payload identity: the kernel scores from the 8 live First Breath payloads
(`export/FOX/fb/g0..g7.phxq1`, opened read-only) equal the GF07 re-encoding of the raw admitted vectors
bit-for-bit on 63,728 of 63,728 rows compared. The first comparison encoded normalised vectors and matched
46,613 of 63,728 rows, because the live payloads were encoded from the raw vectors. That run is kept as an
attempt.

The interval is wide: a 4-bit codeword's residual is r ≈ 0.12–0.14, so s is known only to about ±0.16. The
worst-case lookup-table term is loose: observed error is 6–8 % of the bound. The frontier therefore excludes
only when the structural part alone nearly excludes.
