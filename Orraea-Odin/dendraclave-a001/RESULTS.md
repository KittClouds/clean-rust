# DENDRACLAVE-A001 · Organism 01 of The Plastineer Pentad

> *The machine learns how to manufacture time.*  
> **Ancestry:** Dendra (Lacey) + Chronoclave (Violet) · Governed by `DENDRACLAVE-PREFLIGHT-V01.md` + Approved Lock #1

- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Package:** `Orraea-Odin/dendraclave-a001/` (100% standalone native bare-metal integer implementation; zero external `../../` donor imports, zero frozen-donor edits)
- **Charged Memory Footprint:** **`14,720 B`** (`22.46%` of `65,536 B` strict cap; 100% of Chronicle, Grammar, Court, and GF(2) scratch charged inside `Dendraclave_Core`)
- **Hygiene:** `STATIC_SCAN: float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` (`src/*.odin`)
- **Tests:** `2/2` Odin unit & determinism tests PASS (`4.96 ms`, **`0`** memory leaks)
- **Determinism & Oracle:** Dual-run JSON SHA-256 `7ed707230c5d4820ad42ab3987d300f9c2f7ff4e7a06833e2eeba072140abc34` · `origin_root = 0xbce48793ab4110ac` · `DENDRACLAVE_A001_ORACLE_OK = true`

---

## Six Crucibles Scorecard (`D01`–`D06` — **6/6 PASS!**)

| Crucible | Test Focus | Measured Result | Verdict |
| --- | --- | --- | :---: |
| **`D01`** | Minimum Witness, Extension Counts & Left-Kernel Negative Trap | `d=1,t=0`: `(unres=2, inv=1)`; `d=2,t=1`: `(4, 2, enum=2, repeat_unchanged=true)`; `d=3,t=2`: `(8, 4)`; `d=6,t=4`: `(4096, 1536)`; full-frame exact recovery across `d=2,3,6`; **same-rank / different-left-kernel traps** (`d=2` and `d=3`, `rank(dX)=rank(dY)=2`, `ker_L !=`): **100% rejected**; non-invertible projection passes `affine_ok` and fails `invertible_ok` | **PASS** |
| **`D02`** | Switched-Twins Counterexample & Stationary Fail-Closed Lock *(Approved Lock #1)* | Exhaustive `C(24,2)=276` `AGL(2,2)` solver: **unlinked full truth table** retains exact **`2`** families, emits ONLY forced common bit `fmask = 0b01` (`a_out == a_in`), **`0` false singletons**; **linked separator** uniquely identifies Family A (`1`) and Family B (`1`) with zero generator IDs; **inconsistent stationary trap** returns `VERDICT_CONTRADICTION (3)` with **`0` silent regimes** | **PASS** |
| **`D03`** | Generative Temporal Transfer *(Called Shot)* | Complete depth-2 + depth-3 closure (`36` unseen composite branches × `64` states): **`2,304 / 2,304` exact** (`1000 pm`); total billed ops **`1,571` vs `3,263`** (`-51.8% <= 50%` target!); full charged RAM **`528 B` vs `2,496 B`** dense 1B table (**`4.72× >= 4×`**) / `4,992 B` pair table (**`9.45×`**); Chronicle strictly unpolluted by untested hypotheses | **PASS** |
| **`D04`** | Exact Rewind, Non-Invertible Fibers & Chronicle Kernel Bits | `5/5` exact reversible rewind; non-invertible projections return exact fiber sizes `2` (`d=2,m=1`) and `4` (`d=4,m=2`) with **`0` fabricated unique predecessors**; unreachable outputs return exact fiber size **`0`**; stored Chronicle kernel bits (`1` bit / `2` bits) restore exact predecessors **explicitly credited to Chronicle**; separate scores: State `1000 pm`, Gen-Seq `500 pm` (honest collision ambiguity), Branch Provenance `1000 pm` | **PASS** |
| **`D05`** | Certified Online Epoch Forking *(Approved Lock #1, `A → B → A`)* | `2/2` isolated single-tick glitches quarantined (`0` spurious forks); unannounced `A → B` triggers certified fork after `>= 3` independent refutations (`epochs = 2`); immutable Epoch A FNV-32 checksum intact; unannounced `B → A` resurrects Epoch A (`res_id = 0`) with **`0` re-learning ops** and `1000 pm` post-return accuracy | **PASS** |
| **`D06`** | Incompressible Random Permutation *(Achilles' Heel Limit)* | Random GF(2)^6 bijection: **`affine_certified = false`** (`0` false certifications), degrades cleanly to Chronicle fallback (`64/64` exact recall), honest compression **`0.06×`** dense / **`0.12×`** pair (`< 1.00×` confirmed!) | **PASS (LIMIT)** |
