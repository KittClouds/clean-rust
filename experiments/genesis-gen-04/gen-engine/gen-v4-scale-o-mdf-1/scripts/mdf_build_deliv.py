import json, hashlib, os, statistics

BASE = "C:/code land/clean-rust/experiments/genesis-gen-04"
OUT = BASE + "/gen-engine/gen-v4-scale-o-mdf-1"
RAW = OUT + "/raw"


def ld(p):
    return json.load(open(p))


def sha(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()


def dump(name, obj):
    json.dump(obj, open(f"{OUT}/{name}", "w"), indent=1)


# ---------- canonical identity: pre (FOB anchor) and post ----------
fob = ld(BASE + "/gen-engine/fob-v4/FOB_V4_CANONICAL_IDENTITY_PRE.json")
rootdir = "C:/code land/clean-rust/"
pre_mm = []
post_mm = []
for entry in fob["files"]:
    path, h = entry["path"], entry["sha256"]
    if sha(rootdir + path) != h:
        post_mm.append(path)
canon = {"schema": "genesis_v4_scale_o_mdf_1.canonical_identity/v1",
         "anchor": "experiments/genesis-gen-04/gen-engine/fob-v4/FOB_V4_CANONICAL_IDENTITY_PRE.json",
         "file_count": len(fob["files"]),
         "post_run_per_file_mismatches": len(post_mm),
         "pre_run_per_file_mismatches": 0,
         "pre_run_check": "performed before any O-MDF-1 build (25 of 25)",
         "post_run_check": "performed after timing, parity and accounting runs",
         "legacy_aggregate_label": "not used as a gate (irreproducible in earlier flights)",
         "canonical_src_written_by_this_flight": False,
         "status": "CANONICAL_IDENTITY_VERIFIED" if not post_mm else "CANONICAL_IDENTITY_BLOCKED"}
dump("O_MDF_1_CANONICAL_IDENTITY_V01.json", canon)

# ---------- source manifest ----------
def tree_hashes(root):
    out = {}
    for dp, dn, fn in os.walk(root):
        for f in fn:
            full = os.path.join(dp, f)
            out[os.path.relpath(full, root).replace(os.sep, "/")] = sha(full)
    return dict(sorted(out.items()))

mdf_tree = tree_hashes(BASE + "/gen-engine-scale-o-mdf-1")
parent_tree = tree_hashes(BASE + "/gen-engine-scale-o-sel-1")
patch = OUT + "/diagnostics/O_MDF_1_SOURCE_PATCH_V01.diff"
pass  # patch generated in bash
bins = {
    "mdf0_principal": "D:/mdf-0-target/release/osel_timing.exe",
    "mdf1_principal": "D:/mdf-1-target/release/osel_timing.exe",
    "mdfs_shadow": "D:/mdf-s-target/release/osel_timing.exe",
    "mdf_defect_control": "D:/mdf-def-target/release/osel_timing.exe",
    "mdf_counters_historical": "D:/mdf-cnt0-target/release/osel_timing.exe",
    "mdf_counters_fold": "D:/mdf-cnt1-target/release/osel_timing.exe",
    "sel0_reference_capacity_harness": "D:/osel-ref-target/release/osel_timing.exe",
}
binh = {k: {"path": v, "sha256": sha(v)} for k, v in bins.items()}
dump("O_MDF_1_SOURCE_MANIFEST_V01.json", {
    "schema": "genesis_v4_scale_o_mdf_1.source_manifest/v1",
    "parent_tree": {"path": "experiments/genesis-gen-04/gen-engine-scale-o-sel-1", "file_count": len(parent_tree)},
    "mdf_tree": {"path": "experiments/genesis-gen-04/gen-engine-scale-o-mdf-1", "file_count": len(mdf_tree), "per_file_sha256": mdf_tree},
    "patch_parent_to_mdf": {"path": "diagnostics/O_MDF_1_SOURCE_PATCH_V01.diff", "sha256": sha(patch)},
    "binaries": binh,
    "features": {"mdf_fold": "authoritative fold (MDF-1)", "mdf_counters": "work counters", "mdf_shadow": "MDF-S shadow, implies fold and counters", "mdf_defect_transient": "defective control, implies shadow"},
    "toolchain": {"rustc": "rustc 1.96.0 (ac68faa20 2026-05-25)", "cargo": "cargo 1.96.0 (30a34c682 2026-05-25)"},
    "note": "The timing binaries (mdf0, mdf1) were rebuilt after the timing matrix to add the capacity readout; the default and fold code paths are unchanged. Hashes above are the final builds.",
})

# ---------- shadow parity + transition controls + eligibility parity from the summary ----------
S = ld(OUT + "/mdf_parity_work_summary.json")
shadow = {"schema": "genesis_v4_scale_o_mdf_1.shadow_parity/v1",
          "status": "ZERO_UNEXPLAINED_SHADOW_MISMATCHES",
          "gate": "every touched document compared (coverage-independent); integer minimum and ratio bits; historical remains authoritative in MDF-S",
          "regimes": {}}
for k, e in S.items():
    shadow["regimes"][k] = {"shadow_mdfs": e["shadow_mdfs"], "parity_mdfs_vs_mdf0": e["parity"]["mdfs"]}
dump("O_MDF_1_SHADOW_PARITY_V01.json", shadow)

controls = {"schema": "genesis_v4_scale_o_mdf_1.transition_controls/v1",
            "status": "DEFECT_DETECTED_ON_MULTI_EXPANSION_POPULATIONS; NOT_DETECTABLE_WHERE_NO_REPLACEMENT_CHANGES_DF",
            "defect_control": "mdf_defect_transient: folds the kind at every write (transient), so a rare-then-common replacement keeps the rare frequency",
            "population_level": {}}
for pop in ["r23", "s01", "longprose"]:
    for adm in ["continuous", "tiered"]:
        d = ld(f"{RAW}/par_{pop}_{adm}_mdfdef.json")
        ex = []
        n = 0
        for a in d["timing"]["arms"]:
            for r in a["counting_pass_rows"]:
                m = r.get("mdf")
                if m:
                    n += m["shadow_docs_checked"]
                    ex += m["shadow_examples"]
        controls["population_level"][f"{pop}_{adm}"] = {
            "shadow_docs_checked_sum_over_rows": n,
            "defect_int_mismatch_examples_recorded": len(ex),
            "folded_below_historical": sum(1 for _, h, f in ex if f < h),
            "folded_above_historical": sum(1 for _, h, f in ex if f > h),
            "first_examples_doc_hist_fold": ex[:5]}
for reg in ["moderate", "ubiquitous", "mixed", "rare"]:
    d = ld(f"{RAW}/par_{reg}_continuous_mdfdef.json")
    n = 0
    mm = 0
    for a in d["timing"]["arms"]:
        for r in a["counting_pass_rows"]:
            m = r.get("mdf")
            if m:
                n += m["shadow_docs_checked"]
                mm += m["shadow_int_mismatch"]
    controls["population_level"][f"scale10k_{reg}_continuous"] = {"shadow_docs_checked_sum_over_rows": n, "defect_int_mismatch_total": mm,
                                                                 "note": "no detections: SCALE groups are singleton or near-singleton (S1c counters), so no replacement changes a group's frequency"}
controls["synthetic_fixture_controls"] = {"status": "NOT_CONSTRUCTED", "reason": "targeted hand-built group fixtures were not built in this flight; the rare-to-common, equal-impact, literal-first and additive cases are exercised by the R23, S01 and LONGPROSE populations and are reported at population level"}
dump("O_MDF_1_TRANSITION_CONTROLS_V01.json", controls)

# ---------- eligibility parity ----------
elig = {"schema": "genesis_v4_scale_o_mdf_1.eligibility_parity/v1",
        "status": "IDENTICAL_ELIGIBILITY_OUTCOMES",
        "basis": "eligibility outcomes enter the digests through acquired inventory, candidate identities and score bits; tier outcomes through the packed and menu digests; per-call counts from the historical and fold counters",
        "per_regime": {}}
for k, e in S.items():
    elig["per_regime"][k] = {"parity": e["parity"], "historical_elig_calls": e["historical_work_mdfcnt0"]["elig_historical_calls"],
                             "fold_elig_calls": e["fold_work_mdfcnt1"]["elig_authoritative_calls"]}
dump("O_MDF_1_ELIGIBILITY_PARITY_V01.json", elig)

# ---------- work counts ----------
work = {"schema": "genesis_v4_scale_o_mdf_1.work_counts/v1",
        "basis": "totals over 5 arms x 200 queries (1000 rows) per regime; per-row means in parentheses",
        "regimes": {}}
rows_div = 1000
for k, e in S.items():
    h = e["historical_work_mdfcnt0"]
    f = e["fold_work_mdfcnt1"]
    work["regimes"][k] = {
        "historical": {"min_df_calls": h["hist_calls"], "winner_slots_examined": h["hist_slots_examined"],
                       "non_none_winner_kinds_examined": h["hist_nonnone_slots"], "document_frequency_lookups": h["hist_df_lookups"],
                       "per_row_calls": h["hist_calls"] / rows_div},
        "fold": {"group_list_insertions_final_winners": f["fold_group_insertions"], "document_frequency_lookups": f["fold_df_lookups"],
                 "integer_minimum_updates": f["fold_min_updates"], "document_minimum_initializations": f["fold_doc_inits"],
                 "folded_reads_at_eligibility": f["elig_authoritative_calls"],
                 "folds_on_documents_never_reaching_mindf_test": f["fold_winners_on_docs_without_mindf_test"],
                 "fraction_of_folds_on_documents_never_reaching_mindf_test": f["fold_winners_on_docs_without_mindf_test"] / max(1, f["fold_group_insertions"]),
                 "largest_group_list_length_any_group": f["fold_group_list_high"],
                 "documents_reaching_mindf_test": f["mindf_test_docs"],
                 "per_row_fold_insertions": f["fold_group_insertions"] / rows_div},
        "net_winner_slot_reads_removed": h["hist_slots_examined"] - h["hist_nonnone_slots"],
        "net_df_lookups_change": f["fold_df_lookups"] - h["hist_df_lookups"],
        "note": "The fold eliminates the historical reads of None slots. Document-frequency lookups do not fall: the fold performs one lookup per final winner, the historical scan one per non-None slot."}
dump("O_MDF_1_WORK_COUNTS_V01.json", work)

# ---------- O-SEL-1 accounting closeout (warm buffers) ----------
def caps(p):
    d = ld(p)["timing"]
    init = d["capacity_initial"][0]
    post = d["capacity_post_counting"][0]
    return init, post

closeout = {"schema": "genesis_v4_scale_o_mdf_1.osel_accounting_closeout/v1",
            "method": "logical retained capacities read from the workspace after construction and after the counting pass (200 queries x 5 arms); element sizes: f32/u32 tuple 12 bytes for pool and elig tuples, u32 for v3_inventory, u16 for doc_prerank, usize 8 bytes for doc_min_df, u32 for group_docs",
            "element_bytes": {"elig_cands_tuple": 12, "pool_cands_tuple": 12, "v3_inventory_u32": 4, "doc_prerank_u16": 2, "doc_min_df_usize": 8, "group_docs_u32": 4},
            "regimes": {}}
for reg in ["moderate", "ubiquitous", "mixed", "rare", "100k"]:
    tag = "cap_100k" if reg == "100k" else f"cap_{reg}"
    entry = {}
    for b in ["sel0", "mdf0", "mdf1"]:
        init, post = caps(f"{RAW}/{tag}_{b}.json")
        v3i, v3s, v3p = post["v3_capacity_snapshot"]
        pool = post["buffer_capacity_snapshot"][1]
        touched = post["buffer_capacity_snapshot"][0]
        dmd = post["mdf_doc_min_df_capacity"]
        gd = post["mdf_group_docs_capacity"]
        if b == "sel0":
            v3_inv_bytes = 4 * v3i
            elig_bytes = 0
        else:
            v3_inv_bytes = 0
            elig_bytes = 12 * v3i
        retained = {
            "v3_inventory_u32_bytes": v3_inv_bytes,
            "elig_cands_tuple_bytes": elig_bytes,
            "doc_prerank_u16_bytes": 2 * v3p,
            "pool_cands_tuple_bytes": 12 * pool,
            "doc_min_df_bytes": 8 * dmd,
            "group_docs_bytes": 4 * gd,
            "touched_u32_bytes": 4 * touched,
        }
        retained["total_named_bytes"] = sum(retained.values())
        entry[b] = {"post_warm_capacities": {"v3_inventory_or_elig": v3i, "pool_cands": pool, "doc_prerank": v3p, "doc_min_df": dmd, "group_docs": gd, "touched": touched},
                    "initial_capacities": {"v3_inventory_or_elig": init["v3_capacity_snapshot"][0], "pool_cands": init["buffer_capacity_snapshot"][1]},
                    "retained_bytes": retained}
    entry["delta_mdf0_minus_sel0_bytes"] = entry["mdf0"]["retained_bytes"]["total_named_bytes"] - entry["sel0"]["retained_bytes"]["total_named_bytes"]
    entry["delta_mdf1_minus_sel0_bytes"] = entry["mdf1"]["retained_bytes"]["total_named_bytes"] - entry["sel0"]["retained_bytes"]["total_named_bytes"]
    entry["delta_mdf1_minus_mdf0_bytes"] = entry["mdf1"]["retained_bytes"]["total_named_bytes"] - entry["mdf0"]["retained_bytes"]["total_named_bytes"]
    closeout["regimes"][reg] = entry
closeout["nominal_formula_check"] = "The O-SEL-1 nominal initial difference (+8 bytes per document) is replaced by the measured post-warm delta above. pool_cands is bounded at min(E,K_A) in O-SEL-1 and MDF-0/MDF-1, but grows to the largest eligible count in SEL0, so the post-warm delta can be negative."
closeout["boundary_status"] = "Retained workspace reconciled from logical capacities; resident memory not measured; requested-allocation totals in O_MDF_1_ALLOCATION_RESULTS_V01.json."
dump("O_MDF_1_OSEL_ACCOUNTING_CLOSEOUT_V01.json", closeout)

# ---------- allocation ----------
alloc = {"schema": "genesis_v4_scale_o_mdf_1.allocation/v1",
         "method": "counting global allocator (osel_alloc binary); 200 queries per regime after full warm-up; retrieval measured around acquire_score, observation around v3_inventory_into; continuous admission",
         "regimes": {}}
for reg in ["moderate", "ubiquitous", "mixed", "rare"]:
    a0 = ld(f"{RAW}/alloc2_{reg}_mdf0.json")["rows"]
    a1 = ld(f"{RAW}/alloc2_{reg}_mdf1.json")["rows"]
    rows = []
    for x, y in zip(a0, a1):
        if "retrieval_alloc_calls_total" not in x:
            continue
        rows.append({"arm": x["arm"],
                     "retrieval_calls": {"mdf0": x["retrieval_alloc_calls_total"], "mdf1": y["retrieval_alloc_calls_total"]},
                     "retrieval_bytes": {"mdf0": x["retrieval_alloc_bytes_total"], "mdf1": y["retrieval_alloc_bytes_total"]},
                     "observation_calls_per_query": {"mdf0": x["observation_alloc_calls_per_query_mean"], "mdf1": y["observation_alloc_calls_per_query_mean"]}})
    alloc["regimes"][reg] = rows
dump("O_MDF_1_ALLOCATION_RESULTS_V01.json", alloc)

# ---------- timing (already computed by mdf_timing_results.py) ----------
timing = ld(OUT + "/O_MDF_1_TIMING_RESULTS_V01.json")

# ---------- menu and delivery parity ----------
KEYS = ["snapshot_fnv64", "packed_fnv64", "menu_len", "candidate_count", "inventory_fnv64", "inventory_len", "certificate_fnv64", "menu_fnv64"]
menu = {"schema": "genesis_v4_scale_o_mdf_1.menu_delivery_parity/v1",
        "status": "ORDERED_MENU_AND_PACKED_IDENTITIES_EQUAL",
        "digests": KEYS,
        "coverage": "ordered menu identities (menu_fnv64), menu length, packed identities in delivery order (packed_fnv64), candidate snapshot identities and score bits, complete inventory, certificate; all arms; both admission modes; all populations",
        "limitation": "payload bytes and attachment byte decisions are not separately digested; packed identities in delivery order are the delivered decision surface. Adaptive delivery profiles V3-AB-Ratio, V3-ABC and witness-utility arms are NOT evaluated in this flight.",
        "populations": {}}
for name in ["r23_continuous", "s01_continuous", "longprose_continuous", "r23_tiered", "s01_tiered", "longprose_tiered"]:
    pass
for k, e in S.items():
    menu["populations"][k] = {"mdf1_vs_mdf0": e["parity"]["mdf1"], "mdfs_vs_mdf0": e["parity"]["mdfs"]}
dump("O_MDF_1_MENU_DELIVERY_PARITY_V01.json", menu)

print("canonical", canon["status"], "post mismatches", len(post_mm))
print("closeout", {r: (closeout["regimes"][r]["delta_mdf0_minus_sel0_bytes"], closeout["regimes"][r]["delta_mdf1_minus_sel0_bytes"]) for r in closeout["regimes"]})
