# GR-03 · Results (`terminal-a001`)

- **Disposition:** `QUALIFIED`
- **Authorization:** `OWNER_GO__GRIMOIRE__GR03__IMPLEMENTATION_RECOVERY`
- **Terminal seed:** `3076621941808961764` (drawn post-freeze)
- **P2 subset seed:** `1911280263988124225` (drawn post-freeze)
- **Source & dependency freeze manifest:** `manifests/terminal/GR03-SOURCE-MANIFEST.sha256` (46 files; SHA-256 `a3ed201fcc3486b3dbadca76f6674ee17620bff787c5e754143d317dcf63094d`)
- **Release binary:** `grimoire-induction/target/release/gr03.exe` (SHA-256 `8dbed4fc50370d78efcab4f0464716cc6f078bf20dc10dbce775808aac2e1cdf`)
- **Deterministic replay:** `receipts/terminal-replay-a001/GR03-TERMINAL-RUN.json` (`replay_exact_match: true`, normalized non-timing SHA-256 `a75688a8f13a879d74b8635a5941d77c2962cb8a0ee8bc466974854fc75640a4`)
- **Review classification:** `ai_only` (Antigravity)

---

## 1. Population & Integrity Audit

- **Total trials:** `256` (`112` `GR03-S` structural, `144` `GR03-D` denotation)
  - Binding: `24 S + 24 D = 48`
  - Pattern: `32 S + 16 D = 48`
  - Joint: `32 S + 32 D = 64` (24 plain + 8 operators per supervision)
  - Spurious / correlated meanings: `0 S + 32 D = 32`
  - Underdetermined: `16 S + 16 D = 32`
  - Out-of-space: `0 S + 16 D = 16`
  - Resource-limited: `8 S + 8 D = 16`
- **Unseen held-out families (7 absent from development):** `F05`, `F07`, `F08`, `F09`, `F11`, `F12`, `F14`
- **Status audit mismatches (`audit_statuses`):** `0`
- **Held-out participant leakage in acquisition:** `0`
- **Oracle outcome taxonomy (`P0`, 256 trials):** `PUBLISHED: 160` (`152` eligible + `8` out-of-space mimic), `UNDERDETERMINED: 49`, `NOT_EXPRESSIBLE: 34`, `EXPRESSIBLE_NOT_GENERATED: 13`, `EXPRESSIBLE_PRUNED: 0`

## 2. Conformance Criteria (`GR03-EXPERIMENTAL-CONTRACT.md` §4)

| Criterion | Outcome | Verdict |
|---|---|---|
| Enumeration, typing, binding on identifiable controls | `152 / 152` (`100.0%`) exact | PASS |
| Zero forced singletons | `0` | PASS |
| Zero publications after incompleteness or quarantine | `0` | PASS |
| Registry, world-digest & replacement integrity | `0` digest mismatches, `0` replaced interpretations | PASS |
| Exhaustive reference parity (`GR03-S`, 112 trials) | `0 / 112` mismatches (`flags.all()` exact survivors + all `112` outcome parity) | PASS |
| Structural induction (`S`, eligible) >= 95% | `74 / 74` (`100.0%`, 95% CI `[0.951, 1.000]`) | PASS |
| Joint identified and qualified (`S` eligible, `D` eligible) >= 90% | `26 / 26` `S` (`100.0%`), `26 / 26` `D` (`100.0%`) | PASS |
| Transfer conditional on publication >= 95% | `1,368 / 1,440` (`95.0%`, 95% CI `[0.937, 0.961]`); eligible end-to-end `1,368 / 1,368` (`100.0%`) | PASS |

## 3. Principal Empirical Findings (1–8)

1. **Expressible construction-family coverage (eligible):**
   - Overall: `152 / 152` (`100.0%`, exact 95% CI `[0.976, 1.000]`)
   - Development families: `119 / 119` (`100.0%`)
   - Held-out unseen families (`F05`, `F07`, `F08`, `F11`, `F12`): `33 / 33` (`100.0%`, 95% CI `[0.894, 1.000]`) — *Note: `F09` (verb-initial, excluded under `P0` open-property bias) and `F14` (ternary 3-capture) are correctly classified as not expressible.*
   - By stratum: binding `48/48`, pattern `36/36`, joint `52/52`, spurious `16/16`
   - By expressible family: `F01 33/33`, `F02 21/21`, `F03 9/9`, `F04 29/29`, `F05 9/9`, `F06 19/19`, `F07 8/8`, `F08 8/8`, `F10 8/8`, `F11 4/4`, `F12 4/4`
