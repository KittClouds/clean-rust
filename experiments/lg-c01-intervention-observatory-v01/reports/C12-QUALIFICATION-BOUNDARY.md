# Commission 12 Qualification Boundary & Commission 13 Preflight Spec

- **Campaign:** `LG-C01` · Commission 12 (*The Long Night & First Contact Pre-Bridge*)
- **Candidate:** `VESPER-LG-v4-experimental` / `PALIMPSEST-00`
- **Qualification Status:** **`HOLD`** (`proposed` research evidence only; zero production or autonomous field authority)

## 1. Established Preservation & Boundaries
- All `17/17` inherited frozen digests (`VESPER-LG-v1.0-frozen`, `CHLADNI-02`, `AMPHORA-00`, `TERRA-01`, `VELARI` baselines), `VESPER-LG-v2`, `VESPER-LG-v3`, and attempts `a001`–`a055` remained **byte-identical** before and after Commission 12 ([C12-RESOURCE-LEDGER.json](file:///c:/code%20land/clean-rust/experiments/lg-c01-intervention-observatory-v01/results/commission12/C12-RESOURCE-LEDGER.json)).
- OS subprocess severance (`a061`, `a063`) passed strictly via single `.json` archive files `<= 65,536 B` (`6,262 B` main archive; `[736, 811, 812] B` across 3 generations) with verified SHA-256 checksums and distinct OS PIDs (`40152 -> [4384, 37084, 20908, 8724, 38568]`).
- **64 KiB Boundary Honesty:** The `<= 65,536 B` ceiling applies strictly to the persistent cross-session archive on disk; Python runtime heap peaks reached `7,664,033 B` (`~7.31 MiB`) and RSS `0.0406 GiB`, reported separately in `C12-RESOURCE-LEDGER.json`.

## 2. Out-of-Scope / Held Items (Explicit Stops)
- **Commission 13 (`First Contact`):** Not executed here. Requires separate Owner GO and staged verified public-domain corpora.
- **Local Public-Domain Corpus Readiness (`C12-08` Audit):** `LOCAL_PUBLIC_DOMAIN_STAGING_REQUIRED`. Only `D:\Book of Jubilees - en - The Book of Jubilees, trans. R. H. Charles. London [1917].txt` (`1917` public domain) was located locally; copyrighted modern novels under `d:\1Download` are explicitly excluded. Project Gutenberg fiction, Aesop's Fables, and historical physical-science treatises remain to be staged under a verified SHA-256 manifest.
- **Proposed C13 Two-Ledger Lexical Contract Spec:**
  - Ledger 1 (`PALIMPSEST` Core): `<= 65,536 B` (`HumbleThermalBelief`, `LITHOS` obligations, `SEMAPHORA` grounded bridges, pruned `CTW`, witness anchors).
  - Ledger 2 (`Lexical Store`): `<= 8 MiB` (`8,388,608 B`) serialized on disk (64-bit deterministic token seeds `V * 8 B`, e.g., `160,000 B` at `V=20k`, plus quantized accumulators — recommending `V <= 14,000` for `512 B/word` packed `uint4`/`RI`/`PPMI` under `8 MiB`).
- **Native Code / Hardware:** `Rust 1.96.0`, SIMD, and GPU acceleration remain **`HOLD`** pending real Commission 13 corpus profiling.
