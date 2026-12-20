"""Build the bounded third-pass reports from immutable run receipts."""
from __future__ import annotations

from collections import Counter
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RUN = Path("D:/codex-runs/fpi-binding-third-pass-dev-v01")
V03RUN = Path("D:/codex-runs/fpi-binding-transfer-dev-v03")
V04 = Path("D:/codex-runs/fpi-00-frozen-plastic-interface-v04")
RESULT = RUN / "THIRD-PASS-MATCHED-RESULTS-V01-ATTEMPT03.json"
ANALYSIS = RUN / "THIRD-PASS-ANALYSIS-V01-ATTEMPT03.json"
DIAG = RUN / "V03-DIAGNOSTICS-V01.json"
REPRO = RUN / "V03-REPRODUCTION-RECEIPTS.json"
BENCH = RUN / "RESOURCE-BENCHMARK-V01.json"
INTERV = RUN / "RELATIONAL-INTERVENTIONS-V01.json"


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def sha(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def pct(n, d):
    return f"{100*n/d:.2f}%" if d else "n/a"


def write(name, value):
    path = ROOT / name
    if path.exists():
        raise FileExistsError(path)
    if isinstance(value, str):
        path.write_text(value.rstrip() + "\n", encoding="utf-8", newline="\n")
    else:
        path.write_text(json.dumps(value, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    return path


def data():
    return load(RESULT), load(ANALYSIS), load(DIAG), load(REPRO), load(BENCH), load(INTERV)


def build():
    result, analysis, diagnostics, repro, bench, interventions = data()
    split = "DEV_B_CONFIRM"
    new_arms = ("E0", "E1", "E2", "E3")
    all_arms = ("R4", "Top1", "C", "D", *new_arms)

    # The authoritative frozen V03 replay receipt is copied as a compact, local receipt.
    write("V03-REPRODUCTION-RECEIPTS.json", repro)

    row_lines = ["# Family Error Anatomy", "", "CONFIRM is opened V04 development material: 744 rows, 556 role-scorable rows, and 188 unresolved rows per seed. The two primary endpoints are reported separately.", "", "## Row and complete-family outcomes", "", "| Seed | Reader | Exact ordered rows | Complete four-variant families | 0/4 | 1/4 | 2/4 | 3/4 | 4/4 |", "|---|---|---:|---:|---:|---:|---:|---:|---:|"]
    for seed in ("20261202", "20261203"):
        legacy = diagnostics["splits"][f"{seed}/{split}"]
        for arm in all_arms:
            if arm in ("R4", "Top1", "C", "D"):
                correct = legacy["totals"][arm]["correct"]
                fam = legacy["complete_group_distributions"][arm]
                dist = fam["complete_group_correct_count_distribution"]
                fam_ok = fam["all_four_correct"]
            else:
                x = result["results"][f"{seed}/{arm}/{split}"]
                correct, fam_ok = x["ordered_address"]["correct"], x["complete_families_correct"]
                dist = x["family_correct_variant_distribution"]
            row_lines.append(f"| {seed} | {arm} | {correct}/556 ({pct(correct,556)}) | {fam_ok}/120 ({pct(fam_ok,120)}) | {dist['0']} | {dist['1']} | {dist['2']} | {dist['3']} | {dist['4']} |")
    row_lines += ["", "## Why C and D separate", "", "| Seed | C pass / D pass | C fail / D pass | C pass / D fail | Both fail |", "|---|---:|---:|---:|---:|"]
    for seed in ("20261202", "20261203"):
        q = diagnostics["splits"][f"{seed}/{split}"]["row_records"]
        fam = {}
        for r in q:
            if r["role_scorable"]:
                fam.setdefault(r["family_id"], {})[r["role_variant"]] = r["prediction_correct"]
        t = Counter()
        for values in fam.values():
            if len(values) != 4:
                continue
            c_ok, d_ok = all(x["C"] for x in values.values()), all(x["D"] for x in values.values())
            t[(c_ok, d_ok)] += 1
        row_lines.append(f"| {seed} | {t[(True,True)]} | {t[(False,True)]} | {t[(True,False)]} | {t[(False,False)]} |")
    row_lines += ["", "D's complete-family gain is concentrated: it has more families correct in all four variants, but also more families at 0/4 and fewer partially correct families. D is not uniformly better row by row. On the 556 role rows, C-only correct counts are 26 and 34; D-only correct counts are 17 and 15. The D gain on SWAP rows is offset by lower MATCH and mismatch-variant row accuracy.", "", "## Population reconciliation", "", "The 556 role-scorable rows comprise 480 rows in 120 complete four-variant families plus 76 rows across 15 incomplete families. These 76 rows do not enter the complete-square endpoint, but they remain in row accuracy and row-level paired analysis. The remaining 188 rows are unresolved and are reported separately.", "", "Interpretation: these diagnostics explain the endpoint divergence descriptively; they do not establish a portable mechanism or independent generalization."]
    write("FAMILY-ERROR-ANATOMY.md", "\n".join(row_lines))

    trans = analysis["transformation_consistency"]
    lines = ["# Transformation Consistency Atlas", "", "For each complete family, the base MATCH prediction is mapped into SWAP, MISMATCH_CTX, and MISMATCH_ENT siblings using source construction identity fields. The map is partial when a predicted entity has no valid counterpart in the sibling. A family-level exact result is not treated as proof of equivariance.", "", "| Seed | Reader | Correct and equivariant edges | All scored edges | Equivariant edges, including incorrect |", "|---|---|---:|---:|---:|"]
    for seed in ("20261202", "20261203"):
        for arm in all_arms:
            x = trans[seed]["per_reader"][arm]
            lines.append(f"| {seed} | {arm} | {x['correct_and_equivariant']}/360 ({pct(x['correct_and_equivariant'],360)}) | 360 | {x['equivariant_any_correctness']}/360 ({pct(x['equivariant_any_correctness'],360)}) |")
    lines += ["", "Each seed contributes 120 complete families × 3 mapped sibling edges. Unscorable partial mappings remain in the 360-edge denominator and are itemized in the JSON analysis. Candidate-order equivariance of the E2/E3 orientation score is a separate algebraic test; it does not establish language transformation invariance."]
    write("TRANSFORMATION-CONSISTENCY-ATLAS.md", "\n".join(lines))

    comp = ["# Reader Complementarity Report", "", "The legacy C/D row patterns are R4/C/D correctness bits. These tables make the disagreement direction explicit.", "", "| Seed | C correct, D wrong | D correct, C wrong | Both correct | Both wrong |", "|---|---:|---:|---:|---:|"]
    for seed in ("20261202", "20261203"):
        pat = diagnostics["splits"][f"{seed}/{split}"]["reader_complementarity"]["patterns"]
        c_only = int(pat.get("110",0)) + int(pat.get("010",0))
        d_only = int(pat.get("101",0)) + int(pat.get("001",0))
        both = int(pat.get("111",0)) + int(pat.get("011",0))
        neither = int(pat.get("100",0)) + int(pat.get("000",0))
        comp.append(f"| {seed} | {c_only} | {d_only} | {both} | {neither} |")
    comp += ["", "The paired family table is in FAMILY-ERROR-ANATOMY.md. D gains 11 families in seed 20261202 and six net families in seed 20261203, while losing 9 and 19 exact rows. This is consistent with a more polarized error pattern: D moves additional families to 4/4 but does not preserve C's scattered correct rows in many incomplete families.", "", "| Seed | Reader | MATCH | SWAP | MISMATCH_CTX | MISMATCH_ENT |", "|---|---|---:|---:|---:|---:|"]
    for seed in ("20261202", "20261203"):
        rows = diagnostics["splits"][f"{seed}/{split}"]["row_records"]
        for arm in ("C", "D"):
            v = Counter(r["role_variant"] for r in rows if r["role_scorable"] and r["prediction_correct"][arm])
            comp.append(f"| {seed} | {arm} | {v['MATCH']}/120 | {v['SWAP']}/116 | {v['MISMATCH_CTX']}/160 | {v['MISMATCH_ENT']}/160 |")
    comp += ["", "The variant denominators are 120 MATCH, 116 SWAP, 160 MISMATCH_CTX, and 160 MISMATCH_ENT (556 total). D is higher on SWAP in both seeds and lower on the other three variants. This supports a construction-specific trade-off, not a claim that D generally understands relations better.", "", "Oracle unions are retained only as analytical headroom in V03-DIAGNOSTICS-V01.json; no gold-dependent routing was used."]
    write("READER-COMPLEMENTARITY-REPORT.md", "\n".join(comp))

    menu = diagnostics["splits"]["20261202/DEV_B_CONFIRM"]["menu_decomposition"]
    lines = ["# Candidate Selection and Orientation Atlas", "", "The exact V03 candidate menus are unchanged. Both orientations are represented when the unordered pair is present; no pair was added from gold labels.", "", "## Fixed menu", "", "| Stage | Rows | Denominator |", "|---|---:|---:|", f"| Both gold operands present | {menu['both_operands_present']} | 556 |", f"| Gold unordered pair in top-five menu | {menu['gold_unordered_pair_in_menu']} | 556 |", f"| Gold pair absent from menu | {556-menu['gold_unordered_pair_in_menu']} | 556 |", "| Gold pair has both orientations once admitted | 540 | 540 admitted pairs |", "", "There are 2 rows where both gold operands are not available and 14 further rows where both operands exist but their pair is not retained in the fixed top-five menu. Exact binding scores count all 16 as errors because the correct class is unavailable.", "", "## Factorized-reader decomposition", "", "| Seed | Reader | Correct unordered pair | Conditional orientation correct | Exact ordered address |", "|---|---|---:|---:|---:|"]
    for seed in ("20261202", "20261203"):
        for arm in new_arms:
            q = result["results"][f"{seed}/{arm}/{split}"]
            ps = q["pair_selection"]
            lines.append(f"| {seed} | {arm} | {ps['correct']}/556 ({pct(ps['correct'],556)}) | {ps['conditional_orientation_correct']}/{ps['conditional_orientation_denominator']} ({pct(ps['conditional_orientation_correct'],ps['conditional_orientation_denominator'])}) | {q['ordered_address']['correct']}/556 ({pct(q['ordered_address']['correct'],556)}) |")
    lines += ["", "E0's errors are concentrated in unordered-pair selection: once its chosen pair is correct, orientation is correct on 394/408 and 394/407 rows. E1/E2/E3 change both pair selection and conditional orientation. The fixed menu itself caps the attainable exact score at 540/556 (97.1%) on this population; this is an analytical ceiling, not a model target.", "", "Legacy pair/orientation breakdown is in V03-DIAGNOSTICS-V01.json. The top-one control is not a learned reader."]
    write("CANDIDATE-SELECTION-ORIENTATION-ATLAS.md", "\n".join(lines))

    architecture = """# Factorized Reader Architecture\n\n## Frozen input contract\n\nEach candidate pair uses the exact cached V03 feature tensor `[candidate, 5, 4096]`: two operand-span vectors and pre/mid/post context vectors. The OOF training features retain the original five family-held-out R4 folds and their fold-only normalization. No backbone extraction, menu regeneration, or R4 fit occurred.\n\n## Reader roster\n\n- **E0 — factorized independent:** role-specific operand evidence scores each ordered direction. Their log-sum-exp selects the unordered pair; the two independent direction scores provide the conditional orientation. No learned joint interaction.\n- **E1 — factorized relational:** E0 evidence plus a symmetric joint-pair MLP for pair selection; a two-logit unconstrained orientation head.\n- **E2 — antisymmetric relational:** E1 pair-selection path; orientation margin is the independent role-score difference plus `g(a,b,x) - g(b,a,x)`, with direction logits `[A,-A]`. Reversal is exactly antisymmetric under candidate exchange.\n- **E3 — family-coherent:** E2 plus fixed-weight 0.10 Jensen–Shannon consistency loss for source-construction mappings among legal TRAIN siblings and only candidate outcomes present in both menus.\n\n## Matched training\n\nAll arms use the same 552 TRAIN rows from 192 families, two registered seeds, five-fold OOF features, 512 updates, AdamW (`lr=3e-4`, `weight_decay=0.01`), gradient norm cap 1.0, and identical 32-row family batches within each seed. Each batch includes seven complete four-row families and four unresolved singleton rows. The unresolved mix averages the original 2:1 NO_OBSERVATION:REPEATED_ID composition over each three-update cycle. Role-deletion cases remain CONFIRM-only.\n\nTrainable parameters: E0 163,931; E1 164,990; E2/E3 164,973. Maximum difference is 0.64%, inside the 5% contract.\n\nE3 accumulated 10,752 mapped family edges per seed and 53,352 / 53,700 mapped class cells. Final consistency losses were 0.00070 / 0.00036. E3 changed no hard prediction versus E2 on either opened evaluation split.\n\n## Interpretation boundary\n\nThe decomposition is a tested reader interface, not a demonstrated portable computational organ. The result is about cached frozen-feature binding on synthetic V04 development cases. It does not qualify real language or grant operational authority.\n"""
    write("FACTORIZED-READER-ARCHITECTURE.md", architecture)

    summary = {"identity": result["identity"], "classification": result["classification"],
        "complete_run_artifact": str(RESULT), "complete_run_sha256": sha(RESULT),
        "analysis_artifact": str(ANALYSIS), "analysis_sha256": sha(ANALYSIS),
        "intervention_artifact": str(INTERV), "intervention_sha256": sha(INTERV),
        "results": analysis["primary_endpoint_summaries"],
        "paired_family_cluster_comparisons": analysis["paired_comparisons"],
        "predictions_retained": True,
        "prediction_rows_per_seed_arm_split": {"DEV_B_TUNE": 276, "DEV_B_CONFIRM": 744},
        "limitations": analysis["limitations"]}
    write("THIRD-PASS-MATCHED-RESULTS.json", summary)

    risk = ["# Unresolved and Selective-Risk Report", "", "The CONFIRM denominator is 188 unresolved rows per seed: 140 NO_OBSERVATION, 24 REPEATED_ID, and 24 ROLE_DELETION_CTRL. The first two types appeared in TRAIN; role deletion was intentionally absent from the fitted training population.", "", "| Seed | Reader | No observation abstained | Repeated-ID false resolutions | Role-deletion false resolutions | Total false resolutions / 188 |", "|---|---|---:|---:|---:|---:|"]
    for seed in ("20261202", "20261203"):
        for arm in new_arms:
            u = result["results"][f"{seed}/{arm}/{split}"]["unresolved"]
            false = sum(v["false_resolution"] for v in u.values())
            risk.append(f"| {seed} | {arm} | {u['NO_OBSERVATION']['correct_abstain']}/140 | {u['REPEATED_ID']['false_resolution']}/24 | {u['ROLE_DELETION_CTRL']['false_resolution']}/24 | {false}/188 ({pct(false,188)}) |")
    risk += ["", "Every reader correctly abstained on all 140 no-observation rows. E0 falsely resolved all repeated-identity and role-deletion rows (48/188). E1 had 33/188 false resolutions; E2/E3 had 34/188 and 36/188 by seed. This creates a real accuracy/selectivity trade-off. No threshold was tuned after evaluation; the reported decisions use the fixed argmax rule.", "", "Sixteen role-scorable rows had no gold class in the fixed menu. They count as exact-binding errors. Proper multiclass log loss/Brier omit only these undefined-target rows (728/744 denominator) and report the exclusion; top-label ECE treats their predictions as incorrect.", "", "No reader is promoted. Unresolved-risk curves and calibration values remain in the full result JSON."]
    write("UNRESOLVED-AND-SELECTIVE-RISK-REPORT.md", "\n".join(risk))

    ci = {x["treated"]+"_vs_"+x["control"]+"_"+x["metric"]: x for x in analysis["paired_comparisons"]}
    iv = ["# Relational Causal Interventions", "", "Frozen-checkpoint interventions use the opened CONFIRM development population. Weights, menus and source features remain unchanged; these are diagnostic ablations, not new trained readers.", "", "| Seed / arm | Intact rows / families | Independent removed | Joint removed | Orientation reversed | Magnitude-sham | Candidate order permuted |", "|---|---:|---:|---:|---:|---:|---:|"]
    for key, q in interventions["results"].items():
        base = q["intact_saved"]
        cells = [f"{base['ordered_address_correct']}/556 · {base['complete_families_correct']}/120"]
        for name in ("independent_removed", "joint_removed", "orientation_reversed", "matched_magnitude_sham", "candidate_order_permuted"):
            z = q[name]
            cells.append(f"{z['ordered_address_correct']}/556 · {z['complete_families_correct']}/120")
        iv.append("| " + key + " | " + " | ".join(cells) + " |")
    iv += ["", "Removing independent role scores collapses E0 to 0/556 ordered-address rows. Candidate-order permutation leaves aggregate endpoints unchanged. Reversing orientation and replacing its sign with a matched-magnitude random sign sharply reduces performance. Joint-score removal is reader-dependent: it improves E1 family completion in both seeds (48→57 and 51→60) while row accuracy is mixed; it reduces E2/E3 exact rows and complete families. This shows the joint term's value depends on its orientation interface, not a uniform benefit.", "", "E3 and E2 have identical hard predictions on the opened evaluation rows despite slightly different learned parameters. The consistency loss was small; this comparison does not establish that family consistency is generally ineffective.", "", "Interaction layer effective rank entropy, candidate-level score correlations, and target/non-target score distributions are recorded in RELATIONAL-INTERVENTIONS-V01.json. A true lexical-renaming intervention was not run because it would require prohibited new backbone feature extraction. No lexical invariance claim is made."]
    write("RELATIONAL-CAUSAL-INTERVENTIONS.md", "\n".join(iv))

    pop = """# Proposed Fresh Role-Intervention Population\n\n**Status:** construction specification only; no corpus rows emitted, no new feature extraction, no model evaluation. V04 remains opened development material.\n\n## Identifiability objective\n\nSeparate three interventions: semantic role assignment, lexical identity, and candidate presentation order. Build new construction strata where the semantic role direction varies within each stratum and is crossed independently with lexical identity and source mention order. Each family contains meaning-preserving reorderings and meaning-changing role exchanges, with one identified evidence sibling and one genuinely unresolved public-information twin.\n\n## Proposed balanced cells\n\n- At least 8 new construction strata, each independently authored and reviewed for a distinct relational mechanism.\n- For each stratum, balance forward/reversed roles, two voice/order realizations, and at least four lexical identity assignments.\n- Randomize mention presentation order independently of semantic roles.\n- Pair an identifiable case with an insufficient-evidence twin that deletes or neutralizes the decisive role cue.\n- Use same-type entities and keep candidate difficulty matched across role directions.\n- Keep each lexical family, source template, and paraphrase lineage inside one family-level partition.\n\n## Adjudication and checks\n\nA reviewer blind to reader predictions establishes the exact relation, ordered operands, legal transformation map, candidate correspondence, and unresolved status. Before any feature acquisition, run duplicate/near-duplicate review, role-balance census, lexical-by-role contingency tests, presentation-order independence checks, candidate-availability census, and a destructive-null test that independently breaks operand correspondence. If the null remains predictive, reject the intended binding attribution and revise the construction before any model contact.\n\n## Boundary\n\nThis proposal does not import BANK-08 data, verify its source, open confirmation material, authorize new feature extraction, or authorize a fourth fit. Any fresh model evaluation requires a separate prospective population/exposure grant.\n"""
    write("PROPOSED-FRESH-ROLE-INTERVENTION-POPULATION.md", pop)

    resource_records = [
        {"attempt":"benchmark-v01","status":"passed","cpu_seconds":bench["cpu_seconds_observed"],"projected_full_cpu_seconds":bench["projected_full_cpu_seconds_linear"],"incremental_peak_working_set_bytes":bench["incremental_peak_working_set_bytes"],"host_available_ram_start_bytes":bench["available_ram_start_bytes"],"cuda_initialized":False},
        {"attempt":"full-attempt01","status":"failed-after-e0-seed20261202-fit","cpu_seconds":"not captured","receipt":str(RUN/"ATTEMPT01-FAILURE-RECEIPT.json"),"saved_checkpoint":"E0-seed20261202-step512.pt"},
        {"attempt":"full-attempt02","status":"failed-after-e0-seed20261202-fit","cpu_seconds":"not captured","receipt":str(RUN/"ATTEMPT02-FAILURE-RECEIPT.json"),"saved_checkpoint":"E0-seed20261202-step512-attempt02.pt"},
        {"attempt":"full-attempt03","status":"completed","cpu_seconds":result["training"]["cpu_seconds"],"incremental_peak_working_set_bytes":result["training"]["incremental_peak_working_set_bytes"],"updates":4096,"fits":8,"cuda_initialized":False},
        {"attempt":"analysis-attempt01","status":"failed-before-output","last_observed_cpu_seconds":190.39,"exact_final_cpu_seconds":"not captured","receipt":str(RUN/"ANALYSIS-ATTEMPT01-FAILURE.json")},
        {"attempt":"analysis-attempt02","status":"superseded-unit-erratum","output_sha256":sha(RUN/"THIRD-PASS-ANALYSIS-V01-ATTEMPT02.json"),"erratum":str(RUN/"ANALYSIS-ATTEMPT02-ERRATA.json")},
        {"attempt":"analysis-attempt03","status":"completed","output":str(ANALYSIS),"output_sha256":sha(ANALYSIS),"bootstrap_replicates":10000,"construction_clusters":8},
        {"attempt":"interventions-v01","status":"completed","cpu_seconds":interventions["resource"]["cpu_seconds"],"incremental_peak_working_set_bytes":interventions["resource"]["incremental_peak_working_set_bytes"],"cuda_initialized":False},
    ]
    write("THIRD-PASS-RESOURCE-LEDGER.jsonl", "\n".join(json.dumps(x,ensure_ascii=False,separators=(",",":")) for x in resource_records))

    negative = """# Negative Data Ledger\n\n- **V02 failure remains unchanged:** `D:\\codex-runs\\fpi-binding-transfer-dev-v02\\second-pass-v02-failure.json`, SHA-256 `e496cc0819dfd170af2b14d2b529581746ff3999c857e0daabff7f05097fae19`. It failed before the second-pass comparison due to a NameError.\n- **Third-pass full attempt 01:** E0 seed 20261202 completed 512 TRAIN updates and wrote its checkpoint; TUNE inference ran, but unresolved aggregation failed. No prediction file was emitted. Receipt: `D:\\codex-runs\\fpi-binding-third-pass-dev-v01\\ATTEMPT01-FAILURE-RECEIPT.json`.\n- **Third-pass full attempt 02:** E0 seed 20261202 completed 512 TRAIN updates; TUNE and CONFIRM inference ran; proper multiclass scoring encountered 16 CONFIRM gold targets outside the fixed menu. No predictions were emitted. Receipt: `D:\\codex-runs\\fpi-binding-third-pass-dev-v01\\ATTEMPT02-FAILURE-RECEIPT.json`.\n- **Analysis attempt 01:** all 10,000 bootstrap replicates completed but transformation summary lookup failed before output. Receipt: `D:\\codex-runs\\fpi-binding-third-pass-dev-v01\\ANALYSIS-ATTEMPT01-FAILURE.json`.\n- **Analysis attempt 02:** output preserved but interval units were inconsistent; do not use. Erratum: `D:\\codex-runs\\fpi-binding-third-pass-dev-v01\\ANALYSIS-ATTEMPT02-ERRATA.json`. Correct interval output is attempt 03.\n- **Primary negative result:** E1, the unconstrained factorized relational reader, did not improve either primary endpoint over E0; E2/E3 did not demonstrate a stable incremental gain over R4 across seeds. E3 hard predictions equal E2.\n- **Selectivity negative:** every new reader falsely resolves all 24 role-deletion controls per seed; E0 also falsely resolves all 24 repeated-identity cases.\n- **No fresh qualification, protected access, new backbone features, or operational promotion occurred.**\n\nAll failures and superseded outputs remain preserved; no source or prior FPI artifacts were repaired or overwritten.\n"""
    write("NEGATIVE-DATA-LEDGER.md", negative)

    code_paths = [ROOT/"factorized_readers.py", ROOT/"analyze_v03.py", ROOT/"analyze_third_pass.py", ROOT/"diagnose_interventions.py", ROOT/"test_third_pass.py", ROOT/"reproduce_v03.py", ROOT/"THIRD-PASS-EXECUTION-CONTRACT.md"]
    integrity = {"identity":"FPI_BINDING_THIRD_PASS_DEV_V01_INTEGRITY_RESCORE",
        "classification":"local deterministic integrity and prediction replay; opened development only",
        "v03_reproduction":repro,
        "source_artifacts":{"v03_result":{"path":str(V03RUN/"second-pass-v03.json"),"sha256":sha(V03RUN/"second-pass-v03.json")},"v03_rescore":{"path":str(V03RUN/"second-pass-v03-rescore-v03.json"),"sha256":sha(V03RUN/"second-pass-v03-rescore-v03.json")}},
        "new_run_artifacts":{str(p):{"sha256":sha(p),"bytes":p.stat().st_size} for p in (RESULT,ANALYSIS,INTERV,BENCH)},
        "code_sha256":{str(p):sha(p) for p in code_paths},
        "checkpoint_sha256":result["training"]["checkpoint_sha256"],
        "parameter_counts":{x["arm"]:x["trainable_parameters"] for x in result["training"]["fit_receipts"][:4]},
        "resource_limits":{"cpu_ceiling_seconds":3600,"full_fit_cpu_seconds":result["training"]["cpu_seconds"],"incremental_rss_ceiling_bytes":2147483648,"full_fit_incremental_peak_bytes":result["training"]["incremental_peak_working_set_bytes"],"benchmark_go":bench["go"],"cuda_initializations":0},
        "predictions_retained_at":str(RESULT),"predictions_sha256":sha(RESULT),
        "integrity_checks":{"v03_reproduction_all_checks_pass":repro["all_checks_pass"],"train_rows":552,"train_families":192,"train_features_memmapped":True,"menus_regenerated":False,"new_backbone_features":False,"fresh_population_contacted":False,"protected_population_contacted":False}}
    write("THIRD-PASS-INTEGRITY-RESCORE.json", integrity)

    disposition = {"identity":"FPI_BINDING_THIRD_PASS_DEV_V01_DISPOSITION","status":"BOUNDED_DEVELOPMENT_COMPLETE_QUALIFICATION_HOLD",
        "primary_endpoints":{"ordered_address_accuracy":"E0 highest: 394/556 in both seeds (70.86%); paired family-cluster interval vs R4 crosses zero.","complete_four_variant_families":"E0 highest: 64/120 in both seeds (53.33%); paired interval vs R4 crosses zero."},
        "selectivity":{"E0_false_resolutions":"48/188 per seed, including 24/24 role deletion and 24/24 repeated identity.","E1_false_resolutions":"33/188 and 34/188.","E2_E3_false_resolutions":"34/188 and 36/188 by seed."},
        "mechanism":{"independent_operand_removal":"E0 falls to 0/556 exact rows.","joint_term":"E1 joint removal improves family completion in both seeds; E2/E3 joint removal reduces row/family scores.","antisymmetry":"Exact algebraic fixture passes; E2 helps conditional orientation relative to E1 but does not produce stable cross-seed family gain.","family_consistency":"E3 is hard-prediction-identical to E2 on opened splits."},
        "decision":"Preserve E0 as a high-recall development research candidate with a serious unresolved/selectivity defect. Do not promote. Retain E1-E3 as tested negative/mixed mechanism results. Close the third pass; no fourth fit.",
        "fresh_qualification":"not authorized or performed","protected_access":"none","operational_authority":"none","kestrel_integration":"none","fpi_plasticity_changed":False}
    write("THIRD-PASS-DISPOSITION.json", disposition)

    handoff = """# Scientist Handoff — FPI Binding Third Pass\n\n**Disposition:** bounded opened-development comparison complete; qualification remains HOLD.\n\nV03 replay passed all 44 checks: original result SHA-256 `58d9ad9d9f49ea64c13b8515e3b6778da7e8a6e5ba91279ee83c3a55e07f2e96`, corrected rescore SHA-256 `3fa85f1b73e5feee7b607f15ab4858b421a57c97b2e1252c6f56a29d66b00c03`. Frozen C/D rows, model identities, source pins and cached feature manifests reproduced. Complete family outcomes reproduce the registered values.\n\nThe factorized E0 reader is the striking result: 394/556 exact ordered-address rows and 64/120 complete families in each seed, versus R4 328/556 and 337/556 rows and 51/120 families in both seeds. It does not establish a clean win: the family-clustered 95% interval for E0−R4 is −2.99 to +29.89 pp on rows and −3.75 to +33.75 pp on complete families, using eight construction clusters. E0 falsely resolves 48/188 unresolved cases per seed, including every repeated-identity and role-deletion case.\n\nC/D's endpoint split is family concentration. D completes 11 additional families in seed 20261202 and has a net gain of six in 20261203, yet loses 9 and 19 exact rows. D gains SWAP rows while losing MATCH and both mismatch variants; its family distribution is more polarized between 0/4 and 4/4. This is a descriptive explanation, not a claim of universal relational superiority.\n\nE1's symmetric joint term failed to improve E0 and its no-joint ablation raised family completion in both seeds. E2's antisymmetric orientation improves conditional orientation over E1, but pair selection weakens and family gains reverse across seeds. E3's fixed consistency objective changed no hard prediction versus E2. Intervention results show E0 depends strongly on independent operand evidence; candidate presentation permutation leaves aggregate outcomes unchanged; orientation reversal and matched-magnitude sign shuffling damage performance.\n\n**Recommendation:** close the pass without another fit. Retain E0 as a selective-risk development candidate, keep R4 as incumbent, and use the proposed fresh identifiability population only after a separate grant. Do not adjust thresholds or claim qualification.\n\n**Evidence:** full predictions and checkpoints remain at `D:\\codex-runs\\fpi-binding-third-pass-dev-v01\\`; local report set is in this directory. Key outputs: `THIRD-PASS-MATCHED-RESULTS-V01-ATTEMPT03.json`, `THIRD-PASS-ANALYSIS-V01-ATTEMPT03.json`, `RELATIONAL-INTERVENTIONS-V01.json`.\n\n**Boundary:** no protected evaluation, fresh qualification, R4 replacement, Kestrel integration, FPI plasticity change, or Stage 0B.2B execution occurred.\n"""
    write("SCIENTIST-HANDOFF.md", handoff)

    # Include hashes of the stable local summary bundle for the permitted Library metadata index.
    local_artifacts = [p for p in ROOT.iterdir() if p.is_file() and p.name not in ("RUN-ARTIFACT-INDEX.json", "LIBRARY-REGISTRATION-MANIFEST.json")]
    index = {"identity":"FPI_BINDING_THIRD_PASS_DEV_V01_LOCAL_ARTIFACT_INDEX",
        "classification":"metadata-only; no source text, feature caches, model predictions, or checkpoints included",
        "run_payloads":{"results":{"path":str(RESULT),"sha256":sha(RESULT)},"analysis":{"path":str(ANALYSIS),"sha256":sha(ANALYSIS)},"interventions":{"path":str(INTERV),"sha256":sha(INTERV)}},
        "local_artifacts":[{"path":str(p),"bytes":p.stat().st_size,"sha256":sha(p)} for p in sorted(local_artifacts)],
        "failed_attempts_preserved":[str(RUN/x) for x in ("ATTEMPT01-FAILURE-RECEIPT.json","ATTEMPT02-FAILURE-RECEIPT.json","ANALYSIS-ATTEMPT01-FAILURE.json","ANALYSIS-ATTEMPT02-ERRATA.json")],
        "authority":"proposed research evidence only; no promotion or operational authority"}
    write("RUN-ARTIFACT-INDEX.json", index)

    # Registration manifest contains only permitted local reports/receipts, never raw source or model output payloads.
    artifacts = []
    for p in sorted(local_artifacts):
        if p.suffix.lower() not in (".md", ".json", ".jsonl", ".py"):
            continue
        artifacts.append({"path":str(p),"artifact_class":"receipt" if "RECEIPT" in p.name or "LEDGER" in p.name or "INTEGRITY" in p.name else "report",
            "media_type":"application/json" if p.suffix.lower() in (".json",".jsonl") else "text/markdown" if p.suffix.lower()==".md" else "text/x-python",
            "label":p.name})
    manifest = {"campaign":"fpi-binding-third-pass-dev-v01","run_slug":"20261203-bounded-development-closeout",
        "title":"FPI Binding Third Pass — bounded development comparison",
        "summary":"Factorized E0-E3 reader comparison on opened V04 development data. Proposed evidence only; qualification HOLD; no protected or operational authority.",
        "status":"succeeded","review":{"kind":"ai_only","reviewers":[]},
        "provenance":{"produced_by":{"label":"Codex Frizz","basis":"manifest-declared"},"program":"FPI binding development","classification":"bounded_development_only"},
        "tags":["FPI","binding","development-only","qualification-hold"],"artifacts":artifacts}
    write("LIBRARY-REGISTRATION-MANIFEST.json", manifest)

    print(json.dumps({"deliverables":len(local_artifacts)+2,"local_artifact_index":str(ROOT/"RUN-ARTIFACT-INDEX.json"),
        "registration_manifest":str(ROOT/"LIBRARY-REGISTRATION-MANIFEST.json"),
        "full_predictions_sha256":sha(RESULT)}, indent=2))


if __name__ == "__main__":
    build()
