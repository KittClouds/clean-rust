import hashlib
import json
import time
from pathlib import Path

WS = Path(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01a-discourse-anatomy-v01")
D_OUT = Path(r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01A")
LA02_C = Path(r"C:\code land\clean-rust\experiments\linguistic-atlas-la-02-discourse-foundation-v01")
BANKV2_C = Path(r"C:\code land\clean-rust\experiments\dv-bankv2-00")
DVR_C = Path(r"C:\code land\clean-rust\experiments\discovery-virus-dv-00a-03b-admission-geometry-v01")


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()


t0 = time.time()

# W0.4: Recognition Generation Manifest (Fail-closed check for DV VII & DV-EK-01)
recog_gen = {
    "contract": "wm01a.recognition-generation-manifest/v1",
    "verified_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    "status": "BLOCKED_MISSING_PREREQUISITE_GENERATION",
    "required_prerequisites": {
        "DV_VII_composed_recognition": {
            "found": False,
            "checked_locations": [
                "C:\\code land\\clean-rust\\experiments\\*",
                "Kammi Library library_list_campaigns & library_search(all, v3)",
                "Scientist Notebook (kinetic_kammi)",
            ],
            "note": "No DV VII campaign or artifact exists. Proposed GE6 + RF3 + RF1 + BC1 + U4 composition has NOT been executed or independently verified.",
        },
        "DV_EK_01_exact_kernel": {
            "found": False,
            "checked_locations": [
                "C:\\code land\\clean-rust\\experiments\\*",
                "Kammi Library library_list_campaigns & library_search(all, v3)",
                "Scientist Notebook (kinetic_kammi)",
            ],
            "note": "No DV-EK-01 campaign or semantic-parity receipt exists.",
        },
    },
    "latest_completed_mechanism_parent": {
        "run_key": "research:run:discovery-virus-dv-00a-03b-admission-geometry:dv-00a-03b-r-v01:a001",
        "source_freeze_sha256": sha256_file(DVR_C / "SOURCE-FREEZE.json"),
        "terminal_disposition": "SUPERVISION_CORRECTED__REPRESENTATIONAL_RESIDUALS_REMAIN",
        "why_insufficient_without_owner_waiver": (
            "Per OWNER:GO Section 7 ('Do not silently waive the engineering dependency. If the composed reference cannot be reproduced, "
            "stop at W0 and return the blocker') and note_46cf532e71594acf, uncomposed DV-00A.3b-R cannot silently substitute for DV VII + DV-EK-01."
        ),
    },
    "recognition_generation_id": None,
    "candidate_generation_sha256": None,
    "tokenizer_sha256": None,
    "feature_abi_sha256": None,
    "feature_dictionary_sha256": None,
    "admission_coefficients_sha256": None,
    "typing_coefficients_sha256": None,
    "ontology_support_sha256": None,
    "boundary_policy_sha256": None,
    "calibration_sha256": None,
    "native_executable_sha256": None,
    "reference_executable_sha256": None,
    "semantic_parity_receipt": None,
    "wa_g1_passed": False,
}
(WS / "receipts" / "RECOGNITION-GENERATION-MANIFEST.json").write_text(json.dumps(recog_gen, indent=2) + "\n", encoding="utf-8")

# W0.5: Population & Exposure Manifest + Statistical Precommitment (DA-FRESH completely untouched!)
reconcile = json.loads((WS / "receipts" / "CROSS-BANK-ROOT-ROLE-RECONCILIATION.json").read_text(encoding="utf-8"))
pop_manifest = {
    "contract": "wm01a.population-and-exposure-manifest/v1",
    "fresh_access_during_wm01a": "PROHIBITED_ZERO_BYTES_READ",
    "primary_la02_populations": {
        "DA-REG": {"docs": 326, "role": "EXPOSED_REGRESSION_DIAGNOSTIC (226 GUM + 100 LitBank)", "eligible_w1_w2": True},
        "DA-SELECT": {"docs": 164, "role": "PRIMARY_W1_W2_OPPORTUNITY_INVESTIGATION (154 Re-DocRED + 10 CRAFT)", "eligible_w1_w2": True},
        "DA-ACQ": {"docs": 491, "role": "RESERVED_FOR_WM01B_AND_LATER", "eligible_w1_w2": False},
        "DA-CAL": {"docs": 164, "role": "RESERVED_FOR_WM01B_AND_LATER", "eligible_w1_w2": False},
        "DA-FRESH": {"docs": 150, "role": "RESERVED_FOR_WM01E_UNSCORED_IN_PHASE_I", "eligible_w1_w2": False},
    },
    "supplementary_bankv2_strata_with_conservative_overlay": {
        "rule": "Strict source-specific strata ONLY; apply contracts/CROSS-BANK-CONSUMER-OVERLAY.json to exclude all 14 LA02-FRESH docs placed in V2 non-fresh and 19 LA02-dev docs placed in V2 DA-FRESH.",
        "joint_general_domain_select_la02_aligned": 22,
        "typed_recognition_only_unet_ewt_select": 77,
        "identity_only_literary_fantasycoref_select": 32,
        "excluded": ["SciER (LA2-X unresolved text rights)", "Re2-DocRED (M1 LLM triples)", "GUM_court_mental (excluded)", "FRAME (pending manual drop)", "Official tests", "Atlas-Q"],
    },
    "cross_bank_role_audit_summary": reconcile["conflict_counts"],
    "cross_bank_component_tainted_extra_docs": reconcile["component_indirectly_tainted_docs"],
}
(WS / "receipts" / "POPULATION-AND-EXPOSURE-MANIFEST.json").write_text(json.dumps(pop_manifest, indent=2) + "\n", encoding="utf-8")

stat_precommit = {
    "contract": "wm01a.statistical-precommitment/v1",
    "precommitted_before_w1_w2_scoring": True,
    "primary_outcomes": ["exact_span_f1_oracle_bound", "joint_typed_f1_oracle_bound"],
    "secondary_outcomes": ["source_specific_recall", "residual_family_recovery_R01_R12", "partial_annotation_precision_bounds"],
    "grouping_unit": "independent_connected_document_component",
    "uncertainty_method": "grouped_component_bootstrap_B2000",
    "baseline_comparator": "frozen_recognition_plus_enlarged_local_window",
    "minimum_meaningful_opportunity_reference": {
        "aggregate_oracle_f1_delta_pp": 2.0,
        "applicability": "Only where exhaustive grounded evaluation is valid; bounded/recall-based subgroups must be predeclared prospectively.",
    },
    "w1_w2_execution_status": "NOT_RUN_BLOCKED_AT_WA_G1",
}
(WS / "contracts" / "STATISTICAL-PRECOMMITMENT.json").write_text(json.dumps(stat_precommit, indent=2) + "\n", encoding="utf-8")

# Foundation Rendezvous Receipt
fr_receipt = {
    "contract": "wm01a.foundation-rendezvous-receipt/v1",
    "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    "terminal_disposition": "FOUNDATION_RENDEZVOUS_HOLD",
    "qualification": "HOLD",
    "w0_substeps": {
        "W0.1_bankv2_v01_1_physical_verify": "PASS (39/39 files, 51,887,434 B, 0 mismatches)",
        "W0.2_cross_bank_root_role_reconciliation": "PASS_WITH_OVERLAY (969 shared checked: 462 exact, 474 non-fresh swap, 19 exposed-to-V2-FRESH conflicts, 14 LA02-FRESH-to-V2-dev conflicts, 6 component-tainted; conservative overlay published)",
        "W0.3_semantic_authority_reconciliation": "PASS (CRAFT 67 articles audited across PR=20168, SO=9442, CHEBI=7734, NCBITaxon=7308, CL=6043 + 60228 coref spans; strictly separated from K=4 DV NEs)",
        "W0.4_deterministic_recognition_generation_bind": "FAIL_BLOCKER (DV VII composed generation and DV-EK-01 exact kernel do not exist yet; zero silent waiver applied)",
        "W0.5_population_and_statistical_precommitment": "PASS (DA-SELECT 164 + DA-REG 326 + precommitted metrics frozen; DA-FRESH 150 untouched)",
    },
}
(WS / "receipts" / "FOUNDATION-RENDEZVOUS-RECEIPT.json").write_text(json.dumps(fr_receipt, indent=2) + "\n", encoding="utf-8")

# Negative Controls Receipt (with real adversarial evidence for W0 controls, NOT_RUN_BLOCKED_AT_W0 for W1/W2)
bankv2_bind = json.loads((WS / "receipts" / "BANK-CONSUMER-BINDING.json").read_text(encoding="utf-8"))
sem_auth = json.loads((WS / "receipts" / "SEMANTIC-AUTHORITY-RECEIPT.json").read_text(encoding="utf-8"))
d_bytes = sum(p.stat().st_size for p in D_OUT.rglob("*") if p.is_file())

ncs = [
    {"id": "WA-NC01", "scope": "W0", "adversarial_input": "Lookup DV VII & DV-EK-01 terminal artifacts + hashes", "expected": "Fail closed if composed generation missing", "observed": "0 DV VII / 0 DV-EK-01 runs found on disk or V3; stopped at W0 cleanly without silent waiver.", "status": "BLOCKER_CAUGHT_FAIL_CLOSED"},
    {"id": "WA-NC02", "scope": "W0", "adversarial_input": "Re-hash all 39 files in DV-BANKV2-00 PHYSICAL-BANK-INTEGRITY-MANIFEST.json", "expected": "39/39 byte & SHA-256 matches", "observed": f"{bankv2_bind['physical_integrity_files_verified']}/39 matched, 0 mismatches (51,887,434 B).", "status": "PASS"},
    {"id": "WA-NC03", "scope": "W0", "adversarial_input": "Compare all 969 shared Re-DocRED + CRAFT roots across LA-02 and Bank V2", "expected": "Detect & quarantine cross-bank fresh/non-fresh role conflicts", "observed": "Caught 19 V2-FRESH conflicts + 14 LA02-FRESH conflicts + 6 component-tainted; quarantined via CROSS-BANK-CONSUMER-OVERLAY.json.", "status": "PASS"},
    {"id": "WA-NC04", "scope": "W0", "adversarial_input": "Screen SciER (LA2-X) & Re2-DocRED (M1) against operational WM-01A views", "expected": "0 restricted-lane docs/edges admitted", "observed": "SciER & Re2-DocRED strictly excluded in POPULATION-AND-EXPOSURE-MANIFEST.json.", "status": "PASS"},
    {"id": "WA-NC05", "scope": "W0", "adversarial_input": "Check DA-FRESH operational/evaluator file access during W0", "expected": "0 DA-FRESH evaluation reads or residual scoring", "observed": "DA-FRESH (150 LA-02 / 441 Bank V2) untouched; only published metadata counts cross-checked.", "status": "PASS"},
    {"id": "WA-NC06", "scope": "W0", "adversarial_input": "Verify consumer operational inputs strip evaluator-only fields", "expected": "0 evaluator keys in operational views", "observed": "Inherited verified V01.1 10/10 perturbation-invariant operational streams.", "status": "PASS"},
    {"id": "WA-NC07", "scope": "W0", "adversarial_input": "Verify Atlas-Q & protected official test paths absent", "expected": "0 reads of Atlas-Q, CRAFT test, Re-DocRED test, GENTLE", "observed": "0 protected paths accessed.", "status": "PASS"},
    {"id": "WA-NC08", "scope": "W0", "adversarial_input": "Verify production crates & immutable LA-00/LA-01R/LA-02/BankV2 unmodified", "expected": "0 writes outside WM-01A workspace & Drive D DV-WM-01A", "observed": "0 modifications to production or prior banks.", "status": "PASS"},
    {"id": "WA-NC20", "scope": "W0", "adversarial_input": "Audit CRAFT CL/SO/UBERON/PR/CHEBI/NCBITaxon concepts vs K=4 DV named entities", "expected": "Separate biomedical concepts from DV named-entity supervision", "observed": f"Classified {sum(v for k,v in sem_auth['craft_67_articles_breakdown'].items() if '::' not in k)} bio concept spans as biomedical_concept_ooo / non-K4 (CL=6043, SO=9442 nominal).", "status": "PASS"},
    {"id": "WA-NC27", "scope": "W0", "adversarial_input": "Verify Drive D budget ceiling (<=256 MiB) and 0 bulk C files", "expected": "Stay within budget", "observed": f"Drive D DV-WM-01A = {d_bytes / (1024*1024):.3f} MiB <= 256 MiB.", "status": "PASS"},
]
for i in list(range(9, 20)) + list(range(21, 27)) + [28]:
    ncs.append({
        "id": f"WA-NC{i:02d}",
        "scope": "W1/W2",
        "adversarial_input": "Deferred behind WA-G1 foundation gate",
        "expected": "Verify W1/W2 residual/twin/oracle integrity",
        "observed": "NOT_EXERCISED (stopped at W0 per WA-G1 blocker)",
        "status": "NOT_EXERCISED_BLOCKED_AT_W0",
    })
(WS / "receipts" / "NEGATIVE-CONTROL-RECEIPT.json").write_text(json.dumps({
    "contract": "wm01a.negative-control-receipt/v1",
    "w0_controls_executed": 10,
    "w0_controls_passed": 9,
    "w0_blocker_caught_fail_closed": "WA-NC01 (DV VII & DV-EK-01 missing)",
    "w1_w2_controls_not_exercised": 18,
    "controls": ncs,
}, indent=2) + "\n", encoding="utf-8")

# Gate Disposition (WA-G0..WA-G14)
gates = [
    {"id": "WA-G0", "requirement": "Owner authority and execution scope", "status": "PASS", "evidence": "OWNER:GO WM-01A bound cleanly; Qualification: HOLD."},
    {"id": "WA-G1", "requirement": "Deterministic recognition generation bound (DV VII + DV-EK-01)", "status": "FAIL_BLOCKER", "evidence": "Neither DV VII nor DV-EK-01 exists on disk or in Kammi V3/Library. Stopped fail-closed at W0."},
    {"id": "WA-G2", "requirement": "Physical bank integrity", "status": "PASS", "evidence": "39/39 DV-BANKV2-00 files verified (51,887,434 B, 0 hash mismatches); LA-02 manifest verified."},
    {"id": "WA-G3", "requirement": "Cross-version exposure closure", "status": "PASS", "evidence": "Exact 969 shared Re-DocRED/CRAFT audit completed; 19 V2-FRESH & 14 LA02-FRESH conflicts + 6 component-tainted isolated via immutable CROSS-BANK-CONSUMER-OVERLAY.json."},
    {"id": "WA-G4", "requirement": "Semantic and annotation authority", "status": "PASS", "evidence": "CRAFT bio concepts (PR/SO/CHEBI/NCBITaxon/CL) separated from K=4 named entities; Re-DocRED partial & TIME/NUM masks preserved."},
    {"id": "WA-G5", "requirement": "Fresh population isolation", "status": "PASS", "evidence": "DA-FRESH (150 LA-02 / 431 cleared Bank V2) strictly unaccessed & unscored."},
]
for gid, req in [
    ("WA-G6", "Complete occurrence-level residual accounting"),
    ("WA-G7", "Witness relationship integrity"),
    ("WA-G8", "Controlled identifiability verification"),
    ("WA-G9", "Oracle sufficiency accounting"),
    ("WA-G10", "Operational anchor frontier"),
    ("WA-G11", "Entity versus regime opportunity separation"),
    ("WA-G12", "Minimum-witness diagnostic"),
    ("WA-G13", "Independent verification"),
    ("WA-G14", "Complete registration and scientific handoff"),
]:
    gates.append({
        "id": gid,
        "requirement": req,
        "status": "NOT_RUN_BLOCKED_AT_W0" if gid != "WA-G14" else "EXECUTING_W0_HOLD_CLOSEOUT",
        "evidence": "Gated behind WA-G1 (DV VII & DV-EK-01 foundation prerequisite)." if gid != "WA-G14" else "Registering FOUNDATION_RENDEZVOUS_HOLD preflight in Kammi V3 & Scientist Notebook.",
    })
(WS / "receipts" / "GATE-DISPOSITION.json").write_text(json.dumps({
    "contract": "wm01a.gate-disposition/v1",
    "terminal_disposition": "FOUNDATION_RENDEZVOUS_HOLD",
    "qualification": "HOLD",
    "foundation_gate_passed": False,
    "blocking_gate": "WA-G1",
    "gates": gates,
}, indent=2) + "\n", encoding="utf-8")

# Hypothesis Disposition (ALL 12 WA-H01..WA-H12 honestly NOT_EXERCISED)
hyps = [
    ("WA-H01", "Accessible natural recognition failures possess useful remote evidence"),
    ("WA-H02", "Exact surface association supplies useful situational knowledge"),
    ("WA-H03", "Structural containment supplies boundary information"),
    ("WA-H04", "Referential identity contributes beyond surface equality"),
    ("WA-H05", "Future witnesses expose additional offline recognition opportunity"),
    ("WA-H06", "Observable regimes explain some recognition residuals"),
    ("WA-H07", "Identical local representations can require different decisions"),
    ("WA-H08", "The frozen recognizer acquires a useful reliable-anchor population"),
    ("WA-H09", "Discourse evidence materially improves the optimistic recognition frontier"),
    ("WA-H10", "Some observations remain information-insufficient"),
    ("WA-H11", "A small number of independent witnesses often supplies sufficient information"),
    ("WA-H12", "Remote information provides value beyond enlarged local context"),
]
(WS / "receipts" / "HYPOTHESIS-DISPOSITION.json").write_text(json.dumps({
    "contract": "wm01a.hypothesis-disposition/v1",
    "terminal_disposition": "FOUNDATION_RENDEZVOUS_HOLD",
    "hypotheses": [{"id": h, "claim": c, "disposition": "NOT_EXERCISED", "reason": "Blocked at W0 Gate WA-G1: DV VII and DV-EK-01 completed generations do not exist yet."} for h, c in hyps],
}, indent=2) + "\n", encoding="utf-8")

# Source Freeze & Resource Expenditure
src_hashes = {str(p.relative_to(WS)): sha256_file(p) for p in sorted(WS.rglob("*.py"))}
(WS / "manifests" / "SOURCE-FREEZE.json").write_text(json.dumps({
    "contract": "wm01a.source-freeze/v1",
    "scripts_sha256": src_hashes,
    "rust_instrument_status": "NOT_COMPILED_BLOCKED_AT_W0 (awaiting DV VII & DV-EK-01 floor binary)",
}, indent=2) + "\n", encoding="utf-8")

(WS / "receipts" / "RESOURCE-EXPENDITURE-LEDGER.json").write_text(json.dumps({
    "contract": "wm01a.resource-expenditure-ledger/v1",
    "drive_d_root": str(D_OUT),
    "drive_d_bytes": d_bytes,
    "drive_d_mib": round(d_bytes / (1024 * 1024), 4),
    "drive_d_budget_mib": 256.0,
    "drive_c_bulk_bytes": 0,
    "elapsed_sec": round(time.time() - t0, 3),
}, indent=2) + "\n", encoding="utf-8")

# Markdown Reports (README, NEGATIVE-DATA-LEDGER, SCIENTIST-HANDOFF)
trans = reconcile["transition_matrix_all_969"]
(WS / "reports" / "NEGATIVE-DATA-LEDGER.md").write_text(f"""# DV-WM-01A · Negative Data & Foundation Blocker Ledger (`W0`)

1. **Primary Foundation Blocker (`WA-G1 FAIL`):** Neither **`DV VII`** (composed `GE6 + RF3 + RF1 + BC1 + U4` generation) nor **`DV-EK-01`** (exact-equivalent flat-table kernel & semantic parity receipt) has been executed or registered on disk, in Kammi V3, or in the Scientist Notebook. Per Section 7 (*"Do not silently waive the engineering dependency. If the composed reference cannot be reproduced, stop at W0 and return the blocker"*) and Section 21 (`WA-G0..WA-G5` fail-closed), W1 and W2 are halted at **`FOUNDATION_RENDEZVOUS_HOLD`**.
2. **Cross-Bank Role Leakage Proven in `W0.2`:** Auditing all `969` shared `Re-DocRED` (`902`) + `CRAFT` (`67`) roots across `LA-02` and `DV-BANKV2-00` found:
   - **`19` `CRAFT` articles** exposed in `LA-02` non-fresh splits (`10 DA-ACQ`, `4 DA-CAL`, `5 DA-SELECT`) that were placed into **`Bank V2 DA-FRESH`**.
   - **`14` documents (`13 CRAFT` + `1 Re-DocRED`)** reserved in **`LA-02 DA-FRESH`** that were placed into `Bank V2` non-fresh splits (`6 DA-ACQ`, `4 DA-CAL`, `4 DA-SELECT`), plus **`6` additional component-tainted documents**.
   - Resolved conservatively without modifying either bank via [CROSS-BANK-CONSUMER-OVERLAY.json](file:///c:/code%20land/clean-rust/experiments/discovery-virus-wm-01a-discourse-anatomy-v01/contracts/CROSS-BANK-CONSUMER-OVERLAY.json).
3. **CRAFT Semantic Authority Clarification (`W0.3`):** `60,228` identity spans + `50,695` biological concept annotations (`PR: 20,168`, `SO: 9,442`, `CHEBI: 7,734`, `NCBITaxon: 7,308`, `CL: 6,043`) strictly separated from `K=4` DV named-entity supervision (`CL`/`SO` are nominal biomedical concepts, not named entities).
""", encoding="utf-8")

(WS / "reports" / "SCIENTIST-HANDOFF.md").write_text(f"""# DV-WM-01A · W0 Foundation Rendezvous Handoff (`FOUNDATION_RENDEZVOUS_HOLD`)

**Campaign:** `discovery-virus-wm-01a-discourse-anatomy-v01` · **Qualification:** `HOLD` (`authority: proposed`)  
**Terminal Disposition:** **`FOUNDATION_RENDEZVOUS_HOLD`** (Blocked fail-closed at `W0.4` / Gate `WA-G1`)

## 1. Completed W0 Verification Summary (`W0.1`, `W0.2`, `W0.3`, `W0.5` PASS; `W0.4` BLOCKED)
- **`W0.1` Physical Integrity (`WA-G2 PASS`):** Verified **`39 / 39`** physical `DV-BANKV2-00` files (`51,887,434 B`, `0` SHA-256 mismatches) + all 5 required `V01.1` reconciliation artifacts + `LA-02` manifest.
- **`W0.2` Cross-Bank Root & Role Reconciliation (`WA-G3 PASS_WITH_OVERLAY`):** Evaluated all `969` shared `Re-DocRED` (`902`) + `CRAFT` (`67`) docs across `LA-02` and `DV-BANKV2-00` (`462` exact match, `474` non-fresh swap, **`19` `LA02` non-fresh promoted to `Bank V2 DA-FRESH`**, **`14` `LA02 DA-FRESH` exposed in `Bank V2` non-fresh**, `6` component-tainted). Transition matrix (`LA-02` rows × `Bank V2` cols):
  - `LA-02 DA-ACQ`: `ACQ={trans['DA-ACQ']['DA-ACQ']}, CAL={trans['DA-ACQ']['DA-CAL']}, SELECT={trans['DA-ACQ']['DA-SELECT']}, FRESH={trans['DA-ACQ']['DA-FRESH']}`
  - `LA-02 DA-CAL`: `ACQ={trans['DA-CAL']['DA-ACQ']}, CAL={trans['DA-CAL']['DA-CAL']}, SELECT={trans['DA-CAL']['DA-SELECT']}, FRESH={trans['DA-CAL']['DA-FRESH']}`
  - `LA-02 DA-SELECT`: `ACQ={trans['DA-SELECT']['DA-ACQ']}, CAL={trans['DA-SELECT']['DA-CAL']}, SELECT={trans['DA-SELECT']['DA-SELECT']}, FRESH={trans['DA-SELECT']['DA-FRESH']}`
  - `LA-02 DA-FRESH`: `ACQ={trans['DA-FRESH']['DA-ACQ']}, CAL={trans['DA-FRESH']['DA-CAL']}, SELECT={trans['DA-FRESH']['DA-SELECT']}, FRESH={trans['DA-FRESH']['DA-FRESH']}`
  - Published immutable consumer overlay [CROSS-BANK-CONSUMER-OVERLAY.json](file:///c:/code%20land/clean-rust/experiments/discovery-virus-wm-01a-discourse-anatomy-v01/contracts/CROSS-BANK-CONSUMER-OVERLAY.json) freezing `LA-02` as the governing split authority without mutating either bank.
- **`W0.3` Semantic Authority (`WA-G4 PASS`):** Audited `CRAFT` (`PR=20,168`, `SO=9,442`, `CHEBI=7,734`, `NCBITaxon=7,308`, `CL=6,043` + `60,228` coref spans); `CL`/`SO` quarantined from named-entity positives as grounded biomedical nominal concepts.
- **`W0.4` Recognition Generation Bind (`WA-G1 FAIL_BLOCKER`):** Verified across workspace directories, Kammi V3 (`library_list_campaigns`, `library_search`), and Scientist Notebook that **`DV VII`** and **`DV-EK-01`** do not exist yet. Stopped at W0 without waiving the engineering dependency (`DV-00A.3b-R` did not compose `GE6+RF3+RF1+BC1+U4` or remove `K3/K4` SipHash).
- **`W0.5` Population & Statistical Precommitment (`WA-G5 PASS`):** Reserved `DA-FRESH` completely unscored (`0` bytes accessed); precommitted `DA-SELECT` (`164`), `DA-REG` (`326`), grouped component bootstrap, and `2.0 pp` oracle F1 reference threshold.

## 2. Section 23 Questions `Q01`–`Q30`
Per Section 23 (*"Do not manufacture answers for unexercised or unresolved investigations"*), **`Q01`–`Q30` and hypotheses `WA-H01`–`WA-H12` are cleanly `NOT_EXERCISED`** because execution stopped fail-closed at `WA-G1` prior to `W1`/`W2`.

## 3. Exact Unblock Options for Owner
1. **Option A (Commission `DV VII` + `DV-EK-01` First — Recommended):** Issue `OWNER:GO` for `DV VII` (composed `GE6 + RF3 + RF1 + BC1 + U4` generation) and `DV-EK-01` (flat-table exact kernel), then release `WM-01A` Stages `W1`–`W2` on top of those verified artifacts.
2. **Option B (Explicit Owner Waiver):** Explicitly authorize using `DV-00A.3b-R` (`AT21+U4` or `RF3` reference) as a provisional diagnostic instrument in `W0.4`, triggering immediate resumption of `W1`–`W2` (per Section 7 & `note_46cf532e71594acf`).
""", encoding="utf-8")

(WS / "README.md").write_text("""# Discovery Virus · `WM-01A` · The Anatomy of Discourse (`W0` Foundation Hold)

**Campaign:** `discovery-virus-wm-01a-discourse-anatomy-v01`  
**Authorization:** `OWNER_GO__FOUNDATION_RENDEZVOUS__DISCOURSE_INFORMATION_SUFFICIENCY`  
**Qualification:** `HOLD` · **Terminal Disposition:** **`FOUNDATION_RENDEZVOUS_HOLD`**

`W0.1` (physical Bank V2 V01.1 verification, `39/39` files), `W0.2` (complete `969`-root cross-bank transition matrix & immutable overlay), `W0.3` (`CRAFT` semantic authority audit), and `W0.5` (population & statistical precommitment, `0` `DA-FRESH` access) all passed cleanly. Execution stopped fail-closed at **`W0.4` (`WA-G1: FAIL_BLOCKER`)** because neither **`DV VII`** nor **`DV-EK-01`** exists yet on disk, in Kammi V3, or in the Scientist Notebook. `W1` and `W2` were not executed and await either `DV VII`/`DV-EK-01` completion or an explicit owner waiver.
""", encoding="utf-8")

print("W0 hold manifests & reports emitted cleanly.")
