# ATTENTION-GEN2 · `attn-law-a001`

**Conservative Pair-Sparse QK-Law Attention (Pass III Native Odin Mint + Adversarial Hardening)**

- **Campaign:** `attn-law-a001` · **Attempt:** `a001`
- **Authority / Qualification / Review:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\attn-law-a001\attn_law_a001.exe` (`500,736` B, SHA-256 `b076816e7d1c5e009facc8a1c5e985c8f5305969f5136fcd49bba25443749cf1`)
- **Final Chain Root:** `6f94b269a45a44cd` (`run1 == run2` byte-exact snapshot & JSON)
- **Hygiene:** `float_hits = 0`, `do_hits = 0`, `src_div_hits = 0`, `src_mod_hits = 0`
- **Custody:** `35 / 35` frozen `.odin` files across 5 roots (`attention`, `attention-v2`, `act_law`, `cbwa-v2`, `kitsune-fst`), `0` modified, `0` missing
- **Verification:** `5/5` Odin tests PASS (`41.8 ms`, `0` leaks), `BYTE_FLIP_EXIT = 4` (`clean_ok=true`, `tampered_ok=false`), `verify_attn_law.py` **`PASS`**, `cbwa-v2` crystal seal **`512` B** (`19a2f37c…`)

## Build & Verify

```powershell
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\attn-law-a001\build.ps1"
```

## Five Minted Faculties

1. **`AT3-T1` Silence-as-Evidence & Asymmetric Rate Capping** — self-derives inhibitory neuron roles from negative `M_compat` columns (no oracle tag), kills dense excitatory (`87.5%`) and dense inhibitory (`93.75%`) monopolists, restores `+480` inhibitory silent credit (`0 → +480`) alongside `+3,600` excitatory credit at exact `1.00×` pair cancellation (`4,080 == 4,080`).
2. **`AT3-T2` 4-Tap Causal `sconv` Induction & Nested Brackets** — unigram regime update (`12 @ pos 6`), multi-tap bigram disambiguation (`11 @ pos 2`), no-match abstention (`-1`), full 2×2 depth-4 bracket ablation (`[flat:3, belnap:6, depth:6, both:6]/6`), depth-6 (`7/7`), unbalanced `)` flagging.
3. **`AT3-T3` Multi-Axis + 4-Quarter `CONTESTED` Audit** — `64/64` noisy 2-way temporal, `64/64` 3-way multi-regime, `57/64` oblique unaligned refusal (`100%` conserved in `E`), **`0/64` false global & `0/64` false `CONTESTED` on pure noise** (`ST_NO_GOVERNOR`), `0` conservation drift.
4. **`AT3-T4` 512-Law `[L,G,L,G]` DoSA++ Screening + Hardened Cryostasis Streaming** — exposes opposite-sign head cancellation in folded queries (`base_LGLG = 285/384 = 74.2%`), repairs via `O(D)` L1-norm proposal channel (`384/384 = 100.0%`, `0` Eq. 7 mismatches), enforces `SAFE_FOLD_CEIL` overflow refusal, and runs 64-seed (`19,200`-tick) streaming (`93.69%` vs `91.51%`, **`24.5×`** fewer scans, **`768/768`** 2-tick glitch immunity, `0` drift).
5. **`AT3-T5` Band-Potency OV Ablation & Belnap Non-Interference** — `50.0×` strong-vs-weak equal-mass potency ratio (`200` vs `4`; 64-seed mean **`39.0×`**, `12,800` vs `328`), zero-bit 4-valued Belnap non-interference, and hard refusal (`ST_REFUSED_VETOED`) when all candidates are vetoed.

## Layout

- `src/al_types.odin` — zero-padding ABI (`Law_Atom_8`, `Attn_Law_Receipt_64`, `Attn_Law_Cryo_State_64`), SplitMix64 chain, live `cbwa-v2` seal
- `src/al_kernels.odin` — pure zero-float, zero-div kernels for `AT3-T1..AT3-T5`
- `src/al_suites.odin` — full Pass III + 64-seed statistical torture suites
- `cli/main.odin` — CLI runner, snapshot writer/verifier, `--byte-flip` tamper probe
- `tests/al_test.odin` — 5 unit test groups (`odin test`)
- `oracles/verify_attn_law.py` — independent Python stdlib oracle
- `RESULTS.md`, `NEGATIVE-RESULTS.md`, `INSPECTION-AND-CLEANUP.md`, `CUSTODY-BASELINE.json`, `CUSTODY-RECEIPT.json`, `SOURCE-MANIFEST.json`, `ARTIFACT-MANIFEST.json`, `ORACLE-VERIFY.json`
