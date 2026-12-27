# `MNEMOGENESIS-A002` · Targeted Investigation Results (Addressing Luz & Lacey Audit)

- **Campaign / Attempt:** `mnemogenesis-v01` / `mnemogenesis-a002`
- **Standing:** `proposed` · **Qualification:** **`HOLD`** · **Review:** `ai_only_self_audit`
- **Lean 4 Stage S02:** [lean/Mnemogenesis_S02.lean](lean/Mnemogenesis_S02.lean) (`source_sha256 = e7ce60e2b00707db6319a1351da52457fe50ee60cce9f707becc14793a0d8e3e`): **`8 / 8` `proved`** (`Lean kernel` + `con-leche`, standard axioms only): `migrate_affine_right_slot`, `migrate_affine_left_slot`, `unmigrated_right_slot_breaks`, `migrate_quad_1_to_3_composed`, `migration_composition_conserves`, `erotesis_d2_affine_zero`, `erotesis_d2_quad_nonzero`, `inductive_bias_tax_decomposition`.
- **Native Verification:** `STATIC_SCAN_A002 0/0/0/0`; `1/1` Odin test (`735.8 ms`, `0` leaks); dual-run bit-exact JSON SHA-256 `761db175e9f90ac12460fc2fe1ebae043f96627efc4db845a4fa35a7c1870ce6`; `origin_root = 0x72facea14244a14a`; **`MNEMOGENESIS_A002_ORACLE_OK = true`**.

---

## I1 · The Changing-Coordinate Problem (`G(x; θ) = G'(x; φ(θ))`)

| Test Case | Outcome | Details |
| :--- | :---: | :--- |
| **Control A · Frozen `a001` Unmigrated (`2x+3, 4x+3 → 5x+7`)** | **BUG REPRODUCED** | `f1 = false`, `f2 = false` — both old tickets silently corrupted into `2x+0` & `4x+0` (confirming Luz's exact source finding!) |
| **B1 · Right-Slot Lift (`2x+3, 4x+3 → 5x+7`)** | **`3 / 3` exact** | `2` tickets migrated & exhaustively verified over `D3_BIT6` |
| **B2 · Left-Slot Lift + Index Shift (`3x+1, 3x+5 → 7x+2`)** | **`3 / 3` exact** | Old `PARAM(0)=b` shifted cleanly to `PARAM(1)`, `a0=3` filled `PARAM(0)` (`2` migrated) |
| **B3 · 3-Stage Quadratic Lift (`1 → 2 → 3` params)** | **`4 / 4` exact** | `5` total migrations across `2` sequential generalizations (`0` errors) |
| **B4 · Poisoned-$\phi$ Negative Control** | **ROLLED BACK** | Deliberate `+1` corruption in $\phi(\theta)$ tripped exhaustive gate → atomic rollback, **`2 / 2` old worlds intact** |

---

## I2 · Full-Payload Crystal Seal Boundary Audit

- **Control A · Frozen `a001` Partial Digest (`mn1.mn_seal_cbwa_crystal`):** **`0 / 3` body tampers caught** (AST opcode flip, ticket param flip, and juvenile AST flip all produced the identical `a001` digest — confirming Luz's finding!).
- **Repair B · `a002` Full-Payload `CBWA v2.5` SHA-256 (`mn2_seal_full_crystal`):** **`6 / 6` (`100%`) caught**:
  1. Envelope field tamper (`Digest_Mismatch`), 2. Forged parent (`Broken_Gen_Chain`), 3. 1-bit AST opcode flip, 4. 1-bit AST constant flip, 5. 1-bit ticket parameter flip, 6. 1-bit juvenile AST flip.

---

## I3 · Inductive-Bias Tax Decomposition ($\mathcal{B} = C_{\text{recruit}} + C_{\text{reject}} - \Delta C_{\text{solve}}$) & EROTESIS

| Organism | Exact | Child Recall | Probes (`Δ` vs Virgin) | Total Ops | $C_{\text{recruit}}$ | $C_{\text{reject}}$ | $C_{\text{solve}}$ | $\Delta C_{\text{solve}}$ | $\mathcal{B}$ | Exact Decomp? | Wall (`µs`*) |
| :--- | ---: | ---: | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :---: | ---: |
| `O0_Virgin` | 24/24 | 0/8 | 288 | 110,386 | 0 | 0 | 110,386 | 0 | `+0` | `true` | ~195k |
| `O1_Archivist` | 24/24 | 0/8 | 288 (`0.0%`) | 110,770 | 0 | 384 | 110,386 | 0 | `+384` | `true` | ~197k |
| `O2_Scholar` | 24/24 | **8/8** | 288 (`0.0%`) | 117,207 | 0 | 21,930 | 95,277 | 15,109 | **`+6,821`** | `true` | ~190k–207k |
| `O3_Apprentice` | 24/24 | **8/8** | 171 (`-40.6%`) | 8,428 | 0 | 40 | 8,388 | 101,998 | **`-101,958`** | `true` | ~12.1k–13.7k |
| **`O4_Erotesis_Apprentice`** | **24/24** | **8/8** | **163 (`-43.4%`)** | **1,673** | **114** | **6** | **1,553** | **108,833** | **`-108,713`** | **`true`** | **~3.3k–3.7k** |

*\*Wall-clock timings are informational only (non-quiet-host session, not qualified speedups).*
- **`O4_Erotesis_Apprentice`** uses the Lean-proved $d_2 = y(2) - 2y(1) + y(0)$ algebraic discriminator to route directly to the single compatible family, cutting rejection ops `21,930 → 40 → 6`, slashing total ops **`5.04×` below `O3_Apprentice`** and **`66.0×` below `O0_Virgin`** (`70.1×` below `O2_Scholar`), and trimming probes further to `163` (`-43.4%`).

---

## I4 · Complete Lifecycle Break-Even Speculative Promotion & Eviction

- **Productive Family:** Starts `SPECULATIVE` (`tier = 1`) after World #2 (`net = -140`), promotes to `CRYSTALLIZED` (`tier = 2`) at exact break-even **World #3** (`net > 0`, final `net = +1,588`).
- **Dead-End Family:** Starts `SPECULATIVE`, never repays over 6 idle ticks, cleanly **rent-evicted** while materializing **`2 / 2` worlds back into archival slots (`0` forgetting)**.

---

## I5 · Autonomous Non-Degenerate Compositional Discovery (Zero Hardcoded `aff+xor`)

- Tested all `4` ordered pairs of `{G_affine, G_xor_shift}` with zero hardcoded solver-enum checks:
  - Autonomously detected **`1` involution** (`XOR-Shift`: $G(G(x;k,0);k,0) = x$),
  - Autonomously rejected **`Affine o Affine`** as algebraically closed/redundant (`redundant_rejected = 1`),
  - Autonomously discovered **`Affine o XOR-Shift`** as non-degenerate (`novel_discovered = 1`),
  - Solved **`6 / 6` unseen composed worlds** blindly using ONLY the discovered pair.
