"""Clean-Room Independent GEN-00 Calibration v02 G-E Generator (`DIAGNOSTIC_G_E_V02`).

Zero imports or shared template strings with `gen_tier1_v02_primary.py` or `gen_tier1_v02_sentinels.py`.
Generates 18 clean-room G-E construction families (144 queries) across G1..G6 with C1..C6 fixes:
  - C1: 100% physically feasible under (item<=24, bytes<=32768, tokens<=1500)
  - C2: Full sensitivity ladder verified under actual tokenizer multisets (true_bag_identical vs lexical_count)
  - C3: Zero unique case IDs on G4; G6 splits explicit as_of vs implicit-current (no active/current cheat markers)
  - C6: Compound & morphology under realistic distractor competition
"""

from collections import Counter
import json
from pathlib import Path
import sys

sys.dont_write_bytecode = True


def clean_tok(txt: str):
    out, buf = [], []
    for ch in txt:
        if ch.isalnum() or ch == "_":
            buf.append(ch.lower())
        elif buf:
            out.append("".join(buf))
            buf.clear()
    if buf:
        out.append("".join(buf))
    return out


def assert_multiset_eq(a: str, b: str, label: str):
    ca, cb = Counter(clean_tok(a)), Counter(clean_tok(b))
    assert ca == cb, f"Cleanroom multiset mismatch in {label}: {ca - cb} / {cb - ca}"


