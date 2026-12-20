# Commission 13 Qualification Boundary & Two-Ledger Custody Accounting

- **Campaign:** `LG-C01` · Commission 13 (*First Contact*)
- **Candidate:** `VESPER-LG-v5-contact` (`PALIMPSEST-01` + `ANAMNESIS-00` + `ECHO-00` + `PHANTASMA-01` + `SEMAPHORA-01` + `SOMNIUM-01`)
- **Qualification Status:** **`HOLD`** (`proposed` experimental research evidence only; zero production or autonomous operational authorization)

## 1. Frozen Preservation & Clean-Room Status
- Strictly CPU-only Python `3.13.15` + NumPy `2.5.3` (zero Transformers, zero self-attention, zero QKV, zero pretrained external weights).
- `Rust 1.96.0` remains deferred and unexecuted pending owner review of `C13-08` profiler results.
- Post-run digest audit confirmed **all `17/17` inherited frozen digests, `VESPER-LG-v2`, `VESPER-LG-v3`, `VESPER-LG-v4`, `25/25` `PreGate-A` checksums, and `a001`–`a064` receipts byte-identical** ([C13-RESOURCE-LEDGER.json](file:///c:/code%20land/clean-rust/experiments/lg-c01-intervention-observatory-v01/results/commission13/C13-RESOURCE-LEDGER.json)).

## 2. Two-Ledger On-Disk Contract vs. Runtime Memory
- **Ledger 1 (`<= 64 KiB` Governed Core):** `2,812.8 B` mean across `C13-02` policies (`<= 2,816 B`), `18,000 B` max at `Load=32` in `C13-04` (`PHANTASMA-01` sharded workspace), and **`403 B`** governed core across `C13-07`'s 3-PID Goal-Shift Long Night (`<= 65,536 B`).
- **Ledger 2 (`<= 8 MiB` Metered Lexical Store):** **`4,585,634 B` (`4.37 MiB <= 8,388,608 B`)** on disk in `C13-05` ([C13-05-LEXICAL-STORE.json](file:///c:/code%20land/clean-rust/experiments/lg-c01-intervention-observatory-v01/results/commission13/C13-05-LEXICAL-STORE.json), `sha256: 38cc6bae697e0b96129e0ffb90ec6939e75da417334f18c4853e390f29ba5470`), storing `6,500` reopenable vocabulary items (`128 B/word` quantized RI + sparse PPMI + 64-bit token seeds).
- **Runtime Heap / Process RSS Separation:** Peak `tracemalloc` heap reached `100,806,117 B` (`~96.1 MiB`, during `C13-05` corpus construction) and peak RSS `0.1582 GiB <= 2.0 GiB` (host free RAM `>= 9.3758 GiB >= 4.0 GiB`).

## 3. Pre-Gate B Status & Scope Limitations
- **Corpus Scope:** `PREGATE_B_LITERATURE_UNSTAGED` remains active ([C13-CORPUS-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/lg-c01-intervention-observatory-v01/results/commission13/C13-CORPUS-MANIFEST.json)). Broad Project Gutenberg + Aesop + physical science corpora were not present locally; `C13-05`/`C13-06` evaluated solely PSF-2.0 Python stdlib docstrings (`534` files, `8,033` docstrings), one verified 1917 public-domain volume (`Book of Jubilees`), and controlled synthetic worlds.
- **Bifocal Coding Net Savings:** At `32 KiB` held-out chunks, explicit side-info billing made bifocal coding `0.391%`–`0.913%` larger than flat CTW; general document compression advantage is **NOT** established at `32 KiB`.
