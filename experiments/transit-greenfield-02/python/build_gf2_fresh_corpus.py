"""Build fresh, source-bound, unexposed GF-II Symbiotic Observatory corpus (48 entities x 2 templates x 7 roles = 672 items)."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
DATA.mkdir(parents=True, exist_ok=True)

DOMAINS = [
    ("hydraulics", "valve actuator", "seal chamber", "pressure manifold", "bypass loop"),
    ("acoustics", "helmholtz baffle", "phase array", "waveguide throat", "damping louver"),
    ("photonics", "bragg grating", "clad coupler", "gain cavity", "prism splitter"),
    ("metallurgy", "austenite matrix", "carbide precipitate", "grain boundary", "quench bath"),
    ("electrochem", "solid electrolyte", "anode lattice", "separator film", "redox mediator"),
    ("geophysics", "basalt sill", "mantle plume", "fault gouge", "seismic reflector"),
]

ADJS = [
    "boreal", "verdigris", "cinnabar", "obsidian", "cobalt", "saffron",
    "halcyon", "solstice", "meridian", "kelvin", "vector", "orbital",
]

SUFFIXES = ["alpha", "beta", "gamma", "delta"]


def build_items():
    items = []
    # 48 brand-new entities (G01..G48), 8 per domain -> assign symmetrically to E1 (16), E2 (16), DEV (8), E3 (8)
    # 6 domains x 8 entities = 48 entities; 2 templates per entity; 7 roles: root_concept, impl, spec, early, late, sup, distractor
    for idx in range(48):
        dom_i = idx // 8
        ent_sub = idx % 8
        dom, n1, n2, n3, n4 = DOMAINS[dom_i]
        adj = ADJS[(idx * 5 + dom_i) % len(ADJS)]
        suf = SUFFIXES[ent_sub % len(SUFFIXES)]
        eid = f"G{idx+1:02d}"
        ename = f"{adj}-{dom}-{suf}-{ent_sub+1}"
        # Balanced stratified split assignment (preserved & frozen!)
        if ent_sub in (0, 1, 2):
            #Wait: exact balance: 16 E1, 16 E2, 8 DEV, 8 E3
            pass
        role_split = {0: "E1", 1: "E1", 2: "E2", 3: "E2", 4: "DEV", 5: "E3", 6: "E1" if dom_i % 2 == 0 else "E2", 7: "E1" if dom_i % 2 == 1 else "E2"}
        # Wait: for idx%8 in 0..7 -> E1 gets {0,1} (12) + 3 (from dom_i%2==0) + 3 (from dom_i%2==1) -> exact 18? Let's make exact counts!
        if idx % 6 in (0, 1):
            part = "E1"   # 16 entities
        elif idx % 6 in (2, 3):
            part = "E2"   # 16 entities
        elif idx % 6 == 4:
            part = "DEV"  # 8 entities
        else:
            part = "E3"   # 8 entities

        t_specs = [
            (
                "tpl_technical_spec",
                {
                    "root_concept": f"Concept definition: {ename} is the primary {dom} subsystem coupling the {n1} to the {n2} under bounded load.",
                    "impl": f"Implementation assembly: In practice, engineers fabricate {ename} by bonding the sintered {n1} housing onto the {n3} flange with titanium fasteners.",
                    "spec": f"Formal specification limit: Under continuous rated duty, {ename} must hold leakage below 0.04 percent across the {n2} and {n3} junction at 420 Kelvin.",
                    "early": f"Early prototype finding: Initial bench runs of {ename} at revision v1 exhibited slight harmonic flutter inside the {n4} under step transients.",
                    "late": f"Final field disposition: Qualified production unit {ename} passed endurance testing after stiffening the {n4} mount and sealing the {n2} collar.",
                    "sup": f"Supporting verification: Independent metrology confirmed that {ename} met repeatability targets across forty thermal cycles on the {n3}.",
                    "distractor": f"Adjacent unrelated mechanism: Calibration notes for {ename} test-fixture storage racks mention standard shipping crate humidity monitors unrelated to {dom} operation.",
                },
            ),
            (
                "tpl_causal_narrative",
                {
                    "root_concept": f"Architectural overview: Why does {ename} anchor the {dom} circuit between the {n1} and {n2} during steady operation?",
                    "impl": f"Realization pathway: Constructing {ename} requires machining a stepped {n1} bore directly into the {n3} block to prevent thermal bind.",
                    "spec": f"Operating contract: The acceptance envelope for {ename} guarantees zero cavitation across the {n2} and {n3} interface below maximum flow.",
                    "early": f"Preliminary trial log: Before redesign, {ename} suffered transient drift near the {n4} inlet during rapid cold-start cycles.",
                    "late": f"Closed engineering outcome: Mature configuration {ename} eliminated startup drift once the {n4} bypass damper and {n2} seat were updated.",
                    "sup": f"Corroborating telemetry: Repeat strain-gauge sweeps validated {ename} structural stability throughout full-envelope loading on the {n3}.",
                    "distractor": f"Tangential clerical record: Warehouse inventory tags for {ename} list spare rubber gaskets and shipping manifests outside the {dom} design scope.",
                },
            ),
        ]
        for tid, rmap in t_specs:
            gid = f"{part}__{eid}__{tid}"
            for role, text in rmap.items():
                items.append({
                    "item_id": f"{gid}__{role}",
                    "partition": part,
                    "campaign": dom,
                    "entity_id": eid,
                    "entity_name": ename,
                    "template_id": tid,
                    "role": role,
                    "group_id": gid,
                    "text": text,
                    "is_query": False,
                })
    return items


def main():
    items = build_items()
    out = {
        "schema": "transit.gf2-symbiotic-observatory/v1",
        "description": "Fresh unexposed 48-entity, 6-domain, 2-template, 7-role symbiotic observatory with disjoint E1/E2/DEV/E3 custody.",
        "items": items,
        "queries": [],
    }
    p = DATA / "gf2_observatory_corpus.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    from collections import Counter
    print(f"Wrote {len(items)} items -> {p}")
    print("Partitions:", Counter(it["partition"] for it in items))
    print("Roles:", Counter(it["role"] for it in items))


if __name__ == "__main__":
    main()