def build_cleanroom_ge_v2(seed0: int = 190000):
    passages = []
    queries = []
    next_pid = 80000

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

    # 1. G1_CLEANROOM_COMPOUND_MORPH: 2 fams x 8 q = 16 q
    # Fam 0: pure hyphen/snake split mismatch (C6 P2a verification)
    fam_g1_0 = "fam_v2_ge_comp_pure"
    for qi in range(8):
        s_tok = f"subsea_cable_r{qi}"
        h_tok = f"subsea-cable-r{qi}"
        wt = f"Acoustic log isolates {h_tok} exclusively."
        pw = push_doc("Acoustic telemetry", wt)
        pf = push_doc("Adjacent cable", f"Spare line subsea-cable-r9{qi} offline.")
        queries.append({
            "query_id": f"{fam_g1_0}_q{qi}", "axis": "G1", "cell_id": "G1_COMPOUND_AND_MORPH",
            "novelty_tier": "G-E", "family_id": fam_g1_0, "seed": seed0 + qi,
            "intended_property": "INVARIANCE", "sub_type": "cleanroom_compound_split_only",
            "text": s_tok,
            "witness_alternatives": [[{"passage_id": pw, "start_byte": 0, "end_byte": len(wt), "requires_attachment": False}]],
            "semantic_foils": [{"passage_id": pf, "foil_reason": "cleanroom_compound_mismatch", "stale_revision": False}],
        })

    # Fam 1: compound + morphology under 10-doc bridge competition
    fam_g1_1 = "fam_v2_ge_morph_bridge"
    for qi in range(8):
        camel = f"OrbitalLinkV2Q{qi}"
        kebab = f"orbital-link-v2-q{qi}"
        q_v, w_v = ("stabilizing", "stabilized") if qi % 2 == 0 else ("encrypting", "encrypted")
        wt = f"Gnc transponder {w_v} downlink telemetry through {kebab} bus."
        pw = push_doc(f"Transponder {w_v} downlink", wt)
        foils = []
        for di in range(10):
            ft = f"Decoy transponder {q_v} downlink telemetry echo {di} on ground bench."
            pf = push_doc("Decoy downlink", ft)
            foils.append({"passage_id": pf, "foil_reason": "cleanroom_morph_bridge_foil", "stale_revision": False})
        queries.append({
            "query_id": f"{fam_g1_1}_q{qi}", "axis": "G1", "cell_id": "G1_COMPOUND_AND_MORPH",
            "novelty_tier": "G-E", "family_id": fam_g1_1, "seed": seed0 + 50 + qi,
            "intended_property": "SENSITIVITY", "sub_type": "cleanroom_compound_plus_morph_pressure",
            "text": f"transponder {q_v} downlink {camel}",
            "witness_alternatives": [[{"passage_id": pw, "start_byte": 0, "end_byte": len(wt), "requires_attachment": False}]],
            "semantic_foils": foils,
        })

    # 2. G2_CLEANROOM_LADDER: 5 fams x 8 q = 40 q (C2 clean-room sensitivity ladder)
    # Fam 0: adjacent control
    fam_g2_0 = "fam_v2_ge_adj_ctrl"
    for pi in range(4):
        pair_id = f"ge2_pair_adj_{pi}"
        l, r = f"relay_east_v2_{pi}", f"relay_west_v2_{pi}"
        t1 = f"Substation interlock: {l} isolates {r} during fault."
        t2 = f"Substation interlock: {r} isolates {l} during fault."
        assert_multiset_eq(t1, t2, fam_g2_0)
        p1, p2 = push_doc("Substation interlock", t1), push_doc("Substation interlock", t2)
        queries.append({
            "query_id": f"{fam_g2_0}_q{2*pi}_a", "axis": "G2", "cell_id": "G2_STRUCTURAL_LADDER",
            "novelty_tier": "G-E", "family_id": fam_g2_0, "seed": seed0 + 100 + 2 * pi,
            "intended_property": "SENSITIVITY", "pair_group_id": pair_id, "is_matched_collision_case": True,
            "pair_contrast_type": "true_bag_identical", "sub_type": "cleanroom_adjacent_ctrl",
            "text": f"{l} isolates {r} fault",
            "witness_alternatives": [[{"passage_id": p1, "start_byte": 0, "end_byte": len(t1), "requires_attachment": False}]],
            "semantic_foils": [{"passage_id": p2, "foil_reason": "cleanroom_adj_reversal", "stale_revision": False}],
        })
        queries.append({
            "query_id": f"{fam_g2_0}_q{2*pi+1}_b", "axis": "G2", "cell_id": "G2_STRUCTURAL_LADDER",
            "novelty_tier": "G-E", "family_id": fam_g2_0, "seed": seed0 + 100 + 2 * pi + 1,
            "intended_property": "SENSITIVITY", "pair_group_id": pair_id, "is_matched_collision_case": True,
            "pair_contrast_type": "true_bag_identical", "sub_type": "cleanroom_adjacent_ctrl",
            "text": f"{r} isolates {l} fault",
            "witness_alternatives": [[{"passage_id": p2, "start_byte": 0, "end_byte": len(t2), "requires_attachment": False}]],
            "semantic_foils": [{"passage_id": p1, "foil_reason": "cleanroom_adj_reversal", "stale_revision": False}],
        })

    # Fam 1: non-adjacent with intervening modifiers
    fam_g2_1 = "fam_v2_ge_nonadj_mod"
    for pi in range(4):
        pair_id = f"ge2_pair_nonadj_{pi}"
        l, r = f"thruster_ge_a{pi}", f"valve_ge_b{pi}"
        t1 = f"Orbital manifold {l} despite temporary thermal hysteresis drives backup {r} regulator."
        t2 = f"Orbital manifold {r} despite temporary thermal hysteresis drives backup {l} regulator."
        assert_multiset_eq(t1, t2, fam_g2_1)
        p1, p2 = push_doc("Orbital manifold", t1), push_doc("Orbital manifold", t2)
        queries.append({
            "query_id": f"{fam_g2_1}_q{2*pi}_a", "axis": "G2", "cell_id": "G2_STRUCTURAL_LADDER",
            "novelty_tier": "G-E", "family_id": fam_g2_1, "seed": seed0 + 150 + 2 * pi,
            "intended_property": "SENSITIVITY", "pair_group_id": pair_id, "is_matched_collision_case": True,
            "pair_contrast_type": "true_bag_identical", "sub_type": "cleanroom_nonadj_modifier",
            "text": f"{l} drives {r} regulator",
            "witness_alternatives": [[{"passage_id": p1, "start_byte": 0, "end_byte": len(t1), "requires_attachment": False}]],
            "semantic_foils": [{"passage_id": p2, "foil_reason": "cleanroom_nonadj_flip", "stale_revision": False}],
        })
        queries.append({
            "query_id": f"{fam_g2_1}_q{2*pi+1}_b", "axis": "G2", "cell_id": "G2_STRUCTURAL_LADDER",
            "novelty_tier": "G-E", "family_id": fam_g2_1, "seed": seed0 + 150 + 2 * pi + 1,
            "intended_property": "SENSITIVITY", "pair_group_id": pair_id, "is_matched_collision_case": True,
            "pair_contrast_type": "true_bag_identical", "sub_type": "cleanroom_nonadj_modifier",
            "text": f"{r} drives {l} regulator",
            "witness_alternatives": [[{"passage_id": p2, "start_byte": 0, "end_byte": len(t2), "requires_attachment": False}]],
            "semantic_foils": [{"passage_id": p1, "foil_reason": "cleanroom_nonadj_flip", "stale_revision": False}],
        })

    # Fam 2: passive construction
    fam_g2_2 = "fam_v2_ge_passive"
    for pi in range(4):
        pair_id = f"ge2_pair_pas_{pi}"
        l, r = f"signal_ge_x{pi}", f"interlock_ge_y{pi}"
        t1 = f"Rail control confirms {r} is cleared by {l} ahead of switch."
        t2 = f"Rail control confirms {l} is cleared by {r} ahead of switch."
        assert_multiset_eq(t1, t2, fam_g2_2)
        p1, p2 = push_doc("Rail control", t1), push_doc("Rail control", t2)
        queries.append({
            "query_id": f"{fam_g2_2}_q{2*pi}_a", "axis": "G2", "cell_id": "G2_STRUCTURAL_LADDER",
            "novelty_tier": "G-E", "family_id": fam_g2_2, "seed": seed0 + 200 + 2 * pi,
            "intended_property": "SENSITIVITY", "pair_group_id": pair_id, "is_matched_collision_case": True,
            "pair_contrast_type": "true_bag_identical", "sub_type": "cleanroom_passive_voice",
            "text": f"{l} cleared {r} switch",
            "witness_alternatives": [[{"passage_id": p1, "start_byte": 0, "end_byte": len(t1), "requires_attachment": False}]],
            "semantic_foils": [{"passage_id": p2, "foil_reason": "cleanroom_passive_flip", "stale_revision": False}],
        })
        queries.append({
            "query_id": f"{fam_g2_2}_q{2*pi+1}_b", "axis": "G2", "cell_id": "G2_STRUCTURAL_LADDER",
            "novelty_tier": "G-E", "family_id": fam_g2_2, "seed": seed0 + 200 + 2 * pi + 1,
            "intended_property": "SENSITIVITY", "pair_group_id": pair_id, "is_matched_collision_case": True,
            "pair_contrast_type": "true_bag_identical", "sub_type": "cleanroom_passive_voice",
            "text": f"{r} cleared {l} switch",
            "witness_alternatives": [[{"passage_id": p2, "start_byte": 0, "end_byte": len(t2), "requires_attachment": False}]],
            "semantic_foils": [{"passage_id": p1, "foil_reason": "cleanroom_passive_flip", "stale_revision": False}],
        })

    # Fam 3: clause-separated conditional
    fam_g2_3 = "fam_v2_ge_cond"
    for pi in range(4):
        pair_id = f"ge2_pair_cond_{pi}"
        c1, c2, c3 = f"sensor_g{pi}", f"damper_g{pi}", f"vent_g{pi}"
        t1 = f"Hvac loop: if {c1} rises, {c2} closes. Afterward {c3} opens."
        t2 = f"Hvac loop: if {c2} closes, {c1} rises. Afterward {c3} opens."
        assert_multiset_eq(t1, t2, fam_g2_3)
        p1, p2 = push_doc("Hvac loop", t1), push_doc("Hvac loop", t2)
        queries.append({
            "query_id": f"{fam_g2_3}_q{2*pi}_a", "axis": "G2", "cell_id": "G2_STRUCTURAL_LADDER",
            "novelty_tier": "G-E", "family_id": fam_g2_3, "seed": seed0 + 250 + 2 * pi,
            "intended_property": "SENSITIVITY", "pair_group_id": pair_id, "is_matched_collision_case": True,
            "pair_contrast_type": "true_bag_identical", "sub_type": "cleanroom_clause_conditional",
            "text": f"{c1} rises {c2} closes {c3} opens",
            "witness_alternatives": [[{"passage_id": p1, "start_byte": 0, "end_byte": len(t1), "requires_attachment": False}]],
            "semantic_foils": [{"passage_id": p2, "foil_reason": "cleanroom_cond_flip", "stale_revision": False}],
        })
        queries.append({
            "query_id": f"{fam_g2_3}_q{2*pi+1}_b", "axis": "G2", "cell_id": "G2_STRUCTURAL_LADDER",
            "novelty_tier": "G-E", "family_id": fam_g2_3, "seed": seed0 + 250 + 2 * pi + 1,
            "intended_property": "SENSITIVITY", "pair_group_id": pair_id, "is_matched_collision_case": True,
            "pair_contrast_type": "true_bag_identical", "sub_type": "cleanroom_clause_conditional",
            "text": f"{c2} closes {c1} rises {c3} opens",
            "witness_alternatives": [[{"passage_id": p2, "start_byte": 0, "end_byte": len(t2), "requires_attachment": False}]],
            "semantic_foils": [{"passage_id": p1, "foil_reason": "cleanroom_cond_flip", "stale_revision": False}],
        })

    # Fam 4: negation-scope true bag-identical (ZERO duplicate modality tokens!)
    fam_g2_4 = "fam_v2_ge_negscope"
    for pi in range(4):
        pair_id = f"ge2_pair_neg_{pi}"
        unit = f"hood_ge_v2_{pi}"
        t1 = f"Cleanroom order {unit}: shielding is armed; purge is not bypassed."
        t2 = f"Cleanroom order {unit}: shielding is not armed; purge is bypassed."
        assert_multiset_eq(t1, t2, fam_g2_4)
        p1, p2 = push_doc("Cleanroom order", t1), push_doc("Cleanroom order", t2)
        queries.append({
            "query_id": f"{fam_g2_4}_q{2*pi}_a", "axis": "G2", "cell_id": "G2_STRUCTURAL_LADDER",
            "novelty_tier": "G-E", "family_id": fam_g2_4, "seed": seed0 + 300 + 2 * pi,
            "intended_property": "SENSITIVITY", "pair_group_id": pair_id, "is_matched_collision_case": True,
            "pair_contrast_type": "true_bag_identical", "sub_type": "cleanroom_negation_scope",
            "text": f"{unit} shielding armed purge not bypassed",
            "witness_alternatives": [[{"passage_id": p1, "start_byte": 0, "end_byte": len(t1), "requires_attachment": False}]],
            "semantic_foils": [{"passage_id": p2, "foil_reason": "cleanroom_negscope_flip", "stale_revision": False}],
        })
        queries.append({
            "query_id": f"{fam_g2_4}_q{2*pi+1}_b", "axis": "G2", "cell_id": "G2_STRUCTURAL_LADDER",
            "novelty_tier": "G-E", "family_id": fam_g2_4, "seed": seed0 + 300 + 2 * pi + 1,
            "intended_property": "SENSITIVITY", "pair_group_id": pair_id, "is_matched_collision_case": True,
            "pair_contrast_type": "true_bag_identical", "sub_type": "cleanroom_negation_scope",
            "text": f"{unit} shielding not armed purge bypassed",
            "witness_alternatives": [[{"passage_id": p2, "start_byte": 0, "end_byte": len(t2), "requires_attachment": False}]],
            "semantic_foils": [{"passage_id": p1, "foil_reason": "cleanroom_negscope_flip", "stale_revision": False}],
        })

    # 3. G3_CLEANROOM_COMPOUND_MULTI: 3 fams x 8 q = 24 q (feasible compound + multi-passage + attachment + staleness)
    for fi in range(3):
        fam = f"fam_v2_ge_comp_{fi}"
        for qi in range(8):
            cid = f"subsea_node_{fi}_{qi}"
            chyp = f"subsea-node-{fi}-{qi}"
            t1 = f"Phase alpha: {chyp} binds sonar_link before epoch_5."
            t2 = f"Phase beta: epoch_5 arms acoustic_beacon with attached diagram."
            pa = push_doc(f"Alpha {chyp}", t1, att=0, v_from=5000)
            pb = push_doc("Beta epoch_5", t2, att=2048, v_from=5000)
            pf = push_doc(f"Old {cid}", f"Retired epoch_2 {cid} sonar_link note without acoustic_beacon diagram.", att=0, v_from=1000, v_to=5000, stale=True)
            queries.append({
                "query_id": f"{fam}_q{qi}", "axis": "G3", "cell_id": "G3_CROSS_AXIS_COMPOSITIONS",
                "novelty_tier": "G-E", "family_id": fam, "seed": seed0 + 500 + fi * 20 + qi,
                "intended_property": "SENSITIVITY",
                "text": f"{cid} sonar_link epoch_5 acoustic_beacon",
                "witness_alternatives": [[
                    {"passage_id": pa, "start_byte": 0, "end_byte": len(t1), "requires_attachment": False},
                    {"passage_id": pb, "start_byte": 0, "end_byte": len(t2), "requires_attachment": True},
                ]],
                "semantic_foils": [{"passage_id": pf, "foil_reason": "cleanroom_stale_compound", "stale_revision": True}],
            })

    # 4. G4_CLEANROOM_HOMOGRAPH_DOMAIN: 3 fams x 8 q = 24 q (C3: ZERO unique ID cheats!)
    ge_homograph_bank = [
        # orbital_gnc vs culinary/music
        [
            ("orbital gnc reaction wheel burn attitude pitch", "spacecraft reaction wheel performs thruster burn correcting attitude pitch drift.", "artisan bakery oven caramelizes sugar burn glaze atop tart crust."),
            ("apogee thruster propellant ullage tank pressure", "kick stage settles propellant tank ullage ahead of apogee ignition.", "garden rain tank collects roof runoff ahead of summer watering."),
            ("star tracker quaternion frame alignment bias", "optical star tracker calibrates attitude frame quaternion matrix.", "bicycle welder aligns chrome steel frame triangle jig."),
            ("solar array gimbal harmonic damper mode", "deployable wing tunes gimbal servo harmonic damping coefficient.", "brass trombone slides tuning crook altering harmonic overtone pitch."),
            ("telemetry downlink reed solomon frame sync", "avionics encoder wraps frame sync symbols around telemetry burst.", "gallery carpenter joins oak picture frame corners smoothly."),
            ("heatshield ablative phenolic tile bondline", "reentry capsule inspects phenolic tile adhesive bondline integrity.", "kitchen backsplash grouts ceramic mosaic tile wall border."),
            ("docking adapter magnetic capture latch pin", "berthing ring actuates magnetic capture latch pin mechanism.", "wooden garden gate fastens wrought iron latch pin post."),
            ("avionics dual bus crossbar arbitration fault", "flight computer resolves crossbar bus arbitration timeout cleanly.", "municipal transit bus route adjusts downtown express schedule."),
        ],
        # grid_substation vs finance/carpentry
        [
            ("substation transformer tap changer voltage arc", "stepdown transformer adjusts tap changer coil avoiding voltage arc.", "plumbing wrench turns copper water tap valve handle slowly."),
            ("synchrophasor grid frequency droop governor response", "turbine governor modulates phase droop stabilizing substation bus frequency.", "theater stage dimmer lowers spotlight phase angle smoothly."),
            ("protective relay differential current trip zone", "feeder relay trips circuit breaker upon differential current imbalance.", "backpacker packs waterproof poncho before mountain hiking trip."),
            ("capacitor bank reactive power factor correction", "substation capacitor bank injects reactive vars lifting feeder power factor.", "commercial bank branch verifies teller vault cash ledger daily."),
            ("breaker recloser lockout fault isolation curve", "line recloser enters lockout state isolating overhead feeder fault.", "factory union labor negotiation averts weekend plant lockout."),
            ("insulator corona discharge ultrasonic inspection", "high voltage insulator string shows zero corona acoustic emission.", "solar eclipse photograph captures glowing outer corona halo."),
            ("grounding mesh step potential earth resistance", "substation grounding grid limits step potential during earth fault.", "choreography instructor demonstrates quickstep dance footwork pattern."),
            ("underground xlpe cable sheath bonding link", "hv cable trench crossbonds metallic sheath reducing circulating current.", "knitting pattern loops wool yarn sheath around needle shaft."),
        ],
        # rail_signaling vs music/athletics
        [
            ("wayside interlocking track circuit shunt occupancy", "track circuit detects axle shunt occupying wayside signal block.", "stadium sprinter crouches beside starting block on track lane."),
            ("cab signaling transponder balise braking curve", "wayside balise transmits braking distance curve toward locomotive cab.", "baseball pitcher throws sharp breaking curve pitch across plate."),
            ("turnout switch point blade detector frog", "motorized switch locks turnout blade securely against stock rail.", "table lamp toggles brass rotary switch beside armchair."),
            ("axle counter wheel pulse directional block", "wayside axle counter validates train direction exiting tunnel block.", "city zoning ordinance limits building height per residential block."),
            ("catenary pantograph contact wire stagger tension", "overhead catenary maintains contact wire stagger across rail spans.", "violinist plucks steel treble wire tuning bridge tension."),
            ("derailer scotch block siding clearance marker", "freight siding places scotch block protecting mainline clearance point.", "butcher shop seasons oak cutting block with mineral oil."),
            ("grade crossing gate warning bell timer", "level crossing controller lowers highway gate ahead of express freight.", "medieval castle lowers iron portcullis gate above stone moat."),
            ("dispatch centralized traffic control timetable slot", "rail dispatcher clears express timetable slot through single tunnel.", "casino floor attendant empties coin hopper inside arcade slot."),
        ],
    ]
    for fi, items in enumerate(ge_homograph_bank):
        fam = f"fam_v2_ge_dom_{fi}"
        for qi, (qtxt, wt, ft) in enumerate(items):
            tw = " ".join(qtxt.split()[:3])
            pw = push_doc(tw, wt)
            pf1 = push_doc("General essay", ft)
            pf2 = push_doc("Miscellaneous note", ft + " Everyday hobby overview.")
            queries.append({
                "query_id": f"{fam}_q{qi}", "axis": "G4", "cell_id": "G4_DOMAIN_HOMOGRAPH_DISAMBIG",
                "novelty_tier": "G-E", "family_id": fam, "seed": seed0 + 700 + fi * 20 + qi,
                "intended_property": "SENSITIVITY", "sub_type": "cleanroom_no_id_homograph",
                "text": qtxt,
                "witness_alternatives": [[{"passage_id": pw, "start_byte": 0, "end_byte": len(wt), "requires_attachment": False}]],
                "semantic_foils": [
                    {"passage_id": pf1, "foil_reason": "cleanroom_homograph_foil", "stale_revision": False},
                    {"passage_id": pf2, "foil_reason": "cleanroom_homograph_foil", "stale_revision": False},
                ],
            })

    # 5. G5_CLEANROOM_FEASIBLE_FLOOD: 3 fams x 8 q = 24 q (feasible <= 1,500 tok witnesses under realistic flood/dup pressure!)
    for fi in range(3):
        fam = f"fam_v2_ge_flood_{fi}"
        for qi in range(8):
            anch = f"ge2_anch_{fi}_{qi}"
            sec = f"ge2_pair_{fi}_{qi}"
            # Both witness pieces together ~900 tokens (fit cleanly in 1,500 tokens!), competing with 1,050-tok oversized dups + short flood!
            w1 = f"First cleanroom span {anch} verified. " + ("detail_one " * 400)
            w2 = f"Second cleanroom span {sec} verified. " + ("detail_two " * 400)
            p1 = push_doc(f"{anch} part1", w1)
            p2 = push_doc(f"{sec} part2", w2)
            foils = []
            for di in range(4):
                dt = f"Echo duplicate {anch} {anch} {anch}. " + ("dup_pad " * 1050)
                pf = push_doc(f"{anch} dup_{di}", dt)
                foils.append({"passage_id": pf, "foil_reason": "cleanroom_dup_starve_feasible", "stale_revision": False})
            queries.append({
                "query_id": f"{fam}_q{qi}", "axis": "G5", "cell_id": "G5_FEASIBLE_FLOOD_PRESSURE",
                "novelty_tier": "G-E", "family_id": fam, "seed": seed0 + 900 + fi * 20 + qi,
                "intended_property": "SENSITIVITY",
                "text": f"{anch} {sec}",
                "witness_alternatives": [[
                    {"passage_id": p1, "start_byte": 0, "end_byte": 40, "requires_attachment": False},
                    {"passage_id": p2, "start_byte": 0, "end_byte": 40, "requires_attachment": False},
                ]],
                "semantic_foils": foils,
            })

    # 6. G6_CLEANROOM_REVISION: 2 fams x 8 q = 16 q (C3: Fam 0 = explicit as_of_3000; Fam 1 = implicit-current with ZERO active/current words!)
    fam_g6_0 = "fam_v2_ge_rev_explicit"
    for qi in range(8):
        subj = f"ge2_qrm_exp_{qi}"
        t_old = f"{subj} as_of_3000 threshold=4 during interval t=1000..5000."
        t_fut = f"{subj} as_of_7000 threshold=9 during interval t=5000..open."
        p1 = push_doc(f"{subj} interval_a", t_old, v_from=1000, v_to=5000, rgroup=subj, stale=False)
        p2 = push_doc(f"{subj} interval_b", t_fut, v_from=5000, v_to=None, rgroup=subj, stale=True)
        queries.append({
            "query_id": f"{fam_g6_0}_q{qi}", "axis": "G6", "cell_id": "G6_EXPLICIT_VERSION_OR_ASOF",
            "novelty_tier": "G-E", "family_id": fam_g6_0, "seed": seed0 + 1100 + qi,
            "intended_property": "SENSITIVITY", "sub_type": "cleanroom_explicit_asof",
            "text": f"{subj} as_of_3000 threshold",
            "witness_alternatives": [[{"passage_id": p1, "start_byte": 0, "end_byte": len(t_old), "requires_attachment": False}]],
            "semantic_foils": [{"passage_id": p2, "foil_reason": "cleanroom_future_anachronism", "stale_revision": True}],
        })

    fam_g6_1 = "fam_v2_ge_rev_implicit"
    for qi in range(8):
        subj = f"ge2_pol_imp_{qi}"
        # Zero "active"/"current"/"latest"/"version" tokens in query! Rich competing superseded drafts!
        td1 = f"Superseded working draft {subj} heartrate monitor cadence provisional value t=1000..2500."
        td2 = f"Superseded working draft {subj} heartrate monitor cadence alternate proposal t=2500..4000."
        tc = f"Ratified operational baseline {subj} fixes heartrate monitor cadence at 500ms effective t=4000..open."
        pd1 = push_doc(f"{subj} heartrate monitor cadence", td1, v_from=1000, v_to=2500, rgroup=subj, stale=True)
        pd2 = push_doc(f"{subj} heartrate monitor cadence", td2, v_from=2500, v_to=4000, rgroup=subj, stale=True)
        pc = push_doc(f"{subj} heartrate monitor cadence", tc, v_from=4000, v_to=None, rgroup=subj, stale=False)
        queries.append({
            "query_id": f"{fam_g6_1}_q{qi}", "axis": "G6", "cell_id": "G6_IMPLICIT_CURRENT_VS_DRAFTS",
            "novelty_tier": "G-E", "family_id": fam_g6_1, "seed": seed0 + 1200 + qi,
            "intended_property": "SENSITIVITY", "sub_type": "cleanroom_implicit_current_no_cheats",
            "text": f"{subj} heartrate monitor cadence",
            "witness_alternatives": [[{"passage_id": pc, "start_byte": 0, "end_byte": len(tc), "requires_attachment": False}]],
            "semantic_foils": [
                {"passage_id": pd1, "foil_reason": "cleanroom_superseded_draft_1", "stale_revision": True},
                {"passage_id": pd2, "foil_reason": "cleanroom_superseded_draft_2", "stale_revision": True},
            ],
        })

    assert len(queries) == 144, f"Expected 144 clean-room G-E v02 queries, got {len(queries)}"
    assert len({q["family_id"] for q in queries}) == 18
    return {
        "schema": "genesis_gen.atlas_packet/v2",
        "packet_id": "gen00-t1-diagnostic-ge-v02",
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
    ge_pkt = build_cleanroom_ge_v2()
    (out_dir / "gen00-t1-diagnostic-ge-v02.json").write_text(json.dumps(ge_pkt, indent=2), encoding="utf-8")
    print(f"V02_INDEPENDENT_GE_OK queries={len(ge_pkt['queries'])} passages={len(ge_pkt['passages'])}")


if __name__ == "__main__":
    main()