2. **Observation efficiency:** mean `2.33` observations to first singleton (max `10`, theoretical worst-case `ceil(log4 32) = 3` for 16 binary predicates x 2 orientations), mean `5.53` semantic observations per trial, `45` total applicability observations counted separately.
3. **Structural underdetermination:** `52` underdetermined in `P0` (`cert.expected_outcome` matched `52` expected); in `P2` 16-trial replay, direct-only observations left `13 / 16` underdetermined (`2` `F09` identified as `Proposition`, `1` `F13` unsupported), and composed acquisition observations separated all `14` expressible targets (`14 / 14` eligible exact, `1` `F13` underdetermined, `1` `F13` unsupported).
4. **Out-of-space false identification and publication:** `8 / 16` (`50.0%`, exact 95% CI `[0.247, 0.753]`): `8 / 8` `mimic` trials (world table indistinguishable from an in-space predicate across both acquisition and qualification worlds), `0 / 4` `foreign`, `0 / 4` `shape`.
5. **Applicability generalization:** `160 / 160` qualification passes; `0 / 640` false matches on fresh unseen `later_near_misses` (`0.0%`, exact 95% CI `[0.000, 0.006]`) across `anchor`, `order`, `extra`, and `type`.
6. **Compositional transfer (`P0` vs `P1` vs `P2`):**
   - `P0`: `1,368 / 1,440` (`95.0%`) conditional on publication (`152/160` per transfer kind across all 9 forms; `8/160` failures are exclusively `out-of-space/mimic`), `1,368 / 1,368` (`100.0%`) across all `152` eligible trials.
   - `P1` (64 joint trials): `56 / 56` eligible exact (`100.0%`), `112 / 112` conditional applicable transfer (`instance: 56/56`, `sentence-coordination: 56/56`), `0 / 52` on all 7 VP/Property compositions (`112 / 492` over all 9 templates).
   - `P2-direct` (16 joint trials): `2 / 2` `F09` closed-clause (`4 / 4` applicable, `4 / 116` all).
   - `P2-composed` (16 joint trials): `14 / 14` eligible exact (`112 / 112` conditional applicable, `112 / 116` all).
7. **Registry interference:** cumulative `base_bank` publication succeeded `159 / 160` times with `1` duplicate-hash `ID_COLLISION` cleanly rejected; `0` `NewAmbiguity` and `0` `ReplacedInterpretation` across `795` prior-expression regression checks (`Unchanged: 795`) and `800` isolated `full_bank` coexistence checks (`Unchanged: 800`, `0` collisions).
8. **Acquisition & application cost (`release`):**
   - Synthesis: p50 `1.57 ms`, p95 `7.85 ms`
   - Restriction: p50 `0.70 ms`, p95 `9.26 ms`
   - K0 evaluation: p50 `0.15 ms`, p95 `2.61 ms` (`11,933` K0 calls, `12,491` transductions total)
   - Application (`pub_gen.transduce`): p50 `116.8 us`, p95 `375.4 us`
   - Whole-process peak working set (`terminal-a001` incl. oracle): `973,479,936` bytes (~`928.4 MiB`), wall clock `48,372 ms`.

## 4. Baselines & Ablations (`P0`, 256 trials)

| System | Eligible exact | Published | Forced singletons | OOS pub | Later near-miss false | Transfer (applicable) |
|---|---|---|---|---|---|---|
| **GR-03 Inducer (`P0`)** | `152 / 152` | `160` | `0` | `8` | `0 / 640` | `1,368 / 1,440` |
| `B0` (memorisation; `D` vacuous) | `0 / 112` (`S`) | `0` | `0` | `0` | `0 / 0` | `0 / 2,143` |
| `B1` / fixed pattern bank | `60 / 152` | `65` | `1` | `4` | `0 / 260` | `549 / 1,413` |
| `B2` / positional binding | `57 / 152` | `71` | `8` | `6` | `0 / 284` | `558 / 1,494` |
| `B3` / first survivor (forced) | `152 / 152` | `185` | `52` | `8` | `0 / 740` | `1,512 / 1,665` |
| `ABL-no-restriction` | `66 / 152` | `66` | `0` | `0` | `0 / 264` | `594 / 1,368` |
| `ABL-no-qualification` | `152 / 152` | `160` | `0` | `8` | `0 / 640` | `1,368 / 1,440` |

## 5. Verification, Defect Controls & Prior Failed Attempt

- **Verification suite (`tests/verification.rs`):** `18 / 18` passed (including all 6 restored A1 tests adapted from commit `7037ebba`).
- **Control & defect injection (`tests/controls.rs`, `scripts/defect_inject.py`):** `C0` passed `16 / 16`; all `15 / 15` single-defect injections (`D01`–`D15`) ran in an isolated scratch copy under `target/defect-scratch` with `0` compile failures and `15 / 15` runtime detections (`receipts/controls/GR03-DEFECT-INJECTION.json`), leaving live source hashes unchanged (`pre == post`).
- **Development attempts preserved:**
  - `receipts/development-attempt01/` (`HOLD` on seed `20261209`: initial scorer checked survivor equality even on `3 / 112` `SYNTHESIS_INCOMPLETE` `resource/choices` trials).
  - `receipts/development/` (`QUALIFIED` on seed `20261209` after restricting exhaustive-reference survivor equality to complete/tractable trials `flags.all()` per `GR03-SYNTHESIS-GRAMMAR.md` §Limits, documented in `GR03-AMENDMENT-01-PRE-FREEZE.md`).
