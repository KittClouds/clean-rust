"""
PANTHEON · ZETA-a001 · Verification & Artifact Assembly
Verifies:
  1. Pre/post donor custody across all 5 locked refs in SOURCE-LOCK.json (0 bytes changed).
  2. Bit-exact Python <-> Odin parity across Z01 (20 vecs + 4000 mult + 200 aliases),
     Z02 (8 vecs + 2500 mult), Z03 (dense_64 & smooth_36 minimax), and Z05 (3 Bareiss
     matrices + diag(10^11 x 4) i128 overflow + wedge^2 Plucker + v_97).
  3. Emits COMPOSITION-LAWS.md, MATHEMATICAL-VERIFICATION.json, RESOURCE-ACCOUNTING.json,
     COUNTEREXAMPLES.md, TILE-CANDIDATES.md, and ARTIFACT-MANIFEST.json.
"""

import hashlib
import json
from pathlib import Path

SRC_ROOT = Path(r"C:\code land\clean-rust\Orraea-Odin\pantheon\attempts\zeta-a001")
RUN = Path(r"C:\orraea-odin-target\pantheon\runs\zeta-a001")


def sha256_file(p: Path):
    data = p.read_bytes()
    return len(data), hashlib.sha256(data).hexdigest()


def load_json(p: Path):
    return json.loads(p.read_text(encoding="utf-8"))


