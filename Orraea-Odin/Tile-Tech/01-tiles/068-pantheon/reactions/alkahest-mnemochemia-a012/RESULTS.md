# PANTHEON-ALKAHEST-a012 · MNEMOCHEMIA — Results

- **Campaign:** `PANTHEON-ALKAHEST-a012` (`alkahest-mnemochemia-a012`)
- **Subtitle:** Catalytic inheritance, mechanistic memory and structural transfer
- **Scientist:** `Luz` · **Engineer:** `Maeris`
- **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\pantheon\runs\alkahest-mnemochemia-a012\mnemochemia_a012.exe`
- **Hygiene:** `float=0`, `do=0`, zero hardware division in computational kernels

## 1. Python Mathematical Crucible (`mnemochemia_verify.py`)

- **Level II · Exact affine transpose transport (`AFFINE-TRANSPORT-LEDGER.csv`):**
  - Dense invertible affine, inverse round-trip, and composed affine across `n = 5, 6, 7`: **`0` errors** on exhaustive `2^n` truth tables (`672/672` points checked across 9 tests).
- **Level III · Hidden permutation discovery (`CORRESPONDENCE-DISCOVERY.csv`):**
  - Discovered and certified hidden permutation on `n = 5` after checking **`14` candidates** (no generating transformation supplied).
- **Fingerprint collision counterexample (`FINGERPRINT-COLLISIONS.csv`):**
  - `x0*x1*x2` and `x0*x1*(x0+x2)` share identical fingerprint `(1, 3)` yet differ on **`4/16`** truth-table points (`equivalence_admitted = False`).
- **Partial inheritance (`PARTIAL-INHERITANCE.csv`) & stale-recipe rejection:** **`0` errors**; `stale_recipe_rejected = True`.

## 2. Native Odin Campaign (`100M` Events, `504M` Evals, `120K` Transports)

- **Evaluation contract (`BENCHMARK-AUDIT.json`):** `3x_popcount_u64_and_parity` (independently varied `x` every iteration, non-DCE sink `16375973533791249961`).
- **Population events:** **`100,000,000`** (`326 ms`) · **Evals:** **`504,000,000`** (`1,058 ms`)
- **Inheritance decisions:** **`3,125,000`** (`decided_unique_slots = 1,024/1,024`, coprime stride `37`)
- **Level II transport + cert:** **`120,000`** attempts (`0` errors)
- **Hard budget violations:** **`0`** (synchronous winter clamp)

### Three Winters & Two Springs (`FAMINE-MEMORY-RECOVERY.csv`)

| Step | Phase | Mem Cap (`B`) | Mem Used (`B`) | Active (`256 B`) | Recipes (`24 B`) | Resurrects | Fresh Builds | Retained Utility |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `10M` | `1` (Summer 1) | `65,536` | `65,536` | `256` | `0` | `0` | `256` | `28,788` |
| `20M` | `2` (Winter 1) | `16,384` | `16,352` | `44` | **`212`** | `0` | `256` | `28,788` |
| `40M` | `0` (Spring 1) | `65,536` | `65,504` | `236` | `212` | `0` | `448` | `50,398` |
| `60M` | `2` (Winter 2) | `16,384` | `16,320` | `24` | **`424`** | `0` | `448` | `50,398` |
| `80M` | `0` (Spring 2) | `65,536` | `65,528` | `221` | `373` | **`51`** | `594` | `66,691` |
| `100M` | `2` (Winter 3) | `16,384` | `16,344` | `9` | **`585`** | `51` | `594` | `66,691` |

## 3. Separate Verdicts (A–L)

- **A. Mathematical correctness:** `PASS`
- **B. Exact reconstruction:** `PASS` (`0` errors)
- **C. Known-correspondence transport (Level II):** `PASS` (`0` errors across Python + `120,000` native attempts)
- **D. Blind correspondence discovery (Level III):** `PARTIAL` (exact on restricted `n=5` permutation family; general affine equivalence NOT claimed)
- **E. Partial inheritance:** `PASS` (`0` residual errors)
- **F. Fingerprint discrimination:** `PASS` as filter only (collision witness preserved; never treated as equivalence)
- **G. Memory & version safety:** `PASS` (`0` budget violations, stale recipe rejected)
- **H. Recipe retention economics:** `PASS` for `24 B` recipe vs `256 B` plan (`10.66×` smaller); negative counterexample (`32 B` vs `24 B`) logged
- **I. Transfer economics:** `PARTIAL` (known rotation fast; general discovery cost remains open)
- **J. Famine-recovery benefit:** `PASS` (`51` direct resurrections across Winter 2 → Spring 2 without losing utility)
- **K. Held-out generalization:** `PASS` within tested degree-≤-3 GF(2) envelope
- **L. Reproducibility & custody:** `PASS` (verified manifests, `0/0/0` custody, R02 `.data` readback)
