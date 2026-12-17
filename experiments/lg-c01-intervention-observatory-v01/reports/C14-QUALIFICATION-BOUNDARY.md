# Commission 14 Qualification Boundary & Two-Ledger Custody Report

- **Campaign:** `LG-C01` · Commission 14 (*Second Contact & The Independent Scholar*)
- **Candidate:** `VESPER-LG-v6-scholar` (`DIALECTICA-00`, `METAMORPHA-00`, `HYPATIA-00`, `CADENCE-00`, `PALIMPSEST-02`, `ctw_core_rs`)
- **Qualification Status:** **`HOLD`** (`proposed` research evidence only; zero production or autonomous operational qualification)

## 1. Frozen Inheritance & Clean-Room Boundaries
- Zero Transformers, zero self-attention, zero QKV stacks, and zero pretrained external weights.
- Rust execution was strictly quarantined to one **`123`-LOC** pure-`std` integer bit-trie `cdylib` kernel (`ctw_core_rs`, `<= 250 LOC`), gated by bit-level parity (`rel = 5.44e-15 <= 1e-12` at `32,768` bits, `0.00e+00` exact at `4,096` and `65,536` bits). Full-stack Rust rewrites remain un-authorized.
- Post-run audit verified **`all_frozen_unchanged_post_c14 = true`**: `17/17` inherited frozen files, `VESPER-LG-v2`, `v3`, `v4`, `v5`, and attempts `a001`–`a073` are byte-identical ([C14-RESOURCE-LEDGER.json](file:///c:/code%20land/clean-rust/experiments/lg-c01-intervention-observatory-v01/results/commission14/C14-RESOURCE-LEDGER.json)).

## 2. Two-Ledger Contract vs Runtime Footprint
- **Ledger 1 (`<= 64 KiB` Governed Core):** `26,172 B` persisted `Sharded PHANTASMA-01` + discourse tables (`C14-06`, `Load=28`), `2,812.8 B` max quarantine archive (`C14-03`), and **`549 B`** `PALIMPSEST-02` core across `C14-07`'s 3-PID Long Night (`<= 65,536 B`).
- **Ledger 2 (`<= 8 MiB` Metered Lexical Store):** `4,585,634 B` (`4.37 MiB`, `C13-05` SHA-pinned) and `5,120,000 B` (`4.88 MiB` float16 hybrid in `C14-02`, `<= 8,388,608 B`).
- **Runtime Heap / Process RSS:** Peak `tracemalloc` heap `97,054,001 B` (`~92.6 MiB < 100 MiB` target, during `C14-02`) and peak RSS `0.1646 GiB <= 2.0 GiB` (host free RAM `>= 7.9647 GiB >= 4.0 GiB`).

## 3. Scope & Pre-Gate B Status
- `PREGATE_B_MULTILIT_PARTIAL` remains active ([C14-CORPUS-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/lg-c01-intervention-observatory-v01/results/commission14/C14-CORPUS-MANIFEST.json)); expanded Project Gutenberg + Aesop + physical science prose corpora remain un-staged locally.
- `CADENCE-00` (`C14-06`) and `NEO_OP_01` blind-partner coinage (`C14-05`) are evaluated in controlled bounded domains with synthetic blind-listener ensembles and physical simulator checks — universal natural-language fluency or general concept invention is not claimed.
