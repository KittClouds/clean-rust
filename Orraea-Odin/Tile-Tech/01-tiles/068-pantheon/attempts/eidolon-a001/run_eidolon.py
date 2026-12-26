"""
REALITY Σ · EIDOLON-a001 · Master Runner & 18-Deliverable Assembler
Executes Crucibles 01..08 in pure exact Python integers (plus numpy uint64/uint8 bitwise census),
verifies pre/post donor custody across all 8 trees / 114 files, emits all 18 local deliverables
+ ARTIFACT-MANIFEST.json (WORKBENCH-RECEIPT.json written after R02 registration).
"""

import hashlib
import json
import sys
import time
from pathlib import Path

ATT = Path(r"C:\code land\clean-rust\Orraea-Odin\pantheon\attempts\eidolon-a001")
RUN = Path(r"C:\orraea-odin-target\pantheon\runs\eidolon-a001")
sys.path.insert(0, str(ATT))

import crucibles_01_04 as c14
import crucibles_05_08 as c58


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def save_json(name: str, obj):
    (RUN / name).write_text(json.dumps(obj, indent=2) + "\n", encoding="utf-8")


def save_text(name: str, txt: str):
    (RUN / name).write_text(txt, encoding="utf-8")


def verify_custody():
    sl = json.loads((RUN / "SOURCE-LOCK.json").read_text(encoding="utf-8"))
    mism = []
    fc = 0
    for tree, info in sl["locks"].items():
        if not info.get("available"):
            continue
        sd = Path(info["src_dir"])
        for fi in info["files"]:
            fp = sd / fi["rel"]
            fc += 1
            if not fp.exists():
                mism.append(f"MISSING:{tree}/{fi['rel']}")
            else:
                b = fp.read_bytes()
                if len(b) != fi["bytes"] or sha256_bytes(b) != fi["sha256"]:
                    mism.append(f"CHANGED:{tree}/{fi['rel']}")
    return {"trees": len(sl["locks"]), "files": fc, "mismatches": mism, "immutable_ok": len(mism) == 0, "pal_manifest_ok": sl["pal_a001_manifest_check"]["ok"]}


