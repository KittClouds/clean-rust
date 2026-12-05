"""Evaluate opened source menus without changing the frozen lexical proposer."""
import argparse
from collections import Counter
import json
import math
from pathlib import Path
from statistics import median
import time
import tracemalloc

import incumbent_propose as incumbent
from evidence_menu import REGION_LIMIT, TOKEN_LIMIT, lexical_adapter, read_sources, select, tokens


def write(path, value):
    with path.open("x",encoding="utf8",newline="\n") as f:
        json.dump(value,f,indent=2,ensure_ascii=False)
        f.write("\n")


def refs(case,row):
    ref = row["evidence"]
    return next(side for side in ("before","after") if all(
        case[side][key]==ref[prop] for key,prop in [
            ("source_id","source_id"),("version_id","version_id"),("sha256","source_sha256")]))


def verify_spans(case, raw, rows):
    counts=Counter()
    for item in rows:
        for span in [item["evidence"],*item.get("context",[])]:
            side=refs(case,{"evidence":span})
            a,b=span["byte_start"],span["byte_end"]
            assert 0<=a<b<=len(raw[side])
            chunk=raw[side][a:b]
            assert incumbent.digest(chunk)==span["span_sha256"]
            chunk.decode("utf8",errors="strict")
            counts[side]+=1
    return counts.total()


def footprint(case,rows,with_context=True):
    result={side:[] for side in ("before","after")}
    for r in rows:
        for span in [r["evidence"],*r.get("context",[])] if with_context else [r["evidence"]]:
            side=refs(case,{"evidence":span})
            result[side].append((span["byte_start"],span["byte_end"]))
    return result


def covers(raw,ranges,start,end):
    cursor=start
    for a,b in sorted(ranges):
        if b<=cursor:
            continue
        if a>=end:
            break
        if a>cursor and raw[cursor:a].strip():
            return False
        cursor=max(cursor,b)
        if cursor>=end:
            return True
    return not raw[cursor:end].strip()


def overlaps(ranges,a,b):
    return any(start < b and a < end for start,end in ranges)


def unique_bytes(ranges):
    total=end=0
    for a,b in sorted(ranges):
        if end < b:
            total+=b-max(end,a)
            end=b
    return total


def conflict_pairs(case, raw):
    by_id={r["id"]:r for r in case["references"]}
    if case["id"]=="cache-failover-control":
        return [[by_id["platform-enable"],by_id["reliability-disable"]]]
    if case["id"]=="desktop-build-targets":
        row=by_id["e3"]
        before=raw["before"]
        a,b=row["start"],row["end"]
        subset=before[a:b]
        fragments=[b"Use \x60CARGO_TARGET_DIR\x60 on \x60G:\x60",
                   b"$env:CARGO_TARGET_DIR='D:"]
        pair=[]
        for fragment in fragments:
            loc=subset.index(fragment)+a
            end=before.index(b"\n",loc)
            pair.append({"side":"before","start":loc,"end":end})
        return [pair]
    return []


def collect(case,raw,rows,selection,judged):
    reference_rows=case["references"]
    all_spans=footprint(case,rows)
    proposal_rows=[{"evidence":p["proposal"]["evidence"][0]} for p in selection]
    proposed=footprint(case,proposal_rows)
    scores=[]
    for ref in reference_rows:
        side,a,b=ref["side"],ref["start"],ref["end"]
        assert 0<=a<b<=len(raw[side]) and incumbent.digest(raw[side][a:b])==ref["sha256"]
        raw[side][a:b].decode("utf8")
        scores.append({"id":ref["id"],"adverse":ref["adverse"],
                       "menu_exact":covers(raw[side],all_spans[side],a,b),
                       "proposer_exact":covers(raw[side],proposed[side],a,b)})
    pairs=conflict_pairs(case,raw)
    conflict_exact=sum(all(covers(raw[r["side"]],all_spans[r["side"]],r["start"],r["end"]) for r in p) for p in pairs)
    conflict_proposed=sum(all(covers(raw[r["side"]],proposed[r["side"]],r["start"],r["end"]) for r in p) for p in pairs)
    region_rows=[]
    for row in rows:
        e=row["evidence"]
        side=refs(case,row)
        a,b=e["byte_start"],e["byte_end"]
        spans=footprint(case,[row])[side]
        touched=[r["id"] for r in reference_rows if r["side"]==side and overlaps(spans,r["start"],r["end"])]
        key=(case["id"],side,a,b)
        annotation=judged.get(key)
        if annotation:
            assert annotation["span_sha256"]==e["span_sha256"]
            if annotation["judgment"]=="irrelevant":
                assert not touched,"a reference-overlapping region cannot be a confirmed false admission"
        region_rows.append({"side":side,"start":a,"end":b,"span_sha256":e["span_sha256"],
                            "reference_overlap":touched,"review":annotation["judgment"] if annotation else None,
                            "heading":row["heading"],"text":row["text"],
                            "cost":row.get("cost",tokens(row["text"])+tokens(row["heading"]))})
    return {"references":scores,"regions":region_rows,
            "counts":{"excerpts":len(scores),"menu_exact":sum(e["menu_exact"] for e in scores),
                      "adverse":sum(e["adverse"] for e in scores),
                      "adverse_exact":sum(e["adverse"] and e["menu_exact"] for e in scores),
                      "proposer_exact":sum(e["proposer_exact"] for e in scores),
                      "proposer_adverse_exact":sum(e["adverse"] and e["proposer_exact"] for e in scores),
                      "conflict_pairs":len(pairs),"conflict_exact":conflict_exact,"conflict_proposed":conflict_proposed,
                      "verified_spans":verify_spans(case,raw,rows),
                      "regions":len(rows),"regions_without_reference_overlap":sum(not r["reference_overlap"] for r in region_rows),
                      "regions_reviewed":sum(r["review"] is not None for r in region_rows),
                      "confirmed_false_regions":sum(r["review"]=="irrelevant" for r in region_rows),
                      "charged_tokens":sum(r["cost"] for r in region_rows),
                      "documents_with_regions":sum(bool(all_spans[s]) for s in raw),
                      "document_bytes":sum(len(raw[s]) for s in raw),
                      "covered_document_bytes":sum(unique_bytes(all_spans[s]) for s in raw)}}