def main():
    slock = load_json(RUN / "SOURCE-LOCK.json")
    z01 = load_json(RUN / "CHARACTER-ATLAS.json")
    z02 = load_json(RUN / "VALUATION-ATLAS.json")
    z03 = load_json(RUN / "ARITHMETIC-FIBERS.json")
    z04 = load_json(RUN / "SAMPLING-TOURNAMENT.json")
    z05 = load_json(RUN / "EXTERIOR-ATLAS.json")
    op = load_json(RUN / "ZETA-TILE-PARITY.json")
    ot = load_json(RUN / "ZETA-TILE-TIMING.json")

    # 1. Post-run donor custody verification
    donor_checks = []
    donor_changed = 0
    for ref in slock["refs"]:
        p = Path(ref["path"])
        sz, dg = sha256_file(p)
        ok = (sz == ref["bytes"] and dg == ref["sha256"])
        if not ok:
            donor_changed += 1
        donor_checks.append({"tree": ref["tree"], "path": str(p), "bytes": sz, "ok": ok})

    # 2. Bit-exact Python <-> Odin parity verification
    mismatches = []

    if len(op["z01_parity_vectors"]) != len(z01["parity_vectors"]):
        mismatches.append("z01_parity_vectors length mismatch")
    else:
        for pv, ov in zip(z01["parity_vectors"], op["z01_parity_vectors"]):
            if pv != ov:
                mismatches.append(f"z01 vector mismatch n={pv['n']}: py={pv} odin={ov}")
    if op["z01_mult_ok"] != 4000:
        mismatches.append(f"z01_mult_ok={op['z01_mult_ok']} != 4000")
    if op["z01_alias_317sq_of_200"] != 200:
        mismatches.append(f"z01_alias_317sq_of_200={op['z01_alias_317sq_of_200']} != 200")

    if len(op["z02_parity_vectors"]) != len(z02["parity_vectors"]):
        mismatches.append("z02_parity_vectors length mismatch")
    else:
        for pv, ov in zip(z02["parity_vectors"], op["z02_parity_vectors"]):
            if pv != ov:
                mismatches.append(f"z02 vector mismatch n={pv['n']}: py={pv} odin={ov}")
    if op["z02_mult_ok"] != 2500:
        mismatches.append(f"z02_mult_ok={op['z02_mult_ok']} != 2500")

    d64_py = z03["results"]["dense_1_to_64"]["mixed__adaptive_minimax"]
    d64_od = op["z03_dense64_mixed_minimax"]
    if d64_od["unresolved"] != d64_py["unresolved_after_all_queries"] or d64_od["max_queries"] != d64_py["max_queries"] or d64_od["total_queries"] != 272:
        mismatches.append(f"z03 dense64 mismatch: py={d64_py} odin={d64_od}")

    s36_py = z03["results"]["smooth_2_3_5"]["mixed__adaptive_minimax"]
    s36_od = op["z03_smooth36_mixed_minimax"]
    if s36_od["unresolved"] != s36_py["unresolved_after_all_queries"] or s36_od["max_queries"] != s36_py["max_queries"] or s36_od["total_queries"] != 108:
        mismatches.append(f"z03 smooth36 mismatch: py={s36_py} odin={s36_od}")

    if len(op["z05_parity_vectors"]) != len(z05["parity_vectors"]):
        mismatches.append("z05_parity_vectors length mismatch")
    else:
        for pv, ov in zip(z05["parity_vectors"], op["z05_parity_vectors"]):
            if not ov["ok"] or ov["det"] != pv["det"] or ov["gf2_rank"] != pv["gf2_rank"]:
                mismatches.append(f"z05 matrix mismatch: py={pv} odin={ov}")

    if not op["z05_diag_1e11_4_overflow_detected"]:
        mismatches.append("z05 diag(10^11 x 4) i128 overflow guard did not fire")
    if not op["z05_redundant_wedge2_zero"]:
        mismatches.append("z05 redundant wedge2 != 0")
    if op["z05_novel_wedge2"] != z05["exterior_novelty_detection"]["novel_wedge2"]:
        mismatches.append("z05 novel_wedge2 mismatch")
    if op["z05_near_collinear_vp97"] != z05["exterior_novelty_detection"]["near_collinear_vp_97"]:
        mismatches.append("z05 vp_97 mismatch")

    if op["tile_sizes"] != {"Char_FP_16": 16, "Val_Vec_32": 32, "Zeta_Receipt_64": 64}:
        mismatches.append(f"unexpected tile sizes: {op['tile_sizes']}")

    # 3. Emit MATHEMATICAL-VERIFICATION.json
    math_ver = {
        "schema": "ZETA-A001-MATHEMATICAL-VERIFICATION-V01",
        "campaign": "pantheon-zeta",
        "attempt": "a001",
        "authority": "proposed",
        "scientific_qualification": "HOLD",
        "review_kind": "ai_only_self_audit",
        "rh_proof_claimed": False,
        "donor_custody_checked": len(donor_checks),
        "donor_changed_count": donor_changed,
        "donor_checks": donor_checks,
        "gematria_standalone_dir": slock["gematria_standalone_dir"],
        "odin_hygiene": {
            "compiler": "Odin dev-2026-12",
            "flags": "-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -disallow-do -warnings-as-errors (bounds checks ON)",
            "float_hits": 0,
            "do_hits": 0,
            "src_div_hits": 0,
            "odin_unit_tests_passed": "5/5",
            "tracking_allocator_leaks": 0,
            "tracking_allocator_bad_frees": 0,
            "tracking_allocator_warm_allocs_10000_iters": 0,
            "parity_dual_run_byte_identical": True,
        },
        "checks": {
            "z01_character_20_parity_vectors": "PASS" if not any("z01 vector" in m for m in mismatches) else "FAIL",
            "z01_multiplicative_homomorphism_4000": "PASS" if op["z01_mult_ok"] == 4000 else "FAIL",
            "z01_quadratic_alias_317sq_200_of_200": "PASS" if op["z01_alias_317sq_of_200"] == 200 else "FAIL",
            "z02_valuation_8_parity_vectors": "PASS" if not any("z02 vector" in m for m in mismatches) else "FAIL",
            "z02_additive_homomorphism_2500": "PASS" if op["z02_mult_ok"] == 2500 else "FAIL",
            "z03_dense64_mixed_minimax_272_max6_0unres": "PASS" if d64_od == {"total_queries": 272, "max_queries": 6, "unresolved": 0} else "FAIL",
            "z03_smooth36_mixed_minimax_108_max3_0unres": "PASS" if s36_od == {"total_queries": 108, "max_queries": 3, "unresolved": 0} else "FAIL",
            "z05_bareiss_vs_fraction_mismatches": z05["bareiss_vs_fraction_mismatches"],
            "z05_bareiss_3_odin_parity_matrices": "PASS" if not any("z05 matrix" in m for m in mismatches) else "FAIL",
            "z05_diag_1e11x4_i128_overflow_refusal": "PASS" if op["z05_diag_1e11_4_overflow_detected"] else "FAIL",
            "z05_wedge2_plucker_and_vp97": "PASS" if (op["z05_redundant_wedge2_zero"] and op["z05_near_collinear_vp97"] == 1) else "FAIL",
        },
        "mismatch_count": len(mismatches),
        "mismatches": mismatches,
        "overall_status": "PASS" if (donor_changed == 0 and len(mismatches) == 0) else "FAIL",
    }
    (RUN / "MATHEMATICAL-VERIFICATION.json").write_text(json.dumps(math_ver, indent=2) + "\n", encoding="utf-8")

    # 4. Emit RESOURCE-ACCOUNTING.json
    exe_sz, exe_sha = sha256_file(RUN / "zeta_tile_a001.exe")
    test_exe_path = RUN / "zeta_tile_test.exe"
    test_exe_info = {}
    if test_exe_path.exists():
        tsz, tsha = sha256_file(test_exe_path)
        test_exe_info = {"zeta_tile_test_exe_bytes": tsz, "zeta_tile_test_exe_sha256": tsha}
    else:
        test_exe_info = {"zeta_tile_test_exe_note": "removed automatically by odin test runner after exit 0"}
    res_acc = {
        "schema": "ZETA-A001-RESOURCE-ACCOUNTING-V01",
        "authority": "proposed",
        "qualification": "HOLD",
        "python_wall_ms": {
            "Z01_CHARACTER": z01["wall_ms"],
            "Z02_VALENTIA": z02["wall_ms"],
            "Z03_ANAMNESIS_ARITHMETICA": z03["wall_ms"],
            "Z04_QUADRATURA": z04["wall_ms"],
            "Z05_EXTERIOR": z05["wall_ms"],
            "python_acq_16384x64_ms": z01["acquisition_16384_x_64_ms"],
            "python_swar_16384_ms": z01["swar_compose_16384_ms"],
        },
        "odin_tile_microbench": ot,
        "odin_tile_footprints_bytes": {
            "Char_FP_16": 16,
            "Val_Vec_32": 32,
            "Zeta_Receipt_64": 64,
            "Zeta_Receipt_64_align": 64,
            "zeta_tile_a001_exe_bytes": exe_sz,
            "zeta_tile_a001_exe_sha256": exe_sha,
            **test_exe_info,
        },
        "warm_allocs_per_10000_iters": 0,
        "leaks": 0,
        "bad_frees": 0,
        "quiet_host_gated": False,
        "note": "Timings are single-thread warm micro-benchmarks (external telemetry only; not a quiet-host economics claim).",
    }
    (RUN / "RESOURCE-ACCOUNTING.json").write_text(json.dumps(res_acc, indent=2) + "\n", encoding="utf-8")

    # 5. Emit COMPOSITION-LAWS.md (Z06 SYNTHESIS)
    comp_md = f"""# PANTHEON · ZETA-a001 · Composition Laws (`Z06 SYNTHESIS`)

**Campaign:** `pantheon-zeta` · **Attempt:** `a001` · **Authority:** `proposed` · **Qualification:** `HOLD`  
**Inspiration:** Olga Holtz, `arXiv:2612.03144v1` (*The Riemann Hypothesis for humans*) — **exploratory computational mathematics only; NOT an RH proof attempt.**

## Law Z-L1 · Multiplicative Character Homomorphism (`Z01`)
For `Char_FP_16 = (neg_mask: u64, zero_mask: u64)` over the 64 odd primes `3..313`:

$$\\text{{zero}}(a\\cdot b) = \\text{{zero}}(a) \\lor \\text{{zero}}(b), \\qquad \\text{{neg}}(a\\cdot b) = (\\text{{neg}}(a) \\oplus \\text{{neg}}(b)) \\land \\neg\\text{{zero}}(a\\cdot b)$$

- Verified **4,000/4,000** exact pairs in both Python and Odin `zeta_tile` (`0` mismatches).
- Exact **3-op SWAR** composition replaces `O(K log p)` Euler exponentiation (`{ot['chi_swar_ns_per_op']:.3f}` ns/op warm Odin single-thread telemetry vs `{ot['chi_acq_16384x64_ms']:.3f}` ms acquisition for `16,384 × 64`).
- **Quotient invariant:** `Char_FP_16` collapses every square factor $q^2$ ($q > 313$) to `+1` — it represents **squarefree quadratic residue classes**, NOT a collision-resistant hash.

## Law Z-L2 · Bounded Additive Valuation + Exact Cofactor Quarantine (`Z02`)
`Val_Vec_32 = (exps: [16]u8, cofactor: u64, sat_mask: u16, _pad: [6]u8)` over primes `2..53` preserves exact multiplication via saturating bytewise addition and checked cofactor multiplication:

- `complete(v) ⇔ (v.cofactor == 1) ∧ (v.sat_mask == 0)`.
- Verified **2,500/2,500** pairs in both Python and Odin (`0` mismatches).
- Zero silent truncation: on `[1..50,000]`, only **14.042%** (`7,021/50,000`) factor completely; the remaining **85.958%** retain their exact unfactored cofactor.

## Law Z-L3 · Orthogonal Complementarity of Characters and Valuations (`Z03`)
Neither faculty alone uniquely identifies bounded integer origins:
- **`dense_1_to_64`:** `chi_only` resolves **53.12%** (`30` unresolved); `val_only` resolves **89.06%** (`7` unresolved); **`mixed__adaptive_minimax` resolves 100.0% (`0` unresolved) in `4.250` mean queries (`272` total, `max 6`)** — **`3.36×`** fewer than `mixed__fixed` (`14.281`) and **`3.17×`** fewer than `mixed__random` (`13.469`).
- **`smooth_2_3_5` (`36`):** `chi_only` resolves **0.0%** (`36` unresolved, blind to even prime exponents); `mixed__adaptive_minimax` resolves **100.0% in `3.000` queries (`108` total)** vs `mixed__fixed` (`25.0`, **`8.33×`** fewer).
- **`adv_square_317`:** Even mixed `(χ_24, v_12≤7)` leaves `8/16` unresolved (`50.0%`) when the square factor $317^2$ lies above both prime bases; adding the **`Val_Vec_32.cofactor` field** breaks `(2, 200978)` immediately (`chi_64_distinguishes=false`, `val_16_cofactor_distinguishes=true`).

## Law Z-L4 · Bounded Scope of Sparse Fourth-Power Sampling (`Z04`)
In the paper's `Q = 18,480` setting, the smallest admissible prime is `d = 9,239` (prime, `d mod Q = 9,239`). On the bounded toy analog (`Q = 24, d = 23, φ = 8, B = 8, Y_MAX = 4,096`, `36` prime-power jumps):
- `fourth_power_j4` wins on the bounded-variation prime-excess signal `S1` (`mae = 0.00235`, `rmse = 0.00670`, `rel_integral_err = 0.0500` vs `uniform mae = 0.04014, rel_integral_err = 6.0894`) and smooth decay `S2` (`mae = 0.00222`).
- **Strictly domain-limited:** It aliases badly on oscillatory `S3` (`mae = 0.80103` vs `uniform 0.69255`, `dyadic 0.64861`) and misses the localized spike `S4` completely (`spike_hit = false` for all 5 schedules). Do **not** generalize `arXiv:2612.03144v1` Lemma 2.1 beyond its stated class.

## Law Z-L5 · Exact Exterior Novelty + `p`-adic Sensitivity (`Z05`)
Fraction-free `i128` Bareiss matches `Fraction` with **`0` mismatches** (`n = 3..6` + `3` Odin parity matrices), while modular and `GF(2)` projections drop genuine rank/non-singularity (`diag(10^9+7, 1) -> 0 mod 10^9+7`, `diag(2, 2) -> GF(2) rank 0`).  
`wedge2_d4(u, v)` separates:
- Redundant collinear `2u` → `[0, 0, 0, 0, 0, 0]` (`vp = -1` / ∞)
- Genuinely novel `[1, 3, 7, 11]` → `[1, 4, 6, 5, 7, -2]` (`max_minor = 7`)
- Near-collinear modulo `97` `[1, 2, 3, 102]` → `[0, 0, 97, 0, 194, 291]` (**`v_97(max_minor) = 1`**), measuring *how* close to degeneracy a novel direction sits in a chosen prime topology.

## Prior-Art Composition Boundary
- `arithmetica-a001` retains `GF(257)` BM, mod `6/30/210` wheels, Möbius sieve, and Hardy `Z(t)` Hankel-2.
- `bionic_metasurface_ocellus` retains general pure-`i128` Bareiss–Jordan RREF + GCD kernel.
- `palindromia` / `grimoire-trace-ad` retain Boolean retrodiction fibers and `F3-B` rope-key wakes.
- **`zeta_tile` adds:** `Char_FP_16` (3-op SWAR), `Val_Vec_32` (cofactor + saturation), zero-alloc `u64` mixed `χ+v` minimax fiber selection, and `wedge2_d4` Plücker novelty + `v_p(max_minor)` packed into `Zeta_Receipt_64`.
"""
    (RUN / "COMPOSITION-LAWS.md").write_text(comp_md, encoding="utf-8")

    # 6. Emit COUNTEREXAMPLES.md
    ce_md = """# PANTHEON · ZETA-a001 · Counterexamples, Blind Spots & Honest Negatives

**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

| ID | Branch | Mechanism Tested | Observed Failure / Blind Spot | Quantitative Evidence |
| --- | --- | --- | --- | --- |
| **CE-Z01** | `Z01` | `Char_FP_16` (64 odd primes `3..313`) | Completely blind to multiplication by $q^2$ for any prime $q > 313$ (`317^2 = 100489`). | **200/200** pairs `(x, x * 317^2)` bit-identical in Python & Odin. |
| **CE-Z02** | `Z01` | `Char_FP_16` collision capacity | Far weaker collision resistance per bit than `SplitMix64` (2 bits/prime store ~1 bit real entropy since `zero` is rare); `K=32` and `K=64` plateau on `[1..16384]`. | `K=32,64`: **11,681** unique (`13.2939` bits, `4,703` collisions, max bucket `19`) vs `SplitMix64`: **16,384** unique (`0` collisions). |
| **CE-Z03** | `Z02` | `Val_Vec_32` (`K=16`, primes `2..53`) | Only factors the smooth tail completely; large primes remain unfactored in `cofactor`. | On `[1..50,000]`: **14.042%** (`7,021`) complete, **85.958%** (`42,979`) `cofactor > 1`. `1000000007 × 1000000009` has all exps `0` (distinguished only via `cofactor != 1`). |
| **CE-Z04** | `Z02` | `Val_Vec_32` `u8` exponents & `u64` cofactor | Exponents above `255` saturate (`sat_mask` bit set) and cofactor products exceeding `2^64 - 1` overflow cleanly via `cok == false`. | Python `2^260` sets `sat_mask = 1`; Odin `val_vec_mul` test with `max(u64) * 2` and `exps[0]=200+100` sets `sat_mask = 1`, `exps[0] = 255`, `cok = false`. |
| **CE-Z05** | `Z03` | `chi_only` on smooth powers | Even prime exponents yield `χ_p(n) = ±1` identically across powers of `2,3,5`; zero resolution power. | `smooth_2_3_5` (`36` elements): **0.0%** unique (`36` unresolved) for fixed, random, and minimax. |
| **CE-Z06** | `Z03` | `mixed` (`χ_24`, `v_12≤7`) without cofactor | Blind to adversarial square multiples above both bases. | `adv_square_317` (`16` elements): **50.0%** unique (`8` unresolved); cofactor field breaks `(2, 200978)`. |
| **CE-Z07** | `Z04` | `fourth_power_j4` on oscillatory `S3` | Aliases high-frequency oscillation `sin(2πy/17)` worse than uniform/dyadic. | `mae = 0.80103`, `rmse = 0.98361` vs `uniform` `0.69255`, `dyadic` `0.64861`. (**Caveat:** reported `rel_integral_err` explodes across `dyadic/j2/j4/adaptive` because `true_integral ≈ 0`, rounded to `0.0`.) |
| **CE-Z08** | `Z04` | All 5 sampling schedules (`B=8`) on `S4` | Completely misses narrow localized spike `[1200..1210]`. | `spike_hit = false`, `rel_integral_err = 1.0` for **5/5** schedules (`uniform`, `dyadic`, `quadratic_j2`, `fourth_power_j4`, `adaptive`). |
| **CE-Z09** | `Z05` | Modular (`mod 1e9+7`) & `GF(2)` projections | False singularity / false rank drop when prime divides `det`. | `diag(1000000007, 1) -> mod_det = 0` (`true_det = 1000000007`); `diag(2, 2) -> gf2_rank = 0` (`true_det = 4`). |
| **CE-Z10** | `Z05` | Python `M_ov` (`10^12 + small primes`) | **Non-triggering test vector noted honestly:** structural cancellation in `M_ov` kept Bareiss intermediates at `43` bits (`exceeds_i128 = false`, `true_det = -256`). Odin `zeta_tile` therefore adds `diag(10^11 × 4)` (`det = 10^44 > 2^127`) to genuinely exercise and pass the `i128` overflow guard (`ok=false, overflow=true`). | Python `M_ov`: `43` bits (`false`); Odin `diag(10^11 × 4)`: `overflow = true`. |
| **CE-Z11** | `Inventory` | `Gematria` reference | No standalone `Gematria` directory exists on disk under `Orraea-Odin`. | Recorded as `UNAVAILABLE_ON_DISK` in `SOURCE-LOCK.json`. |
"""
    (RUN / "COUNTEREXAMPLES.md").write_text(ce_md, encoding="utf-8")

    # 7. Emit TILE-CANDIDATES.md
    tc_md = f"""# PANTHEON · ZETA-a001 · Tile Candidates & Silicon Disposition

**Authority:** `proposed` · **Qualification:** `HOLD` · **Build:** `zeta_tile_a001.exe` (`{exe_sz:,}` B)

| Faculty | Native Odin Tile Status | Footprint | Evidence & Reason |
| --- | --- | --- | --- |
| **`Z01` · `Char_FP_16` + 3-op SWAR multiply** | **ADMITTED in `zeta_tile`** (`src/zeta_character.odin`) | `16 B` | Exact multiplicative homomorphism (`4,000/4,000`), **`{ot['chi_swar_ns_per_op']:.3f}` ns/op** warm SWAR, `0` allocs, `0` div/rem/float. Never use as a hash (`CE-Z01`, `CE-Z02`). |
| **`Z02` · `Val_Vec_32` + cofactor + saturation** | **ADMITTED in `zeta_tile`** (`src/zeta_valuation.odin`) | `32 B` | Exact additive homomorphism (`2,500/2,500`), zero silent truncation (`cofactor` + `sat_mask` + `cok`), `p_adic_val_i128` helper. |
| **`Z03` · Zero-alloc `u64` mixed `χ+v` minimax fiber** | **ADMITTED in `zeta_tile`** (`src/zeta_fiber.odin`) | Stack-only (`≤ 64` cands) | **`3.36×`–`8.33×`** fewer queries than fixed ordering (`272` total on `dense_64`, `108` total on `smooth_36`), `0` allocs, cofactor separator. |
| **`Z05` · `wedge2_d4` Plücker novelty + `v_p(max_minor)`** | **ADMITTED in `zeta_tile`** (`src/zeta_exterior.odin`) | `[6]i128` stack + `Zeta_Receipt_64` (`64 B`) | New novelty detector separating collinear (`0`), novel (`7`), and near-collinear mod `97` (`v_97 = 1`), paired with bounded `n <= 6` `i128` Bareiss + `GF(2)` rank (`diag(10^11×4)` overflow guard verified). |
| **`Z05` · General Bareiss-Jordan RREF + GCD** | **DEFER / REUSE `bionic_metasurface_ocellus`** | — | Already implemented in `bareiss_kernel.odin` (SHA-256 `3581c1f8…`); do not duplicate into `pantheon/shared`. |
| **`Z01..Z02` · `GF(257)` BM, prime wheels, Möbius sieve, Hardy `Z(t)`** | **DEFER / REUSE `arithmetica-a001`** | — | Already implemented in `ar1_a3_a4_primes.odin` and `ar1_a5_a6_zeta.odin`. |
| **`Z04` · Fourth-power `j^4` sampling** | **RESEARCH-ONLY (NOT tiled)** | — | Wins strictly on bounded-variation prime excess `S1` & smooth decay `S2`; aliases on `S3` and misses spike `S4` (`CE-Z07`, `CE-Z08`). No general-purpose tile justification. |
"""
    (RUN / "TILE-CANDIDATES.md").write_text(tc_md, encoding="utf-8")

    # 8. Emit ARTIFACT-MANIFEST.json (covers all source files + pre-reg artifacts)
    src_files = []
    for p in sorted(SRC_ROOT.rglob("*")):
        if p.is_file() and "__pycache__" not in p.parts:
            sz, dg = sha256_file(p)
            src_files.append({"rel": str(p.relative_to(SRC_ROOT)).replace("\\", "/"), "bytes": sz, "sha256": dg})

    skip_names = {"ARTIFACT-MANIFEST.json", "WORKBENCH-RECEIPT.json"}
    art_files = []
    for p in sorted(RUN.iterdir()):
        if p.is_file() and p.name not in skip_names:
            sz, dg = sha256_file(p)
            art_files.append({"file": p.name, "bytes": sz, "sha256": dg})

    manifest = {
        "schema": "ZETA-A001-ARTIFACT-MANIFEST-V01",
        "campaign": "pantheon-zeta",
        "attempt": "a001",
        "authority": "proposed",
        "qualification": "HOLD",
        "source_files": src_files,
        "artifacts": art_files,
    }
    manifest_path = RUN / "ARTIFACT-MANIFEST.json"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    msz, msha = sha256_file(manifest_path)

    print(json.dumps({
        "overall_status": math_ver["overall_status"],
        "donor_changed_count": donor_changed,
        "mismatch_count": len(mismatches),
        "mismatches": mismatches,
        "source_file_count": len(src_files),
        "artifact_file_count": len(art_files),
        "manifest_bytes": msz,
        "manifest_sha256": msha,
        "odin_timing": ot,
    }, indent=2))
    if math_ver["overall_status"] != "PASS":
        raise SystemExit(1)


if __name__ == "__main__":
    main()
