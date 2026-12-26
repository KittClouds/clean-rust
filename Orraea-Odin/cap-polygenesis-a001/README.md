# CAP-POLYGENESIS-a001 · Reference Scientific Branch

**Campaign:** `CAP-POLYGENESIS-a001` (Prescribed Reference Branch)  
**Scientific Lead:** Luz · **Engineering Lead:** Hildi  
**Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Sibling Independent Open Branch:** [cap-hildi-ex-nihilo-a001/](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-hildi-ex-nihilo-a001/README.md)

## 1. Mission & Scope

Execute the complete CAP Polygenesis scientific plan across all five prescribed CAP branches (`CAP-POLY`, `CAP-TOPO`, `CAP-SUSCEPT`, `CAP-CUSTOS`, `CAP-METRON`), mandatory apparatus repairs, 27 expanded habitats (`H00`–`H26`), 15 mandatory causal preflight gates, independent Python parity & audit oracle, and a **600-second 5-phase native Odin Reference Reactor** (`8` parallel workers, `50,676` trials, `85,079,449` observations, `0` conservation drifts).

## 2. Live Donor Inheritance & Custody

- **Live frozen donors invoked at runtime (zero modifications):**
  - [credit/src/crd_kernels.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/credit/src/crd_kernels.odin) — `43,257,677` live calls (`crd_clamp`, `crd_bitlen_u64`).
  - [cbwa-v2/src/continuation_envelope.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/cbwa-v2/src/continuation_envelope.odin) — live `seal_generation_envelope`, `verify_gen_chain_handoff`, `reconstitute_from_sealed_generation` (`8/8` continuation parity in Phase IV + Preflight G08, `2,256 B`–`2,490 B` serialized).
  - [cap-frozen/src/](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-frozen/src/cap_scenarios.odin) — live S1–S6 baseline calibration (`S1_un=0`, `S2_births=0`, `S3_un=1760`, `S5_p2=272`, `S6_p3=140`).
- **Missing Donor Disclosure (CAP V4):** Pylara's CAP V4 dual-pool implementation was searched on disk and in the ORRÆNIX R02 archive and does not exist as an executable file; dual-pool cooperative discovery (`CAP-POLY`) was implemented cleanly from first principles in [poly_kernels.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/src/poly_kernels.odin).
- **Custody Verification:** `129 / 129` protected donor files across 10 frozen roots verified unchanged (`0` modified, `0` missing, `0` added) in [CUSTODY-BASELINE.json](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/CUSTODY-BASELINE.json) and [ORACLE-VERIFY.json](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/ORACLE-VERIFY.json).

## 3. Source & Artifact Layout

- **Source (`src/`):** [poly_types.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/src/poly_types.odin), [poly_worlds.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/src/poly_worlds.odin), [poly_kernels.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/src/poly_kernels.odin), [poly_preflight.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/src/poly_preflight.odin), [poly_reactor.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/src/poly_reactor.odin) (`0` floats, `0` `do`, `0` scenario leaks).
- **Build & Oracle:** [build.ps1](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/build.ps1), [verify_polygenesis.py](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/oracles/verify_polygenesis.py), 6 bit-exact Native/Python world fixtures in `fixtures/`.
- **Raw Receipts & Measurements:** [PREFLIGHT-RECEIPT.json](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/PREFLIGHT-RECEIPT.json), [RUNTIME-ACCOUNTING.json](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/RUNTIME-ACCOUNTING.json), [MEMORY-ACCOUNTING.json](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/MEMORY-ACCOUNTING.json), [FROZEN-CANDIDATES.json](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/FROZEN-CANDIDATES.json), [RAW-POPULATION.csv](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/RAW-POPULATION.csv), [HOLDOUT-RESULTS.csv](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/HOLDOUT-RESULTS.csv), [PAIRED-ABLATIONS.csv](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/PAIRED-ABLATIONS.csv), [ORACLE-VERIFY.json](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/ORACLE-VERIFY.json).
- **Reports:** [RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/RESULTS.md), [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/NEGATIVE-RESULTS.md), [DISCOVERIES.md](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/DISCOVERIES.md), [MATHEMATICAL-DERIVATIONS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/MATHEMATICAL-DERIVATIONS.md), [HILLCLIMB-GENEALOGY.md](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/HILLCLIMB-GENEALOGY.md), [INSPECTION-AND-CLEANUP.md](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/INSPECTION-AND-CLEANUP.md), [CONTINUATION-HANDOVER.md](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/CONTINUATION-HANDOVER.md).

## 4. Exact Reproduction Commands

```powershell
# 1. Build (zero-float, strict -vet -warnings-as-errors)
& "C:\code land\clean-rust\Orraea-Odin\cap-polygenesis-a001\build.ps1"

# 2. Run 15 mandatory causal preflight gates
& "C:\orraea-odin-target\cap-polygenesis-a001\cap_polygenesis_a001.exe" --mode=preflight

# 3. Execute 600-second 5-phase Reference Reactor
& "C:\orraea-odin-target\cap-polygenesis-a001\cap_polygenesis_a001.exe" --mode=reactor --seconds=600

# 4. Run independent Python parity, conservation & custody oracle
python "C:\code land\clean-rust\Orraea-Odin\cap-polygenesis-a001\oracles\verify_polygenesis.py" --mode=full --out-json="C:\code land\clean-rust\Orraea-Odin\cap-polygenesis-a001\ORACLE-VERIFY.json"
```
