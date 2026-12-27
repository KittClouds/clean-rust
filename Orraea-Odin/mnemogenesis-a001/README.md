# `MNEMOGENESIS-A001` · Developmental & Generative Memory (Chapter I)

- **Campaign:** `mnemogenesis-v01` · **Attempt:** `mnemogenesis-a001` (`a001`)
- **Authority / Qualification / Review:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Core Footprint:** `size_of(Mn_Organism) = 2,432 B` (`<= 65,536 B` cap · `Generator_Schema = 80 B`, `Coord_Ticket_16 = 16 B`, `Juvenile_Slot_64 = 64 B`)
- **Live Frozen Donors Imported Read-Only (`0` edits):**
  - `Orraea-Odin/cbwa-v2/src` (`CBWA_ABI_V2_5` SHA-256 `Revision_Capable_Crystal`)
  - `Orraea-Odin/twintsugi-beam-a001/src` (`TwinTsugi_Array_Cell` `[8,4,4]` SEC-DED)
- **Hygiene & Determinism:** `STATIC_SCAN: float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0 truth_leak_hits=0`; `3/3` Odin unit tests PASS (`2.06 s`, `0` leaks); dual-run bit-exact JSON SHA-256 `463c7489b2ec8abd0d8d761e444fb3dcfc887e65044fc843488cb64f4806d71a`; `origin_root = 0x7c3a72b1b77a542a`; **`MNEMOGENESIS_A001_ORACLE_OK = true`**.
- **Lean 4 Formal Companion (`orraenix_lean`, Lean 4.37.1):** [lean/Mnemogenesis_S01.lean](lean/Mnemogenesis_S01.lean) (`source_sha256 = 523338c6a0958e941dcfee082c05348951d23f7b659fdcededbc7c59b59172dd`) — **`12 / 12` theorems `proved`**, `checked_by = ["Lean kernel", "con-leche"]`, `0` `sorry`, `0` custom axioms (`3.89 s`, `0.756 GB` peak RAM).

## Reproduce

```powershell
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\mnemogenesis-a001\build-mnemogenesis-a001.ps1"
```

## Layout

- `lean/Mnemogenesis_S01.lean` — 12 Lean 4 formal theorems (semantic normalization rewrites, exact 2-probe affine & 3-probe Newton quadratic uniqueness, affine composition closure, XOR-peel involution, domain-scoped pre-molt preservation).
- `src/mn_types.odin` — Zero-padding ABI types, strict blind `World_Box`, `Lifecycle_Bill`, and `Mn_Organism` (`2,432 B`).
- `src/mn_eval_norm.odin` — Pure division-free evaluator over declared domains (`D1_GF257`, `D2_INT128`, `D3_BIT6`), exact semantic normalizer (`x+x -> 2*x`, `x<<2 -> 4*x`, `(x^k)^k -> x`, const/linear folding), and Dioscuri behavioral fingerprinting.
- `src/mn_consolidate.odin` — Semantic/structural anti-unification, compositional enablement (`G_affine o G_xor_shift`), M3 parameter-inference solver synthesis + full-width falsifier gates, dual-economy MDL consolidation, pre-molt zero-forgetting exhaustive gate, `EXUVIA` slot reclamation, live `TwinTsugi` SEC-DED protection, and live `CBWA v2.5` crystal sealing.
- `src/mn_arenas.odin` — Five arenas (`A1` Forgotten Teacher Crucible, `A2` 64-World Capacity Wall, `A3` Semantic Disguise Ablation, `A4` Incompressible Negative Control, `A5` Corruption & Shift Dual-Stress).
- `cli/main.odin`, `tests/mn_test.odin`, `oracles/verify_mnemogenesis.py` — Deterministic CLI, unit test suite, and independent clean-room Python 3 oracle.
- Companion reports: [RESULTS.md](RESULTS.md) · [NEGATIVE-RESULTS.md](NEGATIVE-RESULTS.md) · [INSPECTION-AND-CLEANUP.md](INSPECTION-AND-CLEANUP.md).
