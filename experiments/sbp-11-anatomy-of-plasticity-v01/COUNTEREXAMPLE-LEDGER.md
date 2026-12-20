# COUNTEREXAMPLE LEDGER (`17` Verified Operational Cases)

| ID | Phenomenon | Observed Evidence |
|---|---|---|
| `CE-01` | **Memorization sufficient on seen inputs, fails novel composition** | `Stage A1` & `E6_2` vs `E2`: `exact_lookup` hits `1.0000` on repeated `E6_2`, collapses to `0.5000` on disjoint `E2` queries. |
| `CE-02` | **Identical selector vs updated weights under Moore equivalence** | `Stage A2/A5`: Fixed `BANK` selector and explicit weight updater `WT_P` collapse to identical `3`-class Moore quotient (`0` violations). |
| `CE-03` | **Underdetermined support rank sets exact accuracy ceiling** | `Stage A3` `d=4, r=2`: `N_compat=4`, `P_det=0.2500`, `optimal_expected_accuracy=0.6250` full uniform (`0.6000` nonzero). |
| `CE-04` | **Public twins cap expected accuracy at 0.50** | `Stage E5_1_public_twins`: rank-2 subspace makes `w0, w1` indistinguishable (`BA=0.5000` for both `incremental_gf2_p` and `fixed_hypothesis_bank`). |
| `CE-05` | **Representable solution unreachable by permitted update rule** | `Stage A4 positive_only`: target `-2` is representable in `{-2..+2}` yet unreachable (`T=0..4` stays `[0,1,2]`). |
| `CE-06` | **Partial erasure suppresses old behavior without acquiring new map** | `Stage A6` (`OLD:0,NEW:0,PROT:1`) and historical `DH-04` (`31.52% -> 38.19%`, old `61.81%`). |
| `CE-07` | **Cross-coordinate state exchange incompatibility breaks naive transplant** | `Stage B`: valid matched same-coordinate swaps follow donor (`1.0000`), whereas recipient target accuracy falls (`0.4944` GF(2), `0.0000` polarity). |
| `CE-08` | **Zero-contribution ablation vs freeze-after-acquisition measure different things** | `Stage B`: at `K=16`, `freeze_ref = 1.0000` (continued updating unnecessary post-acquisition), while `disable = 0.5000` (`reset = 0.5000`) proves state reliance. |
| `CE-09` | **Zero query-label leakage prevents in-flight evaluation memorization** | `Stage E2`: `frozen_p_with_context` retains `16` support examples yet receives no query labels -> `0.5000` BA. |
| `CE-10` | **Zero-decay S=sum z z^T erases temporal order & input signs** | `Stage D`: at `lambda=1.0`, `D2_temporal_order` drops to `0.5000`; across all `lambda`, `D3_signed_binding` stays `~0.50` while `signed_FW`/`norm_LMS` hit `1.0000`. |
| `CE-11` | **Equal Frobenius norm ||S||_F = 1 produces opposite outputs** | `Stage D Witness`: `S1=e1 e1^T` gives `+1.0`, `S2=e2 e2^T` gives `-1.0` despite identical Frobenius norm `1.0`. |
| `CE-12` | **Feedback corruption, duplicates & stale generations break unguarded learners** | `Stage C3 d8_K16_stale4` (`unfilt_LMS=1.1765` vs `rls=0.0000`) and unflagged `corrupt4` (`RLS=1.0687`, `E5_3=0.4355`). |
| `CE-13` | **Exact fixed solver ties plastic candidate making Gate D unattainable** | `Stage E2`: `fixed_hypothesis_bank` reaches `1.0000` BA tying `incremental_gf2_p` (`Gate D_vs_bank=False`, valid ceiling tie). |
| `CE-14` | **Plastic updating harms non-plastic stationary tasks if unguarded** | `SBP-01` stale/corrupt regressions & `E2` real-valued `rls_ridge` scoring `0.4659` (< `0.50` chance default). |
| `CE-15` | **Event-local vs continued-update trajectories differ sharply** | `Stage B`: freezing `GF(2)` after `8` partial support yields `0.5281` vs continuing to `16` gives `1.0000` (`+0.4719`). |
| `CE-16` | **Min/worst family behavior differs from pooled averages across input structures** | `Stage E2`: `simple_mistake_flip` hits `1.0000` on `F2` basis yet `0.3364` min ep -> `df=4` CI `[-0.0344, +0.5202]` fails `Gate D_ord` despite `+0.2429` mean! |
| `CE-17` | **Memory & compute budget difference separates behaviorally identical exact solvers** | `Stage E2`: `incremental_gf2_p` (`1120 B` peak) vs `fixed_hypothesis_bank` (`3696 B` peak) achieve identical `1.0000` BA. |
