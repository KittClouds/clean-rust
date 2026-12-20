# DV-00A Execution Contract V02 (`DV00A-EXECUTION-CONTRACT-V02`)

**Campaign:** `discovery-virus-dv-00a-v01`  
**Contract role:** Prospective execution freeze for the V02 verification and isolated benchmark replay, plus explicit historical chronology distinguishing V02 prospective controls from retrospective V01 documentation.  
**Status:** Frozen prior to executing the V02 isolated `bench` / `resource` / `replay` / `atlas` suite.  

---

## 1. Implementation & Documentation Chronology (Retrospective vs. Prospective)

| Phase / Run | Timestamp (local) | Status | What Actually Happened |
|---|---|---|---|
| Run 0 (`receipts-prior-2026-12-05-0605/`) | 2026-12-05 06:05 | Failed / Superseded | Early prototype prior to `alex.rs`, `harness.rs`, and `refmatch.rs` fixes (including unsealed vocab and sentence-dot defects). Preserved verbatim. |
| Smoke (`artifacts/smoke/a1-p64.jsonl`) | 2026-12-05 17:57 | Non-evidence | Early P64 smoke under 60–91% CPU load (`p50=6.0 ms`, `p95=7.3 ms`). Preserved. |
| **First Reported Run** (`receipts-prior-2026-12-05-1817/`) | 2026-12-05 18:17 | Preserved (`superseded`) | First reported `A1` (`A1_SLOT_ONLY`) measurement: `P64 p50=5.17 ms`, `p95=6.88 ms` under 43–83% startup-sampled CPU load (`NATIVE-SCAN-FLOOR-REPORT.md` v1). Missing charter, execution contract, atlases, handoff, independent literal byte-span controls, NC1/NC2 positive controls, and formal V3 registration. |
| V01 Closeout Pass (`receipts-prior-2026-12-05-1828/`, `dv-00a-v01-final:a001`) | 2026-12-05 18:28 | Preserved (`superseded`) | Fixed 3 Clippy lints, added `a0_pre_filter` scoring, `NC1/NC2` positive controls, `atlas` telemetry (`p50=4.41 ms`, `p95=5.44 ms`, `27.8–48.3%` load), initial charter/contract/atlases/handoff, and V3 registration. **Interim review (`note_da33e61d74414be5`) identified remaining gaps:** `A1` still measured slot-only without an `A0+A1` combined arm, no independent literal offset controls, `NC2/NC3` lacked A1 lowercase/OOV slot-positive controls, no hit-by-hit R05 diff, unreconciled `1,728` vs. `2,361` sentence geometry, and no continuous per-process CPU telemetry. |
| **V02 Closeout (`DV00A-EXECUTION-CONTRACT-V02`, this freeze)** | 2026-12-05 18:52+ | **Prospective freeze** | Frozen **before** V02 `bench` replay. Adds `A1_COMBINED` while preserving `A1` (`A1_SLOT_ONLY`), adds independent literal byte-span controls (`OC01–OC10`), paired `NC1–NC3` positive/negative controls, fixes blank-line sentence splitting in `token::sentence_ranges`, runs external hit-by-hit R05 behavioral diff & sentence geometry reconciliation (`tools/r05-verifier`), and embeds continuous `GetSystemTimes` CPU telemetry inside `run_bench`. |

*Note on `RESEARCH-CHARTER.md` and `DV00A-EXECUTION-CONTRACT-V01.md`:* Those files were authored retrospectively from the six pre-commission Scientist Notebook notes (`note_0f5efa5e3be7452b`, `note_b2c89df900c7409e`, `note_e2cf995085b44154`, `note_3e75755755374c73`, `note_c398bac394784934`, `note_512defe881d64d99`) and are explicitly marked retrospective relative to the first run, whereas **this document (`V02`) is a prospective freeze prior to V02 benchmark execution**.

---

## 2. Frozen V02 Source, Compiler, Lockfile & Executable Identity

From `artifacts/receipts/SOURCE-FREEZE.json` (`dv00a.source-freeze/v2`):

- **Compiler:** `rustc 1.96.0 (ac68faa20 2026-05-25)` (`cargo 1.96.0`)
- **Cargo profile:** `release`: `opt-level = 3`, `lto = "thin"`, `codegen-units = 1`, `panic = "abort"`
- **External crate dependencies (`Cargo.toml` `[dependencies]`):** empty (`0` dependencies)
- **`Cargo.toml` SHA-256:** `e8f6e433ddfb824eae1e394ceed4d466feb6c869d26121964091126f19e2d1fc`
- **`Cargo.lock` SHA-256:** `3f7b38c4dc144be2513289cc0ad8cebe16d5d168532691066dd92b0c297e9a33`
- **`src/` tree SHA-256 (`20` files):** `2666f97fda876f99f2dde6ba1e21f2b790ffc82ed0408b3a70828c6a24766a93`
- **Frozen measured executable (`target/release/dv00a.exe`) SHA-256:** `8c78035e5bdc7d01fc2c520a0386a0d4a6244f9c77b19f0f233780d0f8b0fcfd`

