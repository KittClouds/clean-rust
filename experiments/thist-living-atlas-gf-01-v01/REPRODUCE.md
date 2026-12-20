# Reproducing THIST GF-01

The scripts read the First Breath stores read-only and write working data to `D:\thist-living-atlas-gf-01-v01-data\` (outside the repository). Python is run isolated; numpy only.

```powershell
python -I -B scripts/t00_extract.py
python -I -B scripts/t00_queries.py
```

Build the Rust instrument (standalone workspace, offline):

```powershell
$env:CARGO_TARGET_DIR = "C:/thist-gf01-target"; cargo build --release --offline -j 4 --manifest-path crates/thist-atlas/Cargo.toml
```

```powershell
cargo test --release --offline --manifest-path crates/thist-atlas/Cargo.toml
```

Embed the query titles once through the live encoder pipe. This needs the R03 encoder running; it does not modify it.

```powershell
C:/thist-gf01-target/release/embed_queries.exe orraenix-r03-first-breath-v01 dfc27a77c95d1d329cb432fe04f8de45e261506969755900a581cd66d43f598a D:/thist-living-atlas-gf-01-v01-data/queries.json D:/thist-living-atlas-gf-01-v01-data
```

Fit and evaluate. `heldout` must be run only once per lock.

```powershell
python -I -B scripts/t01_fit.py; python -I -B scripts/t01_refit_b6.py
```

```powershell
python -I -B scripts/t01_evaluate.py grid; python -I -B scripts/t01_evaluate.py select; python -I -B scripts/t01_evaluate.py heldout; python -I -B scripts/t01_evaluate.py shift
```

```powershell
python -I -B scripts/t01_anatomy.py; python -I -B scripts/t02_tables.py; python -I -B scripts/t99_manifest.py
```

Expected digests of the frozen inputs are in `manifests/THIST-GF01-DATA-MANIFEST-V01.json`. Latency figures depend on host load. Ranking metrics and certificate audits are deterministic (seed 20261213).
