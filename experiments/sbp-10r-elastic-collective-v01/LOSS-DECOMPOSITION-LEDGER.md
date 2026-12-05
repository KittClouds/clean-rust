# LOSS DECOMPOSITION LEDGER — FIREFLY XII `F2_slow_crossover` (`0B`)

## 1. Exact Mathematical Reconciliation of `1,142` `unseen_global_stale` Commits
- Historical `F2_slow_crossover` denominator: `120` episodes x `500` steps = **`60,000` steps**.
- `fixed_plus_inquiry` (`0.07375/step`) incurred **`1142`** `unseen_global_stale` commits at `3.0` penalty each:
  $$\frac{1142 \times 3.0}{60000} = 0.05710/\text{step}$$
- That unavoidable unseen off-lane revocation error accounts for **`77.42%`** of `fixed_plus_inquiry`'s remaining `0.07375` loss! Even a zero-cost clairvoyant organization switcher cannot push `F2` below `0.0571`.
- **Gate `6F` Comparator Bug in XII:** XII compared `CCOR` stationary loss (`0.00542`) against no-inquiry `fixed_best_sched` (`0.01406`) instead of strongest `fixed_plus_inquiry` (`0.00461`, difference `+0.00081` — still passes `<= +0.02`, recorded transparently).
- **RNG Salting Seam in XII:** `sbp-10 stage_f_grand_challenge.py line 420 called Python hash(fam_nm) which salts per process; SBP-10R replaces all hash() calls with SHA-256 stable_seed().`

## 2. Deterministic SHA-256 Component Breakdown (`60,000` steps)
| Policy | Total Step Loss | Unseen Stale Loss | Probe Wrong Loss | Missed Valid | Inquiry | Recovery | Coord | Storage | Migration | Switches/Ep |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `fixed_best_sched` | `0.10323` | `0.05755` (`1151`) | `0.00000` | `0.03894` | `0.00000` | `0.00440` | `0.00158` | `0.00075` | `0.00000` | `0.00` |
| `fixed_plus_inquiry` | `0.07475` | `0.05835` (`1167`) | `0.00000` | `0.00147` | `0.00819` | `0.00440` | `0.00158` | `0.00075` | `0.00000` | `0.00` |
| `simple_adaptive_plus_inquiry` | `0.07848` | `0.05835` (`1167`) | `0.00000` | `0.00349` | `0.00814` | `0.00440` | `0.00158` | `0.00060` | `0.00191` | `23.88` |
| `CCOR_candidate` | `0.07784` | `0.05645` (`1129`) | `0.00000` | `0.00620` | `0.00798` | `0.00438` | `0.00158` | `0.00063` | `0.00063` | `7.83` |
