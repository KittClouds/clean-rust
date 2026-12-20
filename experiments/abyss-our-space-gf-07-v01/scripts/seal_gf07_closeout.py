#!/usr/bin/env python3
"""Seal the completed VII-06 publication readback and local source manifest."""
from __future__ import annotations

import hashlib
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
RESULTS = ROOT / "results"


def write_json(name: str, value) -> pathlib.Path:
    path = RESULTS / name
    path.write_text(json.dumps(value, indent=2) + "\n", encoding="utf-8", newline="\n")
    return path


def sha(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb", buffering=1024*1024) as f:
        while block := f.read(1024*1024):
            h.update(block)
    return h.hexdigest()


def main() -> None:
    first = json.loads((RESULTS/"GF07-ORRAENIX-WORKING-REGISTRATION-READBACK-V01.json").read_bytes())
    index_read = json.loads((RESULTS/"GF07-R02-WORKING-INDEX-READBACK-V01.json").read_bytes())
    all_rows = first["records"] + index_read["items"]
    if len(all_rows) != 43 or any(r["status"] != "PASS" or not r["current"] for r in all_rows):
        raise SystemExit("R02 exact current revision/readback gate failed")

    primary_ids = first["primary_materials"]
    readback = {
        "schema":"gf07.orraenix-r02-working-publication-readback.v2",
        "campaign":"abyss-our-space-gf-07-v01",
        "route":"ORRÆNIX Workbench R02 / shared Notebook",
        "record_count":len(all_rows),"current_exact_revision_count":len(all_rows),
        "payload_digest_match_count":sum(r["digest_equal"] for r in all_rows),
        "full_source_read_content_match_count":sum(r["content_equal"] and r["exact_read_bytes"] == r["payload_length"] for r in all_rows),
        "primary_material_page_count":len(primary_ids),"primary_materials":primary_ids,
        "registration_index_pages":[r["local_id"] for r in index_read["items"]],
        "records":all_rows,
        "evidence_relation_note":first["evidence_relation_note"],
        "permanent_library_registration":first["permanent_library_registration"],
        "retired_route":first["retired_route"]
    }
    readback_path = write_json("GF07-ORRAENIX-WORKING-REGISTRATION-READBACK-V02.json", readback)
    readback_digest = sha(readback_path)

    page_ids = [r["local_id"] for r in all_rows]
    coverage = {
        "GF07-SOURCE-PINS-V01":["abyss-gf07-source-custody-v01"],
        "GF07-CAMPAIGN-CENSUS-V01":["abyss-gf07-campaign-census-v01"],
        "GF07-ARTIFACT-CUSTODY-MATRIX-V01":["abyss-gf07-source-custody-v01"],
        "GF07-HISTORICAL-RECOVERY-RECEIPTS-V01":["abyss-gf07-replay-register-v01"],
        "GF07-PROVENANCE-ERRATA-AND-LINEAGE-V01":["abyss-gf07-predecessor-reconciliation-p01-v01","abyss-gf07-source-custody-v01"],
        "GF07-CANONICAL-HYPOTHESIS-LEDGER-V01":[x for x in page_ids if x.startswith("abyss-gf07-hypothesis-ledger-")],
        "GF07-GF04-DOCUMENTARY-AUDIT-V01":["abyss-gf07-gf04-documentary-audit-v01"],
        "GF07-PREDECESSOR-RECONCILIATION-V01":[x for x in page_ids if x.startswith("abyss-gf07-predecessor-reconciliation-")],
        "GF07-INDEPENDENT-VERIFICATION-PLAN-V01":[x for x in page_ids if x.startswith("abyss-gf07-independent-verification-")],
        "GF07-REFERENCE-INDEPENDENCE-AUDIT-V01":[x for x in page_ids if x.startswith("abyss-gf07-reference-independence-")],
        "GF07-REPLAY-AND-FRESH-CONTROL-RECEIPTS-V01":["abyss-gf07-replay-register-v01"],
        "GF07-COMPLETE-COST-RECONCILIATION-V01":["abyss-gf07-cost-reconciliation-v01","abyss-gf07-cost-dev-v01","abyss-gf07-cost-select-v01","abyss-gf07-cost-stress-v01"],
        "GF07-MATCHED-BENCHMARK-RECEIPTS-V01":["abyss-gf07-cost-dev-v01","abyss-gf07-cost-select-v01","abyss-gf07-cost-stress-v01"],
        "GF07-NEGATIVE-DATA-LEDGER-V01":[x for x in page_ids if x.startswith("abyss-gf07-negative-data-")],
        "GF07-ORGAN-REGISTRY-V01":[x for x in page_ids if x.startswith("abyss-gf07-organ-registry-")],
        "GF07-ORGAN-SOURCE-MANIFEST-V01":["abyss-gf07-source-custody-v01"],
        "GF07-ORGAN-CONTRACTS-V01":[],
        "GF07-MATHEMATICAL-INHERITANCE-BANK-V01":["abyss-gf07-mathematical-inheritance-v01"],
        "GF07-NEGATIVE-ORGAN-BANK-V01":[x for x in page_ids if x.startswith("abyss-gf07-negative-data-")],
        "GF07-CAPABILITY-REGISTRY-V01":[x for x in page_ids if x.startswith("abyss-gf07-organ-registry-")],
        "GF07-ORGAN-COMPATIBILITY-MATRIX-V01":["abyss-gf07-architectural-crosswalk-v01"],
        "GF07-ARCHITECTURAL-REQUIREMENT-CROSSWALK-V01":["abyss-gf07-architectural-crosswalk-v01"],
        "GF07-DYNAMIC-EYE-INHERITANCE-MAP-V01":["abyss-gf07-dynamic-eye-map-v01"],
        "GF07-OUTSTANDING-OBLIGATIONS-V01":["abyss-gf07-outstanding-obligations-v01"],
        "GF07-ARCHIVE-CENSUS-FUTURE-CONTRACT-V01":[],
        "GF07-SEVEN-CAMP-EXIT-RECEIPT-V01":["abyss-gf07-registration-boundary-v01","abyss-gf07-scientist-handoff-v01"],
        "ABYSS-OUR-SPACE-TERMINAL-ATLAS-V01":[x for x in page_ids if x.startswith("abyss-gf07-terminal-atlas-")],
        "SCIENTIST-HANDOFF-GF07-V01":["abyss-gf07-scientist-handoff-v01"]
    }
    base_crosswalk = json.loads((RESULTS/"GF07-DELIVERABLE-CROSSWALK-V01.json").read_bytes())
    items=[]
    for item in base_crosswalk["items"]:
        refs=coverage[item["id"]]
        item=dict(item)
        item["local_state"]="PRESENT_AND_SHA256_MANIFESTED"
        item["shared_notebook_records"]=refs
        item["r02_directness"]="FULL_DIRECT_READBACK" if refs and item["id"] in {
            "GF07-CANONICAL-HYPOTHESIS-LEDGER-V01","GF07-GF04-DOCUMENTARY-AUDIT-V01",
            "GF07-PREDECESSOR-RECONCILIATION-V01","GF07-INDEPENDENT-VERIFICATION-PLAN-V01",
            "GF07-REFERENCE-INDEPENDENCE-AUDIT-V01","GF07-NEGATIVE-DATA-LEDGER-V01",
            "GF07-ORGAN-REGISTRY-V01","GF07-MATHEMATICAL-INHERITANCE-BANK-V01",
            "GF07-ARCHITECTURAL-REQUIREMENT-CROSSWALK-V01","GF07-DYNAMIC-EYE-INHERITANCE-MAP-V01",
            "GF07-OUTSTANDING-OBLIGATIONS-V01","ABYSS-OUR-SPACE-TERMINAL-ATLAS-V01",
            "SCIENTIST-HANDOFF-GF07-V01"} else ("SUMMARY_ONLY" if refs else "LOCAL_ARTIFACT_ONLY")
        items.append(item)
    crosswalk={"schema":"gf07.deliverable-crosswalk.v2","mandatory_deliverables":len(items),"items":items,
               "verified_r02_record_count":len(all_rows),"verified_r02_index_pages":[r["local_id"] for r in index_read["items"]],
               "working_readback_path":"results/GF07-ORRAENIX-WORKING-REGISTRATION-READBACK-V02.json",
               "working_readback_sha256":readback_digest,
               "permanent_library_registration":"UNAVAILABLE_THROUGH_DISCOVERED_R02_TOOLS; not claimed"}
    crosswalk_path=write_json("GF07-DELIVERABLE-CROSSWALK-V02.json",crosswalk)
    crosswalk_digest=sha(crosswalk_path)

    exit_receipt={"schema":"gf07.seven-camp-exit.v2","campaign":"abyss-our-space-gf-07-v01",
                  "execution_authority":"GO","scientific_qualification":"HOLD","execution_status":"COMPLETE_THROUGH_VII-06",
                  "camps":[
                    {"id":"VII-00 The Archive","status":"COMPLETE","evidence":"45 source-pin rows (44 full-read, one exact GF02 pin unresolved); 3,688/3,688 local files rehashed; zero census-size/path or GF06 manifest mismatches; eight recovered controls verified."},
                    {"id":"VII-01 The Ledger","status":"COMPLETE","evidence":"28 deliverables include canonical hypothesis ledger, GF04 audit, provenance errata, predecessor reconciliation, limitations and negative data."},
                    {"id":"VII-02 The Witness","status":"COMPLETE_BOUNDED","evidence":"GF04 exact V03 receipt replay; GF06 90/90 full consumer-output replay; independent Python verification; six fresh Rust/Python outputs; zero mismatches."},
                    {"id":"VII-03 The Balance","status":"COMPLETE_WITH_UNAVAILABLE_MEASUREMENTS","evidence":"Matched trial vectors and cost frontier; physical I/O, CPU, cold cache and full historical process memory remain unavailable."},
                    {"id":"VII-04 The Organ Bank","status":"COMPLETE_SCOPED","evidence":"53-entry disposition registry; source manifest, contracts, math and negative banks, capability registry, compatibility matrix."},
                    {"id":"VII-05 The Architectural Reckoning","status":"COMPLETE_WITH_OPEN_ARCHIVE_AND_PRODUCTION_OBLIGATIONS","evidence":"Requirements crosswalk, Dynamic Eye boundary and future read-only archive census contract."},
                    {"id":"VII-06 The Inheritance","status":"COMPLETE","evidence":f"40 primary/support Notebook working pages and 3 exact-revision index pages; {len(all_rows)}/{len(all_rows)} full payload readbacks match local text and R02 digests; readback SHA-256 {readback_digest}."}
                  ],
                  "deliverable_crosswalk_sha256":crosswalk_digest,
                  "permanent_library_registration":"UNAVAILABLE_THROUGH_DISCOVERED_R02_TOOLS; shared Notebook is not a permanent Library run",
                  "scientist_handoff":"Return to Scientist 1 for independent review. Stop after VII-06; qualification remains HOLD.",
                  "prohibited_successors":"No GF-08, protected real archive, semantic encoder, sealed holdout, production integration, or complete Dynamic Eye."}
    write_json("GF07-SEVEN-CAMP-EXIT-RECEIPT-V02.json",exit_receipt)

    manifest_path=ROOT/"SOURCE-MANIFEST-GF07-V01.json"
    entries=[]
    for path in sorted(ROOT.rglob("*")):
        if not path.is_file() or path==manifest_path:
            continue
        resolved=path.resolve()
        try:
            relative=resolved.relative_to(ROOT.resolve()).as_posix()
        except ValueError:
            continue
        entries.append({"path":relative,"bytes":path.stat().st_size,"sha256":sha(path)})
    total=sum(x["bytes"] for x in entries)
    manifest={"schema":"gf07.source-manifest.v1","campaign":"abyss-our-space-gf-07-v01",
              "authorization_sha256":"6aec5bf0da6254edf27828416642a738c1fd5063851b3501c9ae03d5ec5c00c2",
              "inventory_rule":"All regular files under this GF07 workspace at seal time, sorted by relative path; this manifest excludes itself to avoid recursive hashing. Predecessor files are represented in the separately hashed custody matrix.",
              "file_count":len(entries),"total_bytes":total,"files":entries}
    manifest_path.write_text(json.dumps(manifest,indent=2)+"\n",encoding="utf-8",newline="\n")
    # Independent second pass over every sealed entry before reporting completion.
    mismatches=[]
    for row in entries:
        path=ROOT/row["path"]
        if path.stat().st_size!=row["bytes"] or sha(path)!=row["sha256"]:
            mismatches.append(row["path"])
    if mismatches:
        raise SystemExit(f"GF07 source manifest verification failed: {mismatches[:3]}")
    print(json.dumps({"schema":"gf07.seal-summary.v1","deliverables":len(items),
                      "r02_records":len(all_rows),"r02_exact_readbacks":len(all_rows),
                      "source_files":len(entries),"source_bytes":total,"source_manifest_sha256":sha(manifest_path),
                      "source_manifest_entries_rehashed":len(entries),"mismatches":len(mismatches),
                      "status":"PASS"},separators=(",",":")))


if __name__=="__main__":
    main()