Per-file Rust source hashes (`20` files; full table in `artifacts/receipts/SOURCE-FREEZE.json`):
- `src/ac.rs`: `45b2a2864fe74a2965e48fc49bdc79053f2d69ef115fdb1dd5e6d06702567f6b`
- `src/alex.rs`: `3a3656527c3f2a81e308e2b530029cff51f85c7ee029c807e47fc804201a9325`
- `src/alloc.rs`: `4dddeda8c58c7c3dd72f282752ede8f349915526110512a20a8dda1bc117449d`
- `src/atlas.rs`: `2a52cd6ba4bcce92e3d74b7e419aee1f006409fd50ae9fe67186adb869f5a0b6`
- `src/bin/dv00a.rs`: `f69dbf03f356da2aeb83692727f9647fda9b8aecc5d6248bb8abce0aeb24906a`
- `src/fixtures.rs`: `1da7126f20defd2d28ea4fb065e1f107136041ad270339a5445244ca561a7773`
- `src/harness.rs`: `0e1d10db930ab0569bff206ed83b0a3ed112290067ceae68ec185494324f98e5`
- `src/json.rs`: `64ca4777b409e557b41dae36c0caf3c201dd46889995e1373e7fc722c148d8dc`
- `src/lib.rs`: `d51e1742d765aeaf2ccb7034483864cccdcdfde33a8cb01a98e80bf38c8a4653`
- `src/matcher_a1.rs`: `fb82df4092495d3635d7063a515865bc99863ea3549f6b4ecb2ab789079dc746`
- `src/mem.rs`: `e86198122781fe63d692383052640186239703149bfbe08831fb6f3c15315d2f`
- `src/negctl.rs`: `0742be81a1a0a55c97a11bf99d5c23740664dbd0e805eb7f4569ae34c0e3e1f9`
- `src/normalize.rs`: `b58816b6c0716ea3e9529e8dac3dc205bbb160ec07943fcfe0c01d0a65613c86`
- `src/offset_controls.rs`: `aafdf1214d9fdf67c18c40e279d16b307080ac3799cc1b25b51a454bbcf3627f`
- `src/pattern.rs`: `158060208928bcf4a42c053568a42b8c74025f78a455c0f02ad1eeb7514d3ae6`
- `src/population.rs`: `dda07a730783fd06dd5854510dc07b9f5f4a045818fe7ef3605ed31fdbfa0235`
- `src/refmatch.rs`: `7e9676f874d1cc27cc08481f3da825bec83c63b278f0756a13c393eefe728d7d`
- `src/registry.rs`: `9a75db9f0647f27f4f5c8a3bcc52e018aa1b75e8a6d4b05b8b543d508ad13b14`
- `src/sha256.rs`: `57541f5b8ee6ae9cdb47de6e8b053c72d7fcc1cea3d65dfe1e7565bfea39dd6b`
- `src/token.rs`: `b39af83f970cdfea586e4ad1b7f8b6ba390172637c21c67113dabad60038340f`

---

## 3. Frozen Corpus, Registry, Pattern Inventories & Fixtures

| Asset | Identity / Size | SHA-256 |
|---|---|---|
| `docs/shortrun.md` | 159,398 B / 26,182 words | `46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3` |
| R05 `entity-registry-v1.json` | 14,704 B / 86 entities (100 surfaces) | `d8f8fde2f019a98d34646cd9954015091db2fdf4df4bf08e60d130735ef0c9b7` |
| Authored Fixture Corpus (`F01–F12`) | 72 docs / 186 gold spans / 35 patterns | `0e2bf1bce3d4b2a48d1d8bbb05312f2cb31613a0baca53e9be531686db6507cc` |
| `P16` Inventory | 16 patterns / 10 anchors / 21,647 B | `a6126fbd8e91f464d100a4554bc050a1a8d63f1a1a1bc069bc39d9f0c1828ca1` |
| **`P64` Inventory (Primary)** | 64 patterns / 27 anchors / 28,133 B | `bad85966871f9cc8b6bcd099236606266b002f1eedcee22bb8d6388aca5ef95b` |
| `P256` Inventory | 256 patterns / 84 anchors / 53,976 B | `3315eab7e68115629e8201a78ba8706f61374f990c48d8cb5a42e76e123b0bdd` |

