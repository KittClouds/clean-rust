"""Stage 03: Materialize the Seven Logical Source-Admission Lanes (LA2-T, LA2-I, LA2-J, LA2-R, LA2-H, LA2-X, LA2-QX) with zero text duplication."""

import json
import time
from collections import Counter, defaultdict
from pathlib import Path

import pyarrow.parquet as pq

BANK_D_ROOT = Path(r"D:\Kinetic-Kammi\Research-Banks\DV-BANKV2-00")
NORM_ROOT = BANK_D_ROOT / "normalized"
VIEW_ROOT = BANK_D_ROOT / "views"
WS_ROOT = Path(r"C:\code land\clean-rust\experiments\dv-bankv2-00")

CLEARED_FRESH_PARTS = {"DA-ACQ", "DA-CAL", "DA-SELECT", "DA-FRESH"}
CLEARED_SOURCES = {
    "atlas:source:craft:v5.0.2",
    "atlas:source:re-docred:v1",
    "atlas:source:fantasycoref:v1",
    "atlas:source:uner:en_ewt:v2",
}


def main() -> None:
    t0 = time.perf_counter()
    VIEW_ROOT.mkdir(parents=True, exist_ok=True)

    docs = {d["document_id"]: d for d in pq.read_table(NORM_ROOT / "documents.parquet").to_pylist()}

    obs_by_doc = defaultdict(list)
    for o in pq.read_table(NORM_ROOT / "observations.parquet").to_pylist():
        obs_by_doc[o["document_id"]].append(o)

    rels_by_doc = defaultdict(list)
    for r in pq.read_table(NORM_ROOT / "relationships.parquet").to_pylist():
        rels_by_doc[r["document_id"]].append(r)

    roster = json.loads((WS_ROOT / "registries" / "SOURCE-ROSTER-AND-LANES.json").read_text(encoding="utf-8"))

    lanes = {
        "LA2-T": {"doc_ids": set(), "obs_ids": [], "rel_ids": [], "stats": Counter()},
        "LA2-I": {"doc_ids": set(), "obs_ids": [], "rel_ids": [], "stats": Counter()},
        "LA2-J": {"doc_ids": set(), "obs_ids": [], "rel_ids": [], "stats": Counter()},
        "LA2-R": {"doc_ids": set(), "obs_ids": [], "rel_ids": [], "stats": Counter()},
        "LA2-H": {"doc_ids": set(), "obs_ids": [], "rel_ids": [], "stats": Counter()},
        "LA2-X": {"doc_ids": set(), "obs_ids": [], "rel_ids": [], "stats": Counter()},
        "LA2-QX": {"doc_ids": set(), "obs_ids": [], "rel_ids": [], "stats": Counter()},
    }

    for did, doc in sorted(docs.items()):
        part = doc["partition"]
        src = doc["source_id"]
        doc_obs = obs_by_doc[did]
        doc_rels = rels_by_doc[did]

        # LA2-H: Historical regression (GUM + LitBank)
        if part == "DA-REG":
            lanes["LA2-H"]["doc_ids"].add(did)
            lanes["LA2-H"]["obs_ids"].extend(o["observation_id"] for o in doc_obs)
            lanes["LA2-H"]["rel_ids"].extend(r["relationship_id"] for r in doc_rels)
            lanes["LA2-H"]["stats"][f"src:{src}"] += 1
            continue

        if part not in CLEARED_FRESH_PARTS:
            continue

        # Pending-clearance sources (SciER) -> LA2-X strictly
        if src == "atlas:source:scier:acl2024":
            lanes["LA2-X"]["doc_ids"].add(did)
            lanes["LA2-X"]["obs_ids"].extend(o["observation_id"] for o in doc_obs)
            lanes["LA2-X"]["rel_ids"].extend(r["relationship_id"] for r in doc_rels)
            lanes["LA2-X"]["stats"]["scier_docs"] += 1
            lanes["LA2-X"]["stats"]["scier_obs"] += len(doc_obs)
            lanes["LA2-X"]["stats"]["scier_rels"] += len(doc_rels)
            continue

        assert src in CLEARED_SOURCES, f"Unexpected source in cleared partition: {src}"

        # LA2-T: Grounded entity/type observations (H1/H2)
        t_obs = [o for o in doc_obs if o["entity_supervision_available"] and o["annotation_authority"] in ("H1", "H2")]
        if t_obs:
            lanes["LA2-T"]["doc_ids"].add(did)
            lanes["LA2-T"]["obs_ids"].extend(o["observation_id"] for o in t_obs)
            for o in t_obs:
                lanes["LA2-T"]["stats"][f"disp:{o['dv_disposition']}"] += 1
                lanes["LA2-T"]["stats"][f"src:{src}"] += 1

        # LA2-I: Referential identity (H1/H2 IDENTITY + APPOSITION)
        i_rels = [
            r for r in doc_rels
            if r["normalized_relationship_type"] in ("IDENTITY", "APPOSITION")
            and r["annotation_authority"] in ("H1", "H2")
        ]
        if i_rels:
            lanes["LA2-I"]["doc_ids"].add(did)
            lanes["LA2-I"]["rel_ids"].extend(r["relationship_id"] for r in i_rels)
            i_occ_set = {r["source_occurrence_id"] for r in i_rels} | {r["target_occurrence_id"] for r in i_rels}
            lanes["LA2-I"]["obs_ids"].extend(sorted(i_occ_set))
            for r in i_rels:
                lanes["LA2-I"]["stats"][f"regime:{r['observability_regime']}"] += 1
                if r.get("observability_regime") == "OMNISCIENT_WRITER_GOLD":
                    lanes["LA2-I"]["stats"][f"causal_lex:{r.get('causal_lexical_support')}"] += 1

        # LA2-J: Joint typed + identity supervision (both type_sup and IDENTITY in same cleared doc)
        typed_obs = [o for o in doc_obs if o["type_supervision_available"] and o["annotation_authority"] in ("H1", "H2")]
        id_rels = [r for r in doc_rels if r["normalized_relationship_type"] == "IDENTITY" and r["annotation_authority"] in ("H1", "H2")]
        if typed_obs and id_rels:
            lanes["LA2-J"]["doc_ids"].add(did)
            lanes["LA2-J"]["obs_ids"].extend(o["observation_id"] for o in typed_obs)
            lanes["LA2-J"]["rel_ids"].extend(r["relationship_id"] for r in id_rels)
            lanes["LA2-J"]["stats"][f"src:{src}"] += 1

        # LA2-R: Semantic & structural relationships (H1/H2/D1 only; ZERO M1_LLM_ASSISTED!)
        r_rels = [
            r for r in doc_rels
            if r["normalized_relationship_type"] in ("SEMANTIC_RELATION", "APPOSITION", "CONTAINMENT")
            and r["annotation_authority"] in ("H1", "H2", "D1")
        ]
        if r_rels:
            lanes["LA2-R"]["doc_ids"].add(did)
            lanes["LA2-R"]["rel_ids"].extend(r["relationship_id"] for r in r_rels)
            for r in r_rels:
                lanes["LA2-R"]["stats"][f"type:{r['normalized_relationship_type']}"] += 1

        # LA2-X: Isolate M1_LLM_ASSISTED Re2-DocRED additions cleanly
        x_rels = [r for r in doc_rels if r["annotation_authority"] == "M1_LLM_ASSISTED"]
        if x_rels:
            lanes["LA2-X"]["doc_ids"].add(did)
            lanes["LA2-X"]["rel_ids"].extend(r["relationship_id"] for r in x_rels)
            lanes["LA2-X"]["stats"]["re2_llm_relations"] += len(x_rels)

    # Write ID-only lane view files onto Drive D (zero text duplication!)
    lane_summaries = {}
    for lane_name, data in lanes.items():
        slug = lane_name.lower().replace("-", "_")
        view_obj = {
            "contract": "dv-bankv2.logical-lane-view/v1",
            "lane": lane_name,
            "zero_text_duplication": True,
            "document_count": len(data["doc_ids"]),
            "observation_count": len(data["obs_ids"]),
            "relationship_count": len(data["rel_ids"]),
            "stats": dict(data["stats"]),
            "document_ids": sorted(data["doc_ids"]),
            "observation_ids": data["obs_ids"],
            "relationship_ids": data["rel_ids"],
        }
        if lane_name == "LA2-X":
            view_obj["quarantined_zero_download_registries"] = [
                s for s in roster["priority_roster"] + roster["auxiliary_and_screened_sources"]
                if "LA2-X" in s.get("target_lanes", []) and s.get("acquisition_status") != "READY_TO_ACQUIRE_NON_TEST"
            ]
        elif lane_name == "LA2-QX":
            view_obj["excluded_protected_material"] = [
                s for s in roster["auxiliary_and_screened_sources"]
                if "LA2-QX" in s.get("target_lanes", [])
            ] + [
                "CRAFT craft-ids-test.txt (30 articles)",
                "Re-DocRED test_revised.json",
                "Re2-DocRED test_gn+sl / test_gn / test_re / redfm_test_zh",
                "FantasyCoref GFT_split1/test, GFT_split2/test, AFT_split3/test, AFT_original/test",
                "SciER test.jsonl, test_ood.jsonl",
                "UNER_English-EWT en_ewt-ud-test.iob2",
                "GENTLE / GUM test / Few-NERD test / WNUT17 test / CrossNER test / MultiCoNER v2 test",
            ]
            view_obj["inherited_construction_method"] = {
                "source": "freethenation/conll-crossner-ner-with-context (EXCLUDED)",
                "policy": "GENUINE_SOURCE_CONTEXT_RECOVERY_POLICY",
                "rule": "Recover genuine surrounding source context around permitted developmental roots rather than fabricating discourse by concatenating unrelated sentences.",
            }

        (VIEW_ROOT / f"{slug}_view.json").write_text(json.dumps(view_obj, indent=2) + "\n", encoding="utf-8")
        lane_summaries[lane_name] = {
            "documents": view_obj["document_count"],
            "observations": view_obj["observation_count"],
            "relationships": view_obj["relationship_count"],
            "stats": view_obj["stats"],
        }

    # Operational blind views for DA-FRESH and DA-SELECT (zero gold mentions/types/clusters/relations)
    op_dir = VIEW_ROOT / "operational"
    op_dir.mkdir(parents=True, exist_ok=True)
    for part_name in ("DA-FRESH", "DA-SELECT"):
        op_docs = [
            {
                "document_id": d["document_id"],
                "root_id": d["root_id"],
                "source_id": d["source_id"],
                "partition": d["partition"],
                "coordinate_origin": d["coordinate_origin"],
                "paragraph_geometry": d["paragraph_geometry"],
                "byte_length": d["byte_length"],
                "text_sha256": d["text_sha256"],
            }
            for d in sorted(docs.values(), key=lambda x: x["document_id"])
            if d["partition"] == part_name and d["source_id"] in CLEARED_SOURCES
        ]
        slug_p = part_name.lower().replace("-", "_")
        (op_dir / f"{slug_p}_operational_refs.json").write_text(
            json.dumps({
                "contract": "dv-bankv2.operational-blind-view/v1",
                "partition": part_name,
                "document_count": len(op_docs),
                "documents": op_docs,
            }, indent=2) + "\n",
            encoding="utf-8",
        )

    # Future cross-document bank registry (uCDCR + MCECR)
    future_bank = {
        "contract": "dv-bankv2.future-cross-doc-bank/v1",
        "status": "DEFERRED_UNTIL_CLOCK_0_WM01_COMPLETE",
        "sources": [s for s in roster["auxiliary_and_screened_sources"] if "FUTURE_CROSS_DOC_BANK" in s.get("target_lanes", [])],
        "target_consumers": ["GENESIS", "Memory Ascent"],
    }
    (VIEW_ROOT / "future_cross_doc_bank.json").write_text(json.dumps(future_bank, indent=2) + "\n", encoding="utf-8")

    summary = {
        "contract": "dv-bankv2.lane-materialization-summary/v1",
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "elapsed_sec": round(time.perf_counter() - t0, 3),
        "lanes": lane_summaries,
    }
    (BANK_D_ROOT / "receipts" / "LANE-MATERIALIZATION-SUMMARY.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    (WS_ROOT / "receipts" / "LANE-MATERIALIZATION-SUMMARY.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(f"Stage 03 DONE in {time.perf_counter() - t0:.2f}s")
    print(json.dumps(lane_summaries, indent=2))


if __name__ == "__main__":
    main()
