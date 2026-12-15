#!/usr/bin/env python3
"""Prepare bounded, directly readable ORRÆNIX R02 Notebook publications."""
from __future__ import annotations

import hashlib
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
REPORTS = ROOT / "reports"
RESULTS = ROOT / "results"
OUTPUT = RESULTS / "GF07-ORRAENIX-PUBLICATION-PACKAGE-V01.json"
MAX_BYTES = 3500


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def local_text(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


def ref(crosswalk: dict, ident: str) -> str:
    item = next(x for x in crosswalk["items"] if x["id"] == ident)
    return f"Local evidence: `{item['path']}` · SHA-256 `{item['sha256']}` ({item['bytes']} bytes)."


def make_page(local_id: str, title: str, text: str, source: str) -> dict:
    body = text.strip() + "\n\n" + source.strip() + "\n"
    raw = body.encode("utf-8")
    if len(raw) > MAX_BYTES:
        raise ValueError(f"{local_id} exceeds publication byte limit: {len(raw)}")
    return {"local_id":local_id,"title":title,"text":body,"bytes":len(raw),"sha256":digest(raw)}


def split_markdown(text: str, max_chars: int = 3000) -> list[str]:
    blocks = []
    current = []
    for line in text.splitlines():
        if line.startswith("## ") and current and len("\n".join(current)) > max_chars // 2:
            blocks.append("\n".join(current))
            current = []
        current.append(line)
    if current:
        blocks.append("\n".join(current))
    grouped = []
    current = ""
    for block in blocks:
        candidate = (current + "\n\n" + block).strip()
        if current and len(candidate.encode("utf-8")) > max_chars:
            grouped.append(current)
            current = block
        else:
            current = candidate
    if current:
        grouped.append(current)
    # Split only at paragraph boundaries if any section is still large.
    final = []
    for item in grouped:
        if len(item.encode("utf-8")) <= max_chars:
            final.append(item)
            continue
        paragraphs = item.split("\n\n")
        part = ""
        for para in paragraphs:
            candidate = (part + "\n\n" + para).strip()
            if part and len(candidate.encode("utf-8")) > max_chars:
                final.append(part)
                part = para
            else:
                part = candidate
        if part:
            final.append(part)
    return final


def main() -> None:
    crosswalk = json.loads((RESULTS / "GF07-DELIVERABLE-CROSSWALK-V01.json").read_bytes())
    pages = []
    atlas_text = local_text("reports/ABYSS-OUR-SPACE-TERMINAL-ATLAS-V01.md")
    for i, chunk in enumerate(split_markdown(atlas_text, max_chars=2700), 1):
        pages.append(make_page(f"abyss-gf07-terminal-atlas-p{i:02}-v01",
                               f"ABYSS · OUR SPACE · GF-07 terminal atlas · part {i}",chunk,
                               ref(crosswalk,"ABYSS-OUR-SPACE-TERMINAL-ATLAS-V01")))
    pages.append(make_page("abyss-gf07-scientist-handoff-v01", "ABYSS · GF-07 scientist handoff",
                           local_text("reports/SCIENTIST-HANDOFF-GF07-V01.md"),
                           ref(crosswalk,"SCIENTIST-HANDOFF-GF07-V01")))

    hypothesis = local_text("reports/GF07-CANONICAL-HYPOTHESIS-LEDGER-V01.md")
    for i, chunk in enumerate(split_markdown(hypothesis, max_chars=2800), 1):
        pages.append(make_page(f"abyss-gf07-hypothesis-ledger-p{i:02}-v01",
                               f"GF-07 canonical hypothesis ledger · part {i}",chunk,
                               ref(crosswalk,"GF07-CANONICAL-HYPOTHESIS-LEDGER-V01")))

    pages.append(make_page("abyss-gf07-gf04-documentary-audit-v01", "GF-04 V03 documentary reconciliation",
                           local_text("reports/GF07-GF04-DOCUMENTARY-AUDIT-V01.md"),
                           ref(crosswalk,"GF07-GF04-DOCUMENTARY-AUDIT-V01")))
    predecessor = local_text("reports/GF07-PREDECESSOR-RECONCILIATION-V01.md")
    for i, chunk in enumerate(split_markdown(predecessor, max_chars=2700), 1):
        pages.append(make_page(f"abyss-gf07-predecessor-reconciliation-p{i:02}-v01",
                               f"GF-00 through GF-06 predecessor reconciliation · part {i}",chunk,
                               ref(crosswalk,"GF07-PREDECESSOR-RECONCILIATION-V01")))

    organ_registry = json.loads((RESULTS / "GF07-ORGAN-REGISTRY-V01.json").read_bytes())
    organs = organ_registry["organs"]
    for start in range(0,len(organs),6):
        group = organs[start:start+6]
        part = start//6+1
        lines = [f"# GF-07 computational organ registry · part {part}","", "Qualification remains HOLD. Capability is descriptive, not authority.",""]
        for o in group:
            lines.extend([f"## {o['id']} · {o['disposition']}",
                          f"State: {o['state']}. Family: {o['family']}.",
                          f"Supports: {o['supports']}",f"Evidence: {o['evidence']}",f"Boundary: {o['limits']}",""])
        pages.append(make_page(f"abyss-gf07-organ-registry-p{part:02}-v01",
                               f"GF-07 computational organ registry · part {part}","\n".join(lines),
                               ref(crosswalk,"GF07-ORGAN-REGISTRY-V01")))

    verifier_plan = local_text("reports/GF07-INDEPENDENT-VERIFICATION-PLAN-V01.md")
    for i, chunk in enumerate(split_markdown(verifier_plan, max_chars=2700), 1):
        pages.append(make_page(f"abyss-gf07-independent-verification-p{i:02}-v01",
                               f"GF-07 independent verification summary · part {i}",chunk,
                               ref(crosswalk,"GF07-INDEPENDENT-VERIFICATION-PLAN-V01")))
    independence = local_text("reports/GF07-REFERENCE-INDEPENDENCE-AUDIT-V01.md")
    for i, chunk in enumerate(split_markdown(independence, max_chars=2700), 1):
        pages.append(make_page(f"abyss-gf07-reference-independence-p{i:02}-v01",
                               f"GF-07 verifier-independence boundary · part {i}",chunk,
                               ref(crosswalk,"GF07-REFERENCE-INDEPENDENCE-AUDIT-V01")))

    cost = json.loads((RESULTS / "GF07-COMPLETE-COST-RECONCILIATION-V01.json").read_bytes())
    overview = ["# GF-07 complete cost reconciliation", "",
                "Fresh and historical evidence are separate; timing is observational and scope-bound.", "",
                f"{cost['economic_conclusion']}", "",
                f"Historical comparison: {cost['historical_comparison']}", "",
                "Measured categories include construction, acquisition, verified bytes, arithmetic counts, output/evidence bytes, retained payloads and modeled peak. Physical I/O, CPU time, OS cold cache, full historical process memory and complete archive lifecycle costs are unavailable.", "",
                f"Resource observations: `{json.dumps(cost['build_and_resource'],separators=(',',':'))}`"]
    pages.append(make_page("abyss-gf07-cost-reconciliation-v01", "GF-07 complete economic reconciliation",
                           "\n".join(overview),ref(crosswalk,"GF07-COMPLETE-COST-RECONCILIATION-V01")))
    for role, strategies in cost["native_roles"].items():
        lines=[f"# GF-06 matched cost replay · {role}","",
               "Five same-process repeats; stage sums are not process wall time, CPU time or physical I/O.","",
               "| Strategy | Median stage sum ns | p90 ns | Logical reads | Source bytes | Products | Modeled peak bytes |",
               "|---|---:|---:|---:|---:|---:|---:|"]
        for name,row in strategies.items():
            label=name.replace("single-acquisition-","shared-")
            timing=row["stage_sum_ns_median_p90"]
            lines.append(f"| {label} | {timing['median']} | {timing['p90_nearest_rank']} | {row['logical_acquisitions_median']} | {row['logical_source_bytes_median']} | {row['coordinate_products_median']} | {row['modeled_peak_bytes_run_max']} |")
        lines.extend(["",f"Fresh control: {cost['fresh_small_control']}","",ref(crosswalk,"GF07-MATCHED-BENCHMARK-RECEIPTS-V01")])
        pages.append(make_page(f"abyss-gf07-cost-{role.lower()}-v01",f"GF-07 matched cost replay · {role}","\n".join(lines),""))

    pages.append(make_page("abyss-gf07-architectural-crosswalk-v01", "ABYSS architecture requirements crosswalk",
                           local_text("reports/GF07-ARCHITECTURAL-REQUIREMENT-CROSSWALK-V01.md"),
                           ref(crosswalk,"GF07-ARCHITECTURAL-REQUIREMENT-CROSSWALK-V01")))
    pages.append(make_page("abyss-gf07-outstanding-obligations-v01", "GF-07 outstanding obligations",
                           local_text("reports/GF07-OUTSTANDING-OBLIGATIONS-V01.md"),
                           ref(crosswalk,"GF07-OUTSTANDING-OBLIGATIONS-V01")))
    negative = local_text("reports/GF07-NEGATIVE-DATA-LEDGER-V01.md")
    for i, chunk in enumerate(split_markdown(negative, max_chars=2700), 1):
        pages.append(make_page(f"abyss-gf07-negative-data-p{i:02}-v01",
                               f"GF-07 negative-data ledger · part {i}",chunk,
                               ref(crosswalk,"GF07-NEGATIVE-DATA-LEDGER-V01")))
    pages.append(make_page("abyss-gf07-mathematical-inheritance-v01", "GF-07 mathematical inheritance bank",
                           local_text("reports/GF07-MATHEMATICAL-INHERITANCE-BANK-V01.md"),
                           ref(crosswalk,"GF07-MATHEMATICAL-INHERITANCE-BANK-V01")))
    pages.append(make_page("abyss-gf07-dynamic-eye-map-v01", "Dynamic Eye inheritance boundary",
                           local_text("reports/GF07-DYNAMIC-EYE-INHERITANCE-MAP-V01.md"),
                           ref(crosswalk,"GF07-DYNAMIC-EYE-INHERITANCE-MAP-V01")))

    pin_summary = (f"# GF-07 source custody\n\nPinned generation: `{json.dumps(__import__('json').loads((ROOT/'SOURCE-PINS-GF07-V01.json').read_bytes())['pinned_notebook_generation'],separators=(',',':'))}`\n\n"
                   f"Exact/current R02 records full-read: 44. The exact GF02 review owner pin was rejected by R02; its differing visible current revision is supplemental only. All 17 GF06 index records were individually full-read.\n\n"
                   f"{ref(crosswalk,'GF07-SOURCE-PINS-V01')}\n\n{ref(crosswalk,'GF07-ARTIFACT-CUSTODY-MATRIX-V01')}")
    pages.append(make_page("abyss-gf07-source-custody-v01", "GF-07 exact source pins and custody summary",pin_summary,""))
    pages.append(make_page("abyss-gf07-campaign-census-v01", "GF-07 bounded predecessor campaign census",
                           "# Accessible local campaign census\n\nSeven local workspaces (GF00/01 through GF06 including GF05R) comprise 3,688 files and 3,394,938,144 bytes. Every enumerated file was rehashed; no missing paths or census-size changes occurred. GF06's 1,172 frozen source-manifest files matched their SHA-256 entries. Other campaign files are locally hashed at audit time but do not all have prior per-file digests. This is not a real ORRÆNIX archive census.\n\n"+ref(crosswalk,"GF07-CAMPAIGN-CENSUS-V01"),""))
    pages.append(make_page("abyss-gf07-replay-register-v01", "GF-07 replay and fresh-control register",
                           "# GF-07 replay register\n\nGF04 V03 verifier receipt reproduced exactly; 151,424 compatible intersections; 135,274,496 interval checks; zero mismatches. GF06 release binary reproduced 90/90 full consumer outputs; independent verifier zero mismatches. Four recovered original mathematical controls reproduced canonical JSON 4/4. New seeded controls verified six Rust strategies against a separate Python oracle with zero mismatches. Harness/build failures and the expected GF06 cycle refusal are preserved as distinct attempts.\n\n"+ref(crosswalk,"GF07-REPLAY-AND-FRESH-CONTROL-RECEIPTS-V01"),""))
    pages.append(make_page("abyss-gf07-registration-boundary-v01", "GF-07 ORRÆNIX registration boundary",
                           "# ORRÆNIX R02 registration boundary\n\nPrimary materials are published as shared Notebook working records and exact current revisions are read back. This is a working scientific publication, not a permanent Library run. The current R02 capability search returned no permanent Library-run registration writer. Kammi V3 is retired and was not used. Local artifact hashes, shared Notebook publication, exact revision readback, independent execution and permanent Library registration are separate states.\n\nThe exact R02 records and content hashes are in the VII-06 readback receipt.",""))

    package={"schema":"gf07.orraenix-publication-package.v1","campaign":"abyss-our-space-gf-07-v01",
             "target":"ORRÆNIX Workbench R02 / shared Notebook working documents","max_page_bytes":MAX_BYTES,
             "permanent_library_registration":"not available through discovered R02 tools; not claimed",
             "pages":pages,"count":len(pages)}
    OUTPUT.write_text(json.dumps(package,indent=2)+"\n",encoding="utf-8",newline="\n")
    print(json.dumps({"pages":len(pages),"max_bytes":max(p["bytes"] for p in pages),
                      "min_bytes":min(p["bytes"] for p in pages),"ids":[p["local_id"] for p in pages]},separators=(",",":")))


if __name__ == "__main__":
    main()
