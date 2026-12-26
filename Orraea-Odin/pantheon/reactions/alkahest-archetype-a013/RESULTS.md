# PANTHEON-ALKAHEST-a013 · ARCHETYPE — Results

- **Campaign:** `PANTHEON-ALKAHEST-a013` (`alkahest-archetype-a013`)
- **Subtitle:** Selective mechanistic memory, family abstraction and catalytic heredity
- **Scientist:** `Luz` · **Engineer:** `Maeris`
- **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\pantheon\runs\alkahest-archetype-a013\archetype_a013.exe`
- **Hygiene:** `float=0`, `do=0`, zero hardware division in computational kernels

## 1. Headline Verification & Scale (`NATIVE-GATE-RECEIPT.json`)

| Metric | Result |
|---|---:|
| Native population events | **`200,000,000`** (`451 ms`) |
| Native non-DCE'd evaluations (`3x_popcount_u64_and_parity`) | **`1,000,000,000`** (`1,628 ms`, `sink=6884801261259429920`) |
| Allocation / family decisions | **`6,250,000`** (`decided_unique_slots = 1,024/1,024`, stride `37`) |
| Level II known-correspondence transports | **`120,000`** (`0` errors) |
| Blind family / rotation discoveries | **`12,000 / 12,000`** (`0` errors) |
| Hard budget violations | **`0`** |

## 2. Winter-3 Crowding Recovery: `MNEMOCHEMIA` vs. `ARCHETYPE` (`16,384 B` cap)

| Campaign | Storage Mode | Active Slots | Retained Dormant | Resurrections |
|---|---|---:|---:|---:|
| `MNEMOCHEMIA-a012` | Unconditional `24 B` recipes | `9` | `585` recipes (`14,040 B`) | `51` |
| **`ARCHETYPE-a013`** | `64 B` shared ancestors + `8 B` correspondences | **`42` (`4.67×`)** | **`445` members (`5,608 B` vs `10,680 B` indep)** | **`150` (`2.94×`)** |

At Winter 3 (`step = 200M`), `ARCHETYPE` saved **`+5,072 B`** vs. independent `24 B` recipes (`ABSTRACTION-PROMOTION.csv`) while preserving **`42`** live active catalysts (`active_utility = 4,767`, instantaneous).

## 3. Python Mathematical Crucible (`archetype_verify.py`)

- **Reclassified `a012` pair** ([MNEMOCHEMIA-CLARIFICATION.md](MNEMOCHEMIA-CLARIFICATION.md)): `x0*x1*x2` and `x0*x1*(x0+x2)` are affine-equivalent under `x2 ↦ x2 ⊕ 1` (`0` diffs after map).
- **Provably affine-inequivalent collision** (`AFFINE-COLLISION-WITNESSES.json`): `x0*x1*x2 ^ x0*x1*x3` vs `x0*x1*x2 ^ x0*x1*x3 ^ x0*x2*x3` share `(degree=3, support=4)` yet have distinct affine-invariant min weights **`[2, 4]`**.
- **Exact storage break-even** (`ANCESTRAL-MECHANISM-ATLAS.csv`): `B_anc=64, B_rec=24, B_corr=8` → `m=4` ties (`96 == 96`), **`m* = 5`** strictly wins (`104 < 120`), **`m = 4,096`** hits **`2.99×`** compression (`32,832 B` vs `98,304 B`).
- **Acquired reaction template** (`REACTION-TEMPLATE-LEDGER.csv`): discovered `rot=1`, frozen, verified exact on unseen held-out member (`0` errors).

## 4. Separate Verdicts (A–M)

- **A. Mathematical correctness:** `PASS`
- **B. Selective memory economics:** `PASS` (saves `+5,072 B` in Winter 3)
- **C. Recipe crowding recovery:** **`PASS`** (`9 → 42` active slots inside `16 KiB` winter, `4.67×` improvement)
- **D. Exact ancestral reconstruction:** `PASS` (`120,000` transports, `0` errors)
- **E. Correspondence compression:** `PASS` (`8 B` vs `24 B` recipe; `512 B` dense negative control documented)
- **F. Blind family discovery:** `PASS` on restricted cyclic-rotation family (`12,000/12,000`); general affine equivalence NOT claimed
- **G. Partial inheritance:** `PASS` (`0` residual errors)
- **H. Acquired reaction templates:** `PASS` on finite rotation grammar
- **I. Within-family held-out transfer:** `PASS` (`0` errors)
- **J. Generalization to new families:** `PARTIAL` (unrelated collision control correctly refused)
- **K. Positive lifecycle economics:** `PASS` during winters (`+5,072 B` saved); `FAIL` during empty-family summer (`-2,048 B` fixed ancestor overhead)
- **L. Resource & version safety:** `PASS` (`0` violations)
- **M. Reproducibility & custody:** `PASS` (verified manifests, `0/0/0` custody, R02 `.data` readback)