def matched_incumbent(case,root):
    original,omitted=incumbent.menu(case,root)
    selected=[]
    spent=0
    for row in original[:REGION_LIMIT]:
        cost=tokens(row["text"])+tokens(row["heading"])
        if spent+cost <= TOKEN_LIMIT:
            selected.append(row)
            spent+=cost
    return selected,{"original_regions":len(original),"original_charge":sum(
        tokens(r["text"])+tokens(r["heading"]) for r in original),"matched_charge":spent,
        "original_menu_sha256":incumbent.digest(json.dumps(original,sort_keys=True).encode()),
        "omitted_original_segments":len(omitted)}


def one_case(case,root,variant,inc_json,judged,repeats):
    raw=read_sources(case,root)
    if variant=="wtns004":
        compute=lambda:matched_incumbent(case,root)
    elif variant=="context_equal_budget":
        _,receipt=matched_incumbent(case,root)
        assert receipt["original_menu_sha256"]==inc_json["common_menu_sha256"],case["id"]
        limit=max(1,receipt["matched_charge"])
        # The original region count remains a ceiling for this smaller budget.
        compute=lambda:select(case,read_sources(case,root),"context",limit)
    else:
        compute=lambda:select(case,read_sources(case,root),variant)
    result,trace=compute()
    if variant=="wtns004":
        assert trace["original_menu_sha256"]==inc_json["common_menu_sha256"],case["id"]
    adapted=[lexical_adapter(r) for r in result]
    proposals=incumbent.propose(case,adapted)
    # Matched-menu interpretation control. The unchanged API receives a
    # distinct copy of the exact same admitted regions and metadata.
    same_menu=json.loads(json.dumps(adapted,ensure_ascii=False))
    assert incumbent.propose(case,same_menu)==proposals
    analysis=collect(case,raw,result,proposals,judged)
    elapsed=[]
    for _ in range(repeats):
        start=time.perf_counter_ns()
        again,_=compute()
        elapsed.append((time.perf_counter_ns()-start)/1e6)
        assert again==result
    tracemalloc.start()
    compute()
    _,peak=tracemalloc.get_traced_memory()
    tracemalloc.stop()
    return {**analysis,"budget_trace":trace,"latency_ms":elapsed,"peak_traced_bytes":peak,
            "same_menu_proposer_replay_equal":True,"proposals":proposals}


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("output",type=Path)
    p.add_argument("--opened5",type=Path,default=Path("D:/wtns004/opened-input/packet.json"))
    p.add_argument("--opened4",type=Path,default=Path("D:/wtns004/fresh/packet.json"),
                   help="already opened WTNS-004 comparison packet")
    p.add_argument("--audit",type=Path)
    p.add_argument("--repeats",type=int,default=3)
    args=p.parse_args()
    if args.repeats<1:
        p.error("repeats must be positive")
    judged={}
    if args.audit:
        for row in json.loads(args.audit.read_bytes())["annotations"]:
            judged[(row["case"],row["side"],row["start"],row["end"])]=row
    summary={}
    all_rows={}
    for group,path,receipt_path in [
        ("opened_wtns003",args.opened5,Path("D:/wtns004/opened-v02-lexical/receipt.json")),
        ("opened_wtns004",args.opened4,Path("D:/wtns004/fresh-lexical/receipt.json")),
    ]:
        data=path.read_bytes()
        receipt=json.loads(receipt_path.read_bytes())
        assert receipt["source_packet_sha256"]==incumbent.digest(data)
        cases=json.loads(data)["cases"]
        summary[group]={}
        all_rows[group]={}
        for variant in ("wtns004","relevance","context","context_equal_budget"):
            rows={c["id"]:one_case(c,path.parent.resolve(),variant,receipt["cases"][c["id"]],judged,args.repeats) for c in cases}
            counts=Counter()
            for row in rows.values():
                counts.update(row["counts"])
            times=sorted(t for row in rows.values() for t in row["latency_ms"])
            summary[group][variant]={**counts,"median_ms":median(times),"p95_ms":times[math.ceil(0.95*len(times))-1],
                                     "peak_traced_bytes":max(r["peak_traced_bytes"] for r in rows.values())}
            all_rows[group][variant]=rows
    write(args.output,{"schema":"wtns005.opened-menu-comparison.v1",
                       "tokenization":r"\w+|[^\w\s]","max_regions":REGION_LIMIT,"max_tokens":TOKEN_LIMIT,
                       "summary":summary,"cases":all_rows})
    print(json.dumps(summary,indent=2))


if __name__=="__main__":
    main()
