# CREDIT-IDFA-PARITY-a002 — Lockstep Bisect, Bit-Exact Parity Proof & Seed-Variance Finding

- **Campaign:** `ginger-kitsune-odin-lab-v01` / `credit-idfa-parity-a002`
- **Authority:** `proposed` · **Scientific qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Frozen Roots:** `FROZEN_PRE ok a001=(6+4) v2=(3+4) victy=8 fang=15`; `FROZEN_POST ok` (zero mutations)
- **Hygiene:** `PARITY_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0 core_divmod=0`; `ocellus_slots=0`
- **Binary:** `C:/orraea-odin-target/credit/a002_parity/credit_idfa_parity_a002.exe` (`586,752` B, SHA-256 `880060bc26edf7f202af3756640bcb8616e22ceffe0d750daa6daa76bd080ee0`)
- **Determinism:** `PARITY_DET_OK` (`CRD-A002-PARITY-RECEIPT.json`, SHA-256 `887900104eeaa3f505d4606fc1ab993bdb25634b38a73b0a2ae84774da73db09`)

## Gate Verdicts (`CP-G0..CP-G5`)

| Gate | Verdict | Evidence |
| --- | --- | --- |
| **CP-G0 · Custody & Hygiene** | **PASS** | All frozen manifests unchanged pre & post; `float/do/bright_eye/core_divmod = 0`; `RUN-01 == RUN-02` byte-identical |
| **CP-G1 · Exact Root-Cause Bisect** | **PASS** | Suspect #1 (PRNG divergence + high seed variance) confirmed; suspects #2-#6 cleared with `0` mismatches |
| **CP-G2 · Bit-Exact Fixture Parity** | **PASS** | `fx=251/256`, `ep_digest_mm=0/585`, `weight_mm=0/4572`, `pred_mm=0/256`, exact final SHAs (`W3=7f92e8d3dd6525a9`, `W2=f8a23d23dfd674cf`, `W1=f9d79e1ab2dd674f`) |
| **CP-G3 · Native 16-Seed (`mean >= 235`)** | **FAIL (honest)** | Odin SplitMix64: `min=72`, **`mean=177.75`**, `max=253`. Python MT: `min=114`, **`mean=200.38`**, `max=256`. Neither language reaches `mean >= 235` |
| **CP-G4 · Non-Regression & Cold-H** | **PASS** | `omega01_iff=[215,216,251,247]`, `omega03_lc5=[141,73,1,163,4]`, `omega04_ipc48=[32121,23832,0]`; Cold-H `0x00020500 H=0/1/32` (`digest=72243f32c9c8d053`), tamper `snap_ok=false`, byte-flip `exit=4` |
| **CP-G5 · Sealed Manifests & R02** | **PASS** | Verified in `WORKBENCH-RECEIPT-CREDIT-A002.json` |

## Scientific Conclusion

There was **no arithmetic, rounding, clamping, ReLU-gating, transpose, or shift bug** in `credit-omega-v2`'s deep-3 ternary `iDFA`. Fed Python's exact `hc1_fixture.bin` (`41,560` B, SHA-256 `fe7c8cb0f2d86559fd8067e4e37fb5d8d9c09e81eeff6f32e52efbf7977aeb38`), Odin matches `credit_hc.py` bit-for-bit across all 45 epochs (`251/256`, `0` mismatches).

The `251/256` vs `166/256` gap came entirely from **PRNG divergence (`Python MT` vs `SplitMix64`) interacting with severe multi-seed instability** of depth-3 ternary `iDFA` on 12-dim double-XOR:
- Python MT `16` seeds (`1..16`): `min=114`, `mean=200.38`, `max=256` (`[179, 226, 185, 216, 210, 232, 114, 173, 254, 188, 237, 146, 154, 191, 245, 256]`).
- Odin SplitMix64 `16` seeds: `min=72`, `mean=177.75`, `max=253` (`[242, 253, 128, 78, 242, 97, 201, 210, 178, 191, 202, 163, 170, 72, 229, 188]`).

Accordingly, **`credit_hc.py`'s `251/256` headline must be downgraded from a typical accuracy claim to a single-seed (`seed=42`) upper-tail draw**, and `CP-G3` is honestly recorded as **`FAIL`** pending future algorithmic stabilization (if deep-3 `iDFA` is revisited).