*(Note: `P256` canonical hash changed in V02 because fixing the blank-line sentence splitter in `token.rs` altered sentence-final punctuation stripping on paragraph boundaries; `P16` and `P64` are unchanged.)*

---

## 4. Implementation Changes Since First Reported Run (`18:17`)

1. **Code hygiene:** resolved 3 Clippy lints (`src/ac.rs`, `src/fixtures.rs`, `src/harness.rs`) and enforced `cargo fmt --all -- --check` + `cargo clippy --all-targets --release -- -D warnings`.
2. **Pre-filter accessibility (`src/alex.rs`, `src/harness.rs`):** added `Lexicon::raw_boundary_spans` outside the timed path and reported `a0_pre_filter`, `a0`, `a0_r05_strict`, and `a1` across all 12 fixture families in `EXACT-SPAN-SCORE.json`.
3. **Combined timed arm (`A1_COMBINED`, `src/matcher_a1.rs`, `src/harness.rs`):** preserved `A1` (`A1_SLOT_ONLY`) intact and added `A1_COMBINED` (`scan_combined`), which executes shared canonicalization + `A0` lexical scan + `A1` shared tokenization + `A1` CSR variable-slot matching + deterministic `reconcile_spans` materialization inside the timed boundary.
4. **Blank-line sentence boundary bugfix (`src/token.rs`):** fixed `sentence_ranges` loop condition so blank-line paragraph breaks (`\n\n` / `\r\n\r\n`) actually terminate sentences as documented (`shortrun.md` sentences: `1,728` → `2,204`).
5. **Independent byte-span controls (`src/offset_controls.rs`):** added 10 verbatim UTF-8 literal controls (`OC01–OC10`) whose expected offsets are computed independently via `str::find` and literal byte slices rather than `canonicalize` or `tokenize`.
6. **Strengthened negative/positive controls (`src/negctl.rs`):** added 12-pattern balanced `NC1` paired perturbations (`rare`/`concentrated`/`common`), `NC2` A1 lowercase-slot positive controls, `NC3` A1 OOV-slot positive controls vs. missing-anchor negatives, and explicit `FM01–FM12` accounting.
7. **Continuous CPU isolation telemetry (`src/mem.rs`, `src/harness.rs`):** added Windows `GetSystemTimes` sampling around every `bench-child` run (`30` continuous windows across all arms/workloads) in `bench-summary.json`.
8. **External read-only R05 verifier (`tools/r05-verifier/`):** isolated helper crate comparing `dv00a::alex::Lexicon` hit-by-hit against `phoenix_alex::Lexicon` (`r05_reference`) and reconciling `2,204` vs. `2,361` sentence boundaries against the pinned R05 `.structural.pnss` artifact.

---

## 5. Benchmark Protocol & Gate Definitions (Prospective for V02 Replay)

- **Protocol:** `3` fresh processes × `5` warmups × `30` measured repetitions = `90` retained observations per `(arm, inventory, workload)`.
- **Measured arms:**
  - `A0` (`REG` on `shortrun` and `fixtures`)
  - `A1` (`A1_SLOT_ONLY`: `P16`, `P64`, `P256` on `shortrun`; `FX` on `fixtures`)
  - `A1_COMBINED` (`P16`, `P64`, `P256` on `shortrun`; `FX` on `fixtures`)
- **Timed boundary:** raw UTF-8 bytes in memory through materialized output (`Vec<Hit>`, `A1Output`, or `CombinedOutput`).
- **Gates (not modified or relaxed):**
  - **G0:** zero parity/replay mismatches (`MATCHER-PARITY-RECEIPT.json`, `INDEPENDENT-REPLAY-RECEIPT.json`), `10/10` independent offset controls (`INDEPENDENT-OFFSET-CONTROLS.json`), `3/3` paired negative/positive controls (`NEGATIVE-CONTROL-RECEIPT.json`), `0` R05 hit-by-hit mismatches (`R05-ALEX-BEHAVIORAL-DIFF.json`), 100% output determinism, `27/27` unit tests.
  - **G1:** primary `A1` (`P64`, `shortrun`) `p50 <= 10 ms` and `p95 <= 15 ms` (and report `A1_COMBINED` `P64` alongside it transparently).
  - **Isolation policy:** measure system CPU continuously across every child process; if the host cannot be quieted below background contention, classify the run honestly as `PROVISIONAL_PARTIAL_ISOLATION` rather than claiming an isolated hardware floor.
