"""Clean-Room Independent GEN-00 Tier 1 G-E Environment Generator (GEN_00_DIAGNOSTIC_ON_EXECUTION).

Implemented cleanly with ZERO shared template imports from `gen_tier1_procedural.py`!
Generates 16 G-E construction families (128 queries) across G2, G3, G4, G5, and G6:
  - G2_MATCHED_TOKEN_REVERSAL: 3 families (24 q)
  - G2_NEGATION_AND_MODALITY: 3 families (24 q)
  - G3_CROSS_AXIS_COMPOSITIONS: 3 families (24 q)
  - G4_MULTI_DOMAIN_PROCEDURAL: 3 families (24 q)
  - G5_DUPLICATION_AND_OVERLAP_FLOOD: 2 families (16 q)
  - G6_REVISION_AND_ASOF_SENSITIVITY: 2 families (16 q)

Exposure note (R3): Marked `GEN_00_DIAGNOSTIC_EXPOSED_ONCE_RUN`. Separate unseen G-E
generators/packets will be commissioned for post-00 prospective qualification.
"""

import json
from pathlib import Path
import sys

sys.dont_write_bytecode = True


def build_cleanroom_ge(seed0: int = 90000):
    passages = []
    queries = []
    next_pid = 20000

    def push_doc(title, text, att=0, v_from=None, v_to=None, rgroup=None, stale=False):
        nonlocal next_pid
        pid = next_pid
        next_pid += 1
        passages.append({
            "id": pid,
            "title": title,
            "text": text,
            "attachment_bytes": att,
            "validity_from_ms": v_from,
            "validity_to_ms": v_to,
            "revision_group": rgroup,
            "is_stale_revision": stale,
        })
        return pid

    # 1. G2_MATCHED_TOKEN_REVERSAL: 3 fams x 8 q = 24 q
    rel_verbs = [("blocks", "unblocks"), ("supersedes", "defers"), ("authenticates", "invalidates")]
    for fi, (v1, _v2) in enumerate(rel_verbs):
        fam = f"fam_ge_reversal_{fi}"
        for pi in range(4):
            pair_id = f"ge_pair_rev_{fi}_{pi}"
            lhs, rhs = f"svc_east_{fi}_{pi}", f"svc_west_{fi}_{pi}"
            t_lr = f"Topology state: {lhs} {v1} {rhs} during failover step."
            t_rl = f"Topology state: {rhs} {v1} {lhs} during failover step."
            id_lr = push_doc("Topology state", t_lr)
            id_rl = push_doc("Topology state", t_rl)
            queries.append({
                "query_id": f"{fam}_q{2*pi}_lr",
                "axis": "G2",
                "cell_id": "G2_MATCHED_TOKEN_REVERSAL",
                "novelty_tier": "G-E",
                "family_id": fam,
                "seed": seed0 + fi * 50 + 2 * pi,
                "intended_property": "SENSITIVITY",
                "pair_group_id": pair_id,
                "is_matched_collision_case": True,
                "text": f"{lhs} {v1} {rhs} failover step",
                "witness_alternatives": [[{"passage_id": id_lr, "start_byte": 0, "end_byte": len(t_lr), "requires_attachment": False}]],
                "semantic_foils": [{"passage_id": id_rl, "foil_reason": "cleanroom_role_reversal", "stale_revision": False}],
            })
            queries.append({
                "query_id": f"{fam}_q{2*pi+1}_rl",
                "axis": "G2",
                "cell_id": "G2_MATCHED_TOKEN_REVERSAL",
                "novelty_tier": "G-E",
                "family_id": fam,
                "seed": seed0 + fi * 50 + 2 * pi + 1,
                "intended_property": "SENSITIVITY",
                "pair_group_id": pair_id,
                "is_matched_collision_case": True,
                "text": f"{rhs} {v1} {lhs} failover step",
                "witness_alternatives": [[{"passage_id": id_rl, "start_byte": 0, "end_byte": len(t_rl), "requires_attachment": False}]],
                "semantic_foils": [{"passage_id": id_lr, "foil_reason": "cleanroom_role_reversal", "stale_revision": False}],
            })

    # 2. G2_NEGATION_AND_MODALITY: 3 fams x 8 q = 24 q
    mod_pairs = [
        ("mandatory", "optional", "must enforce", "may bypass"),
        ("enabled", "disabled", "actively enabled", "explicitly disabled"),
        ("approved", "rejected", "strictly approved", "formally rejected"),
    ]
    for fi, (pos, neg, p_phrase, n_phrase) in enumerate(mod_pairs):
        fam = f"fam_ge_modality_{fi}"
        for pi in range(4):
            pair_id = f"ge_pair_mod_{fi}_{pi}"
            subj = f"hook_ge_{fi}_{pi}"
            tp = f"Runtime directive for {subj}: guard is {p_phrase} and never {neg}."
            tn = f"Runtime directive for {subj}: guard is {n_phrase} and never {pos}."
            ip = push_doc("Runtime directive", tp)
            inr = push_doc("Runtime directive", tn)
            queries.append({
                "query_id": f"{fam}_q{2*pi}_pos",
                "axis": "G2",
                "cell_id": "G2_NEGATION_AND_MODALITY",
                "novelty_tier": "G-E",
                "family_id": fam,
                "seed": seed0 + 300 + fi * 50 + 2 * pi,
                "intended_property": "SENSITIVITY",
                "pair_group_id": pair_id,
                "is_matched_collision_case": True,
                "text": f"{subj} guard {p_phrase} {pos}",
                "witness_alternatives": [[{"passage_id": ip, "start_byte": 0, "end_byte": len(tp), "requires_attachment": False}]],
                "semantic_foils": [{"passage_id": inr, "foil_reason": "modality_polarity_flip", "stale_revision": False}],
            })
            queries.append({
                "query_id": f"{fam}_q{2*pi+1}_neg",
                "axis": "G2",
                "cell_id": "G2_NEGATION_AND_MODALITY",
                "novelty_tier": "G-E",
                "family_id": fam,
                "seed": seed0 + 300 + fi * 50 + 2 * pi + 1,
                "intended_property": "SENSITIVITY",
                "pair_group_id": pair_id,
                "is_matched_collision_case": True,
                "text": f"{subj} guard {n_phrase} {neg}",
                "witness_alternatives": [[{"passage_id": inr, "start_byte": 0, "end_byte": len(tn), "requires_attachment": False}]],
                "semantic_foils": [{"passage_id": ip, "foil_reason": "modality_polarity_flip", "stale_revision": False}],
            })

    # 3. G3_CROSS_AXIS_COMPOSITIONS: 3 fams x 8 q = 24 q (compound ID + multi-passage + temporal/attachment)
    for fi in range(3):
        fam = f"fam_ge_comp_{fi}"
        for qi in range(8):
            cid = f"ctrl_plane_v{fi}_{qi}"
            c_hyp = f"ctrl-plane-v{fi}-{qi}"
            t_a = f"Spec part alpha: {c_hyp} binds port_a before epoch_3."
            t_b = f"Spec part beta: epoch_3 activates mirror_z with attached proof."
            pa = push_doc(f"Alpha {c_hyp}", t_a, att=0, v_from=3000)
            pb = push_doc("Beta epoch_3", t_b, att=2048, v_from=3000)
            tf = f"Deprecated epoch_1 {cid} draft without mirror_z proof."
            pf = push_doc(f"Old {cid}", tf, att=0, v_from=1000, v_to=3000, stale=True)
            queries.append({
                "query_id": f"{fam}_q{qi}",
                "axis": "G3",
                "cell_id": "G3_CROSS_AXIS_COMPOSITIONS",
                "novelty_tier": "G-E",
                "family_id": fam,
                "seed": seed0 + 600 + fi * 20 + qi,
                "intended_property": "SENSITIVITY",
                "text": f"{cid} port_a epoch_3 mirror_z",
                "witness_alternatives": [[
                    {"passage_id": pa, "start_byte": 0, "end_byte": len(t_a), "requires_attachment": False},
                    {"passage_id": pb, "start_byte": 0, "end_byte": len(t_b), "requires_attachment": True},
                ]],
                "semantic_foils": [{"passage_id": pf, "foil_reason": "stale_partial_compound", "stale_revision": True}],
            })

    # 4. G4_MULTI_DOMAIN_PROCEDURAL: 3 fams x 8 q = 24 q (maritime, avionics, genomic pipeline domains)
    ge_domains = [
        ("maritime_nav", "rudder_servo", "ais_beacon", "knots", "ballast_trim"),
        ("avionics_fdir", "pitot_probe", "aileron_bus", "mach_lim", "yaw_damper"),
        ("genomic_pipe", "fastq_trim", "bam_sort", "phred_q", "vcf_filter"),
    ]
    for fi, (dname, s1, s2, met, tok) in enumerate(ge_domains):
        fam = f"fam_ge_domain_{fi}"
        for qi in range(8):
            key = f"ge_{dname}_case_{qi}"
            wt = f"Domain {dname} record {key}: {s1} calibrates {s2} via {tok} at {met}."
            ft = f"Unrelated catalog {dname} template describing {s1} nominal bounds without {key}."
            pw = push_doc(f"{dname} {key}", wt)
            pf = push_doc(f"{dname} catalog", ft)
            queries.append({
                "query_id": f"{fam}_q{qi}",
                "axis": "G4",
                "cell_id": "G4_MULTI_DOMAIN_PROCEDURAL",
                "novelty_tier": "G-E",
                "family_id": fam,
                "seed": seed0 + 800 + fi * 20 + qi,
                "intended_property": "SENSITIVITY",
                "text": f"{dname} {key} {s2} {tok}",
                "witness_alternatives": [[{"passage_id": pw, "start_byte": 0, "end_byte": len(wt), "requires_attachment": False}]],
                "semantic_foils": [{"passage_id": pf, "foil_reason": "domain_background_foil", "stale_revision": False}],
            })

    # 5. G5_DUPLICATION_AND_OVERLAP_FLOOD: 2 fams x 8 q = 16 q (near-dup witness budget starvation!)
    for fi in range(2):
        fam = f"fam_ge_dup_starve_{fi}"
        for qi in range(8):
            anchor = f"ge_dup_{fi}_{qi}"
            second = f"ge_second_half_{fi}_{qi}"
            # 3 oversized near-duplicate witnesses covering ONLY part 1 (`anchor`, `12,000` B each!) + concise real pair (part1 `4 KB` + part2 `4 KB`)
            p1_real = push_doc(f"{anchor} part1 concise", f"Part 1 witness {anchor} factual statement." + (" a" * 1800))
            p2_real = push_doc(f"{second} part2 required", f"Part 2 witness {second} complementary conclusion." + (" b" * 1800))
            foils = []
            for di in range(4):
                dup = push_doc(
                    f"{anchor} dup {di}",
                    f"Duplicate verbose echo {anchor} {anchor} {anchor} repeated." + (" echo" * 2400),
                )
                foils.append({"passage_id": dup, "foil_reason": "oversized_duplicate_starving_part2", "stale_revision": False})
            queries.append({
                "query_id": f"{fam}_q{qi}",
                "axis": "G5",
                "cell_id": "G5_DUPLICATION_AND_OVERLAP_FLOOD",
                "novelty_tier": "G-E",
                "family_id": fam,
                "seed": seed0 + 1000 + fi * 20 + qi,
                "intended_property": "SENSITIVITY",
                "text": f"{anchor} {second}",
                "witness_alternatives": [[
                    {"passage_id": p1_real, "start_byte": 0, "end_byte": 40, "requires_attachment": False},
                    {"passage_id": p2_real, "start_byte": 0, "end_byte": 40, "requires_attachment": False},
                ]],
                "semantic_foils": foils,
            })

    # 6. G6_REVISION_AND_ASOF_SENSITIVITY: 2 fams x 8 q = 16 q (historical as_of vs implicit current state)
    for fi in range(2):
        fam = f"fam_ge_temporal_{fi}"
        for qi in range(8):
            item = f"quorum_policy_ge_{fi}_{qi}"
            t1 = f"{item} state sets limit=4 valid t=1000..5000 (initial phase)."
            t2 = f"{item} state sets limit=9 valid t=5000..open (current operational revision)."
            p1 = push_doc(f"{item} rev1", t1, v_from=1000, v_to=5000, rgroup=item, stale=(fi == 1))
            p2 = push_doc(f"{item} rev2", t2, v_from=5000, v_to=None, rgroup=item, stale=(fi == 0))
            if fi == 0:
                # Historical as_of=3000 prefers rev1; rev2 is future/anachronistic
                qtxt = f"{item} as_of_3000 active limit"
                w_id, f_id, w_len = p1, p2, len(t1)
            else:
                # Implicit current state prefers rev2; rev1 is superseded stale
                qtxt = f"{item} current active limit"
                w_id, f_id, w_len = p2, p1, len(t2)
            queries.append({
                "query_id": f"{fam}_q{qi}",
                "axis": "G6",
                "cell_id": "G6_REVISION_AND_ASOF_SENSITIVITY",
                "novelty_tier": "G-E",
                "family_id": fam,
                "seed": seed0 + 1200 + fi * 20 + qi,
                "intended_property": "SENSITIVITY",
                "text": qtxt,
                "witness_alternatives": [[{"passage_id": w_id, "start_byte": 0, "end_byte": w_len, "requires_attachment": False}]],
                "semantic_foils": [{"passage_id": f_id, "foil_reason": "temporal_anachronism_or_stale_revision", "stale_revision": True}],
            })

    assert len(queries) == 128, f"Expected 128 G-E queries, got {len(queries)}"
    assert len({q["family_id"] for q in queries}) == 16
    return {
        "schema": "genesis_gen.atlas_packet/v1",
        "packet_id": "gen00-t1-diagnostic-ge-v01",
        "exposure_status": "GEN_00_DIAGNOSTIC_EXPOSED_ONCE_RUN",
        "depths": [10, 24, 32],
        "primary_depth": 24,
        "item_budget": 24,
        "byte_budget": 32768,
        "token_budget": 1500,
        "multi_field": True,
        "passages": passages,
        "queries": queries,
    }


def main():
    out_dir = Path(r"C:\code land\clean-rust\experiments\genesis-gen-00\data")
    out_dir.mkdir(parents=True, exist_ok=True)
    ge_pkt = build_cleanroom_ge()
    (out_dir / "gen00-t1-diagnostic-ge-v01.json").write_text(json.dumps(ge_pkt, indent=2), encoding="utf-8")
    print(f"INDEPENDENT_GE_OK queries={len(ge_pkt['queries'])} passages={len(ge_pkt['passages'])}")


if __name__ == "__main__":
    main()
