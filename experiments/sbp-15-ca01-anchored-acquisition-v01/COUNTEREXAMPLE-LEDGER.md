# COUNTEREXAMPLE LEDGER (`18 Mandatory Territories · FIREFLY XVII CA-1`)

| ID | Territory | Status | Exact Verified Receipt |
|---|---|---|---|
| `CE-01` | Acquired bridge without new target evidence (`R7_withheld_new`) | **Demonstrated** | `0/1296` identified across links `1, 2, 3`; all `6` `GL(2,2)` maps remain compatible |
| `CE-02` | Correct composite with incorrect constituent functions (`P3.1` + `P4`) | **Demonstrated** | `6480/6,480` exact composite while `6480/6,480` wrong standalone; `d=3`: `120/120` composite exact while `120/120` wrong |
| `CE-03` | Shared erroneous anchor producing mutual consistency (`P3.1`) | **Demonstrated** | All `5` wrong invertible anchors produce mutually consistent `Mhat_i Mhat_prev == Pi` across `6,480` cases |
| `CE-04` | Redundant evidence from different learners (`P3.4`) | **Demonstrated** | `23328/85,536` cross-stage pairs share identical transported direction and still leave `2` anchors |
| `CE-05` | Complete product evidence without factor identification (`P2.1`) | **Demonstrated** | `216` product triples (`6` compatible chains each): `op_ambig_defers=2592`, `op_ambig_commits=0` |
| `CE-06` | Singular enabling transformation (`P2.5`) | **Demonstrated** | `54` rank-1 + `6` zero = `60` cases: exact `2` compatible for rank-1 (`image(A)`), `6` for zero, `0` invalid inversions |
| `CE-07` | Missing acquisition relationship (`P1 R0/R1` + `P2.4` cut edges) | **Demonstrated** | `R0`: `1.00`, `R1`: `2.00` obligations; cutting edges `1/2/3` leaves `6` independent downstream component candidates |
| `CE-08` | Donor-independent execution with continuing evidential dependency (`P1.5 / P5.1`) | **Demonstrated** | `R2` donor-off `1,296/1,296` zero donor calls & zero refits while retaining `evidential_deps` in ledger |
| `CE-09` | Contradiction without identified defective source (`P3.5`) | **Demonstrated** | `216/216` contradictory audit pairs hit empty `H(D)` and block commitment with `source_blame=unresolved_quarantined` |
| `CE-10` | Correction blocked by missing reconstructive evidence (`P3.8`) | **Demonstrated** | Missing `P2` archive restores `M0, M1` `216/216` and defers `M2, M3` `216/216` until downstream anchor |
| `CE-11` | Supplied functionality mistaken for acquisition (`R6_supplied_anchor`) | **Demonstrated** | `R6` holds `4/4` executable obligations but reports `3.00` newly acquired vs `1` pre-supplied anchor |
| `CE-12` | Centralized ordinary solver matching reciprocal acquisition (`R4_centralized`) | **Demonstrated** | `R4` (`1,296/1,296`, `d=3: 120/120`) matches `R2` identically (`no architectural-superiority claim`) |
| `CE-13` | Duplicate evidence mistaken for increased information rank (`P3.4`) | **Demonstrated** | `23328` redundant audit pairs leave `2` candidates (`23328`), zero gain over single audit |
| `CE-14` | Multiple acquired obligations mistaken for distinct capabilities (`3.6`) | **Demonstrated** | `R2` acquires `4.0000` obligations/chain vs `3.1065` distinct `GL(2,2)` functions (`d=3`: `3.9583/4`) |
| `CE-15` | Unseen input instance mistaken for unseen computational structure (`P1.6 / P4.6`) | **Demonstrated** | Full-rank `basis` identifies all `3` (`d=2`) and `7` (`d=3`) nonzero queries; held-out non-basis inputs lie in linear span |
| `CE-16` | Hidden corruption mistaken for a known integrity violation (`P3.1` vs `P3.9`) | **Demonstrated** | Separated undetected wrong-anchor propagation (`6,480` coherent wrong states) from known stale/duplicate/post-invalidation checks (`0` violations) |
| `CE-17` | Incorrect arbitrary completion mistaken for unique identification (`P2.1/P2.2`) | **Demonstrated** | Forced completion yields `1/6` map and `0.3333` (`1/3`) query accuracy vs `100%` operational deferral on ambiguity |
| `CE-18` | Valid no-op confused with rejected obsolete feedback (`P3.6/P3.9`) | **Demonstrated** | Tick 7 rejects stale gen-1 resurrection; Tick 8 admits valid NOOP incrementing receipt with `0` numerical/gen mutation |
