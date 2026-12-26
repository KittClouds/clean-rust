# HOLO · `holo-omega-v2` Results

- **Campaign:** `holo-omega-v2` (ORRÆNIX R02 campaign `ginger-kitsune-odin-lab-v01`)
- **Parent:** `holo-a001` (preserved untouched)
- **Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## Hygiene & Reproducibility

- Static hygiene: `HOLO_V2_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0`.
- Binary: `448,000` B, SHA-256 `1b5f86d9be581eb7f8172b0be3de96bda59813eb991a3795268a0c2ceb1a1e43`.
- Dual-pass determinism: `HOLO_V2_DET_OK`, `HOLO-V2-RECEIPT.json` SHA-256 `0f0335444120bede4c6960ba7f7296374c0f0b66fafd6b55dc029c754a0c1b7b` identical across both passes.

## Verified `Ω01`–`Ω06` Outcomes

- **`Ω01` Adaptive Memory Ecology:** workload routing `[0, 1, 2]` (`1D_i32` / `HOLO-SDM16` / `HOPFIELD-EXP`) without hidden labels.
- **`Ω02` Interference-Aware Admission (`64` writes, `4` banks):** choosing `min |<M, pair>|` lowered total L2 energy `65,184 → 64,492` (`-1.06%`) while preserving `64/64` recall.
- **`Ω03` `BOUNDARY Kerdock × HOLO` (honest negative discovery!):** `24` trials, `V=32`: random binary codebooks achieved **`22/24` exact, `0` silent wrong**, whereas Kerdock subsets (2 cosets × 16 Walsh rows) hit **`10/24` exact, `14/24` SILENT WRONG** — demonstrating that pairwise coherence `1/32` does **not** protect 3-factor XOR compositions from algebraic higher-order collisions!
- **`Ω04` `CHRONOCYTE × HOLO` (`HOLD`/`WRITE` dual-timescale VdC):** after `64` distractors, uniform `k=4` forgot the anchor (`false`), while `HOLD` bank `k=8` preserved it (`true`).
- **`Ω05` Obligation-Driven Prefix Recall (`64` queries × `128` items):** 4-word prefix early-reject achieved **`64/64` exact**, reducing scanned `u64` words `131,072 → 33,572` (**`3.90×` reduction**).
- **`Ω06` Resonator Phase Frontier — `Top-8 ReLU+` Breakthrough (`0` silent wrong across every test!):**

| Regime | Baseline `ReLU+` `[exact, silent_wrong]` | **`Top-8 Sparse ReLU+`** `[exact, silent_wrong]` | Native `24`-trial time |
| --- | :---: | :---: | ---: |
| `V=64` (`262,144` triples, 24 trials) | `[20, 0]` | **`[23, 0]`** | `35.62 ms → 12.28 ms` (**`2.90×` faster**) |
| `V=96` (`884,736` triples, 24 trials) | `[18, 0]` | **`[18, 0]`** | — |
| `V=128` (`2,097,152` triples, 16 trials) | `[4, 0]` | **`[11, 0]`** (**`2.75×` recovery**) | — |
| 4-factor `V=16` (`65,536` 4-tuples, 16 trials) | **`[14, 0]`** | — | — |

## Non-Claims & Scope Limits

- AI-only self-audit (`ai_only_self_audit`); no independent human adjudication or production promotion.
- Small exploratory trial counts (`16–24` trials per cell) — report as developmental phase-frontier evidence, not universal error bounds.