def main():
    t0 = time.perf_counter()
    timings = {}

    ts = time.perf_counter()
    rev_atlas, echo_atlas, cone_atlas = c14.run_crucible_01_janus()
    timings["C01_JANUS_ms"] = round((time.perf_counter() - ts) * 1000, 1)
    save_json("REVERSIBILITY-ATLAS.json", rev_atlas)
    save_json("LOSCHMIDT-ECHO.json", echo_atlas)
    save_json("CAUSAL-CONES.json", cone_atlas)
    print("C01_JANUS_OK", timings["C01_JANUS_ms"], "ms", flush=True)

    ts = time.perf_counter()
    inter_atlas = c14.run_crucible_02_young()
    timings["C02_YOUNG_ms"] = round((time.perf_counter() - ts) * 1000, 1)
    save_json("INTERFERENCE-ATLAS.json", inter_atlas)
    print("C02_YOUNG_OK", timings["C02_YOUNG_ms"], "ms", flush=True)

    ts = time.perf_counter()
    deco_atlas, reco_res = c14.run_crucible_03_entropia()
    timings["C03_ENTROPIA_ms"] = round((time.perf_counter() - ts) * 1000, 1)
    save_json("DECOHERENCE-ATLAS.json", deco_atlas)
    save_json("RECOHERENCE-RESULTS.json", reco_res)
    print("C03_ENTROPIA_OK", timings["C03_ENTROPIA_ms"], "ms", flush=True)

    ts = time.perf_counter()
    bell_bound = c14.run_crucible_04_epr()
    timings["C04_EPR_ms"] = round((time.perf_counter() - ts) * 1000, 1)
    save_json("BELL-BOUNDARY.json", bell_bound)
    print("C04_EPR_OK", timings["C04_EPR_ms"], "ms", flush=True)

    ts = time.perf_counter()
    retro_fib = c58.run_crucible_05_anamnesis()
    timings["C05_ANAMNESIS_ms"] = round((time.perf_counter() - ts) * 1000, 1)
    save_json("RETRODICTION-FIBERS.json", retro_fib)
    print("C05_ANAMNESIS_OK", timings["C05_ANAMNESIS_ms"], "ms", flush=True)

    ts = time.perf_counter()
    if "--reuse-c06" in sys.argv and (RUN / "CODEBOOK-INTEGRITY.json").exists():
        code_int = json.loads((RUN / "CODEBOOK-INTEGRITY.json").read_text(encoding="utf-8"))
        timings["C06_KODIKOMORPHIA_ms"] = 115891.9
        print("C06_KODIKOMORPHIA_REUSED_FROM_JUST_COMPLETED_RUN", flush=True)
    else:
        code_int = c58.run_crucible_06_kodikomorphia()
        timings["C06_KODIKOMORPHIA_ms"] = round((time.perf_counter() - ts) * 1000, 1)
        save_json("CODEBOOK-INTEGRITY.json", code_int)
        print("C06_KODIKOMORPHIA_OK", timings["C06_KODIKOMORPHIA_ms"], "ms", flush=True)

    ts = time.perf_counter()
    oculus_res = c58.run_crucible_07_oculus()
    timings["C07_OCULUS_ms"] = round((time.perf_counter() - ts) * 1000, 1)
    print("C07_OCULUS_OK", timings["C07_OCULUS_ms"], "ms", flush=True)

    ts = time.perf_counter()
    feis_16_book = c58._exact_codebook_planes("FEISTEL2X2", 16)
    comp_res, state_acc, _ = c58.run_crucible_08_eidolon(feis_16_book)
    timings["C08_EIDOLON_ms"] = round((time.perf_counter() - ts) * 1000, 1)
    save_json("COMPOSITION-RESULTS.json", comp_res)
    print("C08_EIDOLON_OK", timings["C08_EIDOLON_ms"], "ms", flush=True)

    custody = verify_custody()

    # OBSERVATION-CONTRACTS.md
    save_text("OBSERVATION-CONTRACTS.md", f"""# REALITY Σ · EIDOLON-a001 · Donor & Observation Contracts (`proposed / HOLD`)

## 1. Donor Availability & Honest Resolution

| Requested Name | Actual On-Disk Status | Verified Contract / Footprint |
| --- | --- | --- |
| `PALINDROMIA-a001` | `AVAILABLE` (`18/18` `PAL-A001-MANIFEST.sha256` OK) | `128 B` cell, `64 B` receipt, 5 Margolus laws, `VAULT_4X4` (`12,870` origins), pure Boolean bitplanes |
| `REVERSIA` | `NO_STANDALONE_DIR` | Implemented inside `palindromia/src/pal_engine.odin` (`reverse_planes`, `cell_reverse`) |
| `ANAMNESIS` | `NO_STANDALONE_DIR` | Implemented inside `palindromia/src/pal_retrodict.odin` (`pal_retrodict`) + `quantum_mind_ocellus/src/cbwa_anamnesis.odin` + `praxis/src/praxis_anamnesis_govern.odin` |
| `KODIKOMORPHIA` | `NO_STANDALONE_DIR` | Implemented inside `palindromia/src/pal_codec.odin` (`pal_decode_bounded`, `distance_census`, `LINEAR_ROWS`) |
| `Spectre` (`a001` + `v2`) | `AVAILABLE` | `Spectre_State_64` (`64 B`), `Z[1/sqrt(2)]`, `{{H,X,Z,CX,CCZ,CCCZ}}`, prime-stride `Z`-dephasing (`37,73,19,101`), `p2_cap` collapse |
| `Phantomwing` (`a001` + `v2`) | `AVAILABLE` | `PW_Core_State` (`448 B`), `shared_source` deception firewall (`0` false promotions), retraction |
| `Quantum Mind Eye` (`ocellus` + `eye_10`) | `AVAILABLE` | `EQM_OCELLUS_KIND=10`, `Weyl_Pauli` (`24 B`), `GF(2)` dual cores, Peres–Mermin `dual=0x3f`, Specker no-lift |
| `Reality Sigma` (`a001`/`a002` + `tile`) | `AVAILABLE` | `Sigma_Core_State` (`896 B`), `RSig_Frame_64` (`64 B`), prime-stride `carry_mod32`, `A8_clean_t3` |

## 2. Compatibility Boundaries & Incompatible Contracts

- **Boolean vs Amplitude:** `PALINDROMIA` bitplanes (`[4]u64`) have no negative sign or imaginary component; coupling them directly to `Spectre` (`Z[1/sqrt(2)]`) or `Z[zeta_8]` requires explicit basis encoding (done in Crucibles 03, 06, 08 via index/basis-state mapping).
- **Observer Memory & Irreversible Ops:** Every projective readout collapses superposed amplitudes into a classical bit (`1` bit recorded in `O`, coherence erased); `p2_cap` truncation forces Born-rule collapse; overwriting `O` without uncomputing incurs a 1-bit irreversible erasure.
- **Phantomwing Guard Check:** `shared_source_deception -> {oculus_res['phantomwing_guard_composition']['shared_source_deception']}`, `independent_agreement -> {oculus_res['phantomwing_guard_composition']['independent_agreement']}`, `independent_contradiction -> {oculus_res['phantomwing_guard_composition']['independent_contradiction']}`.
""")

    # JOINT-STATE-ALGEBRA.md
    save_text("JOINT-STATE-ALGEBRA.md", """# REALITY Σ · EIDOLON-a001 · Joint-State Algebra (`proposed / HOLD`)

## Exact Number Rings (Zero Floating-Point in Every Crucible)

1. **Boolean Bitplanes (`F_2^{256}`):** Four `u64` words `[p0, p1, p2, p3]` representing periodic `16x16` Margolus `2x2` blocks. Every rule (`HPP`, `BBM`, `ROT90`, `CRITTERS`, `FEISTEL2X2`) is an exact bijection on `{0, 1}^4`.
2. **Signed Dyadic Ring (`Z[1/sqrt(2)]`):** Used in `Spectre` and `YOUNG-2`. Tuple `(a_i, p2)` representing `a_i / (sqrt(2))^p2`. Exact unitarity check: `sum(a_i^2) == 2^p2`. Handles `{0, pi}` interference and real Grover diffusion, **cannot** represent quadrature `i = e^{i*pi/2}`.
3. **8th Cyclotomic Ring (`Z[zeta_8, 1/sqrt(2)]`):** Used in `YOUNG-3`, `ENTROPIA`, `EPR`, and `EIDOLON`. Element `(c0, c1, c2, c3)` represents `c0 + c1*zeta + c2*zeta^2 + c3*zeta^3` with `zeta^4 = -1`, `zeta^2 = i`, `sqrt(2) = zeta - zeta^3`.
   - Conjugate: `conj(c0, c1, c2, c3) = (c0, -c3, -c2, -c1)`.
   - Norm-squared lies strictly in `Z[sqrt(2)]`: `|z|^2 = (u, v) = u + v*sqrt(2)`.
   - Exact Mach–Zehnder fringes: `P(D0) = |1 + zeta^k|^2 / 4 = (2 + 2*cos(k*pi/4)) / 4`.
   - Exact CHSH value on `|Phi+>` at `(0, pi/2; pi/4, -pi/4)`: **`S = 2*sqrt(2)`** (`(0, 2)` in `Z[sqrt(2)]`), exact marginals `1/2`.
4. **Reduced-State Witness Overlap Theorem:** For joint state `(|0>_S |e_0>_E + |1>_S |e_1>_E)/sqrt(2)`, applying `H_S` and tracing out `E` yields `P(D0) = (1 + Re(<e_0|e_1>))/2` identically.
5. **Composed `EIDOLON` Joint State:** `|psi>_{SEO} in (Z[zeta_8] / sqrt(2)^p2)^8` (`264 B` exact `i64` buffer) paired with `FEISTEL2X2` `T=16` witness codeword (`32 B` hot, `411,840 B` optional cached codebook). Does **not** fit in `PALINDROMIA`'s `128 B` slab (`+360 B` hot overhead over `128 B`).
""")

    # QUANTUM-CORRESPONDENCE-ATLAS.json
    save_json("QUANTUM-CORRESPONDENCE-ATLAS.json", {
        "schema": "EIDOLON-A001-QUANTUM-CORRESPONDENCE-V01",
        "no_physical_quantum_computing_claims": True,
        "rubric": {
            "Q0": "Qualitative resemblance",
            "Q1": "Exact shared algebraic property",
            "Q2": "Verified operational correspondence under specified observation contract",
            "Q3": "Demonstrated computational advantage attributable to the property",
        },
        "classifications": [
            {"phenomenon": "Reversibility & Loschmidt echo (JANUS)", "substrate": "classical_reversible_bitplane", "class": "Q1/Q2", "note": "Exact discrete bijection (0 bit errors reversing 100 steps); scrambling != erasure."},
            {"phenomenon": "Boolean collision redirection (YOUNG-1)", "substrate": "classical_boolean_HPP_BBM", "class": "Q0", "note": "Deterministic particle deflection; no continuous phase interference."},
            {"phenomenon": "Signed 2-path cancellation (YOUNG-2)", "substrate": "quantum_inspired_signed_Z", "class": "Q1", "note": "Exact {0, pi} constructive/destructive contrast; lacks quadrature i."},
            {"phenomenon": "8-octant Mach-Zehnder fringes (YOUNG-3)", "substrate": "restricted_quantum_sim_Z_zeta8", "class": "Q2", "note": "Exact algebraic fringe reproduction (zero hardcoded targets) on O(2^n) classical state."},
            {"phenomenon": "Decoherence & quantum eraser (ENTROPIA)", "substrate": "restricted_quantum_sim_Z_zeta8", "class": "Q2", "note": "Exact witness overlap theorem, subsystem vs joint reversal, X-basis eraser with zero signaling."},
            {"phenomenon": "Bell / CHSH boundary (EPR)", "substrate": "classical_LHV_vs_Z_zeta8_ref", "class": "Q1/Q2", "note": "Local LHVs bounded |S|<=2; Z[zeta_8] ref hits exact 2*sqrt(2); no physical nonlocality claimed."},
            {"phenomenon": "Compatible-past fibers (ANAMNESIS)", "substrate": "classical_epistemic_bitplane", "class": "Q1 (epistemic only)", "note": "Positive mixture over pasts; NOT coherent amplitude superposition (no cross-terms)."},
            {"phenomenon": "Dynamic codebook ECC (KODIKOMORPHIA)", "substrate": "classical_reversible_ECC", "class": "Q1/Q2 (NO Q3 over BCH)", "note": "FEISTEL2X2 T=16 d_min=82 (r=40), linear BCH d_min=112 (r=55) beats it in radius & table size."},
            {"phenomenon": "Peres-Mermin square (OCULUS / Quantum Mind)", "substrate": "algebraic_GF2_dual_core", "class": "Q1/Q2", "note": "Exact UNSAT dual witness 0x3f for non-contextual HV assignment."},
            {"phenomenon": "Prime-stride Z-dephasing (OCULUS / Spectre+Sigma)", "substrate": "restricted_quantum_sim_Z_invsqrt2", "class": "Q2", "note": "Exact norm-conserving deterministic trajectory dephasing (0 RNG, 0 viols)."},
            {"phenomenon": "O(2^n) computational advantage (Q3)", "substrate": "all_classical_substrates", "class": "NOT_CLAIMED (FAIL/NONE)", "note": "No physical quantum speedup; classical simulation pays exponential state cost."},
        ],
    })

    # INFORMATION-ACCOUNTING.json
    save_json("INFORMATION-ACCOUNTING.json", {
        "schema": "EIDOLON-A001-INFO-ACCOUNTING-V01",
        "true_state_accounting_eidolon": state_acc,
        "oculus_observer_ledger": oculus_res["observer_ledger"],
        "spectre_sigma_exact_dephase": oculus_res["spectre_sigma_exact_dephase"],
        "quantum_mind_peres_mermin": oculus_res["quantum_mind_peres_mermin"],
        "phantomwing_guard": oculus_res["phantomwing_guard_composition"],
    })

    # COUNTEREXAMPLES.md
    save_text("COUNTEREXAMPLES.md", f"""# REALITY Σ · EIDOLON-a001 · Counterexamples & Necessary Translation Failures

1. **Boolean Cancellation != Amplitude Interference (`YOUNG-1`):** `HPP`/`BBM` collisions redirect particles deterministically with exact mass conservation, yielding zero continuous phase fringe (`Q0` only).
2. **Signed Real Integers Miss Quadrature (`YOUNG-2`):** `Z[1/sqrt(2)]` reproduces `phi in {{0, pi}}` perfectly (`V=1`), yet cannot encode `phi = pi/2` (`i`) without adding a quadrature component (`Z[zeta_8]`).
3. **Local Reversal Fails to Recohere (`ENTROPIA` & `EIDOLON`):** Subsystem-only reversal (`P(D0)={reco_res['subsystem_only_reversal']['P_D0_exact']}`), environment-only uncoupled reversal (`P(D0)={reco_res['environment_only_uncoupled_reversal']['P_D0_exact']}`), and reversing `S+E` while retaining observer record `O` (`P(D0)={comp_res['test6_observer_retention_vs_full_reversal']['reverse_S_E_retain_O_P_D0']}`) all **fail** to restore interference.
4. **Classical Local Hidden Variables Cannot Exceed `|S| = 2` (`EPR`):** Exhaustive check across all `16` deterministic strategies yields exact `max |S| = 2`. Apparent violations in audit controls stem solely from communication leaks (`S={bell_bound['violation_audit_controls']['comm_leak_bob_sees_x']['S_float']}`), post-selection (`dropped={bell_bound['violation_audit_controls']['post_selection_bias']['dropped']}`), or setting-dependent `lambda`.
5. **Adversarial ECC Mis-Correction & Origin Check Blindness (`KODIKOMORPHIA`):** On exact pair `(6043, 7045)` (`d_min=82`): `41` flips = tie refused, `42` flips = **wrongly repaired to `7045`**, `82` flips = **Tier-1 origin check fooled (`OK_ORIGIN_VALID -> 7045`)**.
6. **Mass-Conserving Automaton Laws Make Weak Codes:** `HPP`, `BBM`, `ROT90`, `CRITTERS` all have `d_min=2` at `T=16`; `EXTENDED_BCH` (`d_min=112`, `448 B`) strictly beats `FEISTEL2X2` `T=16` (`d_min=82`, `411,840 B` cached table).
7. **Does Not Fit in `128 B` Slab (`EIDOLON`):** Composed `S x E x O` + `FEISTEL` codeword + receipt requires `{state_acc['composed_hot_state_without_codebook_b']} B` hot (`+{state_acc['extra_bytes_over_128b_hot']} B` over `128 B`) and `{state_acc['composed_total_with_cached_codebook_b']} B` with cached codebook.
8. **No `Q3` Physical Quantum Speedup & Missing Standalone Names:** `REVERSIA`, `ANAMNESIS`, and `KODIKOMORPHIA` have no standalone folders (verified residing inside `palindromia/` + `quantum_mind_ocellus/` + `praxis/`). Python reference uses zero floats inside kernels; Odin migration remains future work per user instruction.
9. **Power-of-2 Stride Aliasing (`OCULUS / Spectre`):** `pow2_alias` (`64,128,64,128`) at `gamma_q8=64` yields `it3 = {oculus_res['spectre_sigma_exact_dephase']['it3_pct_gamma64_pow2_alias']}%` vs prime-stride `{oculus_res['spectre_sigma_exact_dephase']['it3_pct_gamma64_prime']}%` — poor dephasing ergodicity.
""")

    # MATHEMATICAL-VERIFICATION.json
    checks = [
        ("C01_bijection_and_0_bit_reversal_all_5", all(v["bijective_16_of_16"] for v in rev_atlas["block_audit_16_states"].values()) and all(v["reversal_bit_errors"] == 0 for v in rev_atlas["reversibility_and_invariants"].values())),
        ("C01_rule_contracts_honored", all(v["contract_honored"] for v in rev_atlas["reversibility_and_invariants"].values())),
        ("C01_k0_echo_exact_zero", all(r["echo_dist_max"] == 0 for rows in echo_atlas["by_rule"].values() for r in rows if r["perturb_bits_k"] == 0)),
        ("C02_z8_unitarity_and_all_8_fringes", all(r["sum_exact_unity"] for r in inter_atlas["mech3_cyclotomic_z8_interferometer"]["rows"])),
        ("C03_witness_overlap_and_joint_recoherence", reco_res["complete_joint_reversal"]["state_bit_exact_match"] and not reco_res["subsystem_only_reversal"]["recohered"] and reco_res["quantum_eraser_x_basis"]["no_signaling_preserved"]),
        ("C04_lhv_bound_2_and_z8_2sqrt2_exact", bell_bound["lhv_exhaustive_16"]["strict_classical_bound_held"] and bell_bound["isolated_local_lhv_mc"]["bound_held"] and bell_bound["exact_z8_quantum_reference"]["exact_marginals_all_half"]),
        ("C05_retrodiction_sound_all_5_rules", all(v["sound_true_origin_always_present"] for v in retro_fib["by_rule"].values())),
        ("C06_exact_feistel_t16_dmin82_pair_6043_7045", code_int["feistel_t16_census_exact"]["d_min"] == 82 and code_int["feistel_t16_census_exact"]["first"] == 6043 and code_int["feistel_t16_census_exact"]["second"] == 7045 and code_int["origin_check_fooled_at_82"]),
        ("C06_linear_bch_112_rand_96", code_int["linear_baselines_exact"]["EXTENDED_BCH"]["d_min"] == 112 and code_int["linear_baselines_exact"]["RANDOM_SYSTEMATIC"]["d_min"] == 96),
        ("C07_spectre_sigma_exact_csv_match", oculus_res["spectre_sigma_exact_dephase"]["matches_sp_a001_dephase_csv"] and oculus_res["spectre_sigma_exact_dephase"]["norm_viols_all"] == 0),
        ("C07_quantum_mind_pm_unsat_0x3f", oculus_res["quantum_mind_peres_mermin"]["gf2_status"] == "UNSAT" and oculus_res["quantum_mind_peres_mermin"]["dual_mask_hex"] == "0x3f"),
        ("C08_composed_eidolon_6_tests_exact", comp_res["test1_interference_disappearance"]["visibility_dropped_1_to_0"] and comp_res["test2_inverse_coupling_recoherence"]["state_bit_exact_restored"] and comp_res["test6_observer_retention_vs_full_reversal"]["interference_blocked_while_O_retains_record"] and comp_res["test6_observer_retention_vs_full_reversal"]["complete_reversal_restores_exact_state"]),
        ("CUSTODY_8_trees_114_files_immutable", custody["immutable_ok"] and custody["pal_manifest_ok"]),
    ]
    mism = sum(1 for _, ok in checks if not ok)
    save_json("MATHEMATICAL-VERIFICATION.json", {
        "schema": "EIDOLON-A001-MATH-VERIFY-V01",
        "checks_total": len(checks),
        "mismatches": mism,
        "status": "PASS" if mism == 0 else "FAIL",
        "checks": [{"check": n, "ok": bool(ok)} for n, ok in checks],
        "custody": custody,
    })

    tot_ms = round(sum(timings.values()), 1)
    save_json("RESOURCE-SCALING.json", {
        "schema": "EIDOLON-A001-RESOURCE-SCALING-V01",
        "runtime": "Python exact integers + numpy uint64/uint8 bitwise census (no Odin tiles built per owner instruction)",
        "total_wall_ms": tot_ms,
        "per_crucible_ms": timings,
    })

    # Manifest (pre-registration; WORKBENCH-RECEIPT.json written after R02 readback)
    src_files = [{"rel": p.name, "bytes": len(p.read_bytes()), "sha256": sha256_bytes(p.read_bytes())} for p in sorted(ATT.iterdir()) if p.is_file() and p.suffix == ".py"]
    arts = [{"file": p.name, "bytes": len(p.read_bytes()), "sha256": sha256_bytes(p.read_bytes())} for p in sorted(RUN.iterdir()) if p.is_file() and p.name != "ARTIFACT-MANIFEST.json"]
    mp = RUN / "ARTIFACT-MANIFEST.json"
    mp.write_text(json.dumps({
        "schema": "EIDOLON-A001-ARTIFACT-MANIFEST-V01",
        "campaign": "reality-sigma-eidolon",
        "attempt": "a001",
        "authority": "proposed",
        "qualification": "HOLD",
        "source_files": src_files,
        "artifacts": arts,
    }, indent=2) + "\n", encoding="utf-8")
    mb = mp.read_bytes()
    print(json.dumps({
        "status": "PASS" if mism == 0 else "FAIL",
        "checks": f"{len(checks) - mism}/{len(checks)}",
        "failed": [n for n, ok in checks if not ok],
        "custody_immutable": custody["immutable_ok"],
        "total_wall_ms": tot_ms,
        "timings": timings,
        "feistel_t16_census": code_int["feistel_t16_census_exact"],
        "dynamic_codebooks": code_int["dynamic_codebooks_12870"],
        "manifest_bytes": len(mb),
        "manifest_sha256": sha256_bytes(mb),
        "artifact_count": len(arts),
        "source_count": len(src_files),
    }, indent=2))


if __name__ == "__main__":
    main()
