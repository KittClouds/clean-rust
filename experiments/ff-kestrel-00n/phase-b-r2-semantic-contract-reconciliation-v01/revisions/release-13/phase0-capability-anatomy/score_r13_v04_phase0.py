"""Blind developmental scorer for sealed R13 predictions; never used for fitting."""
from __future__ import annotations
import collections, hashlib, itertools, json, math
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]; PILOT=ROOT/"pilot"; DATA=PILOT/"dataset-r13-unique-train-full-dev"
LANES=["K0_PRIOR","K0_LEX","K1_RANDOM","K2_PRETRAINED","K3_LAYER_MIX"]
SEEDS=[101,202,303]

def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def rows(p): return [json.loads(x) for x in p.read_text(encoding="utf-8").splitlines() if x]
def prf(tp,fp,fn):
    p=tp/(tp+fp) if tp+fp else 0.0; r=tp/(tp+fn) if tp+fn else 0.0
    return {"precision":p,"recall":r,"f1":2*p*r/(p+r) if p+r else 0.0,"tp":tp,"fp":fp,"fn":fn}
def span_sig(s): return (s["start_byte"],s["end_byte"],s["text"])
def cluster_members(doc):
    out=collections.defaultdict(list)
    for m in doc.get("mentions",[]):
        if m.get("entity_cluster_id") is not None: out[m["entity_cluster_id"]].append(span_sig(m["span"]))
    return {k:tuple(sorted(v)) for k,v in out.items()}
def entity_sig(doc,cid): return ("cluster",cluster_members(doc).get(cid,("missing",cid)))
def participant_sig(doc,p):
    if p.get("resolution_status")=="resolved" and p.get("entity_cluster_id") is not None:
        return ("resolved",entity_sig(doc,p["entity_cluster_id"]))
    return ("unresolved",tuple(sorted(entity_sig(doc,c) for c in p.get("candidate_cluster_ids",[]))))
def participants_sig(doc,rec,ignore_roles=False):
    ps=[]
    for p in rec["participants"]:
        ident=participant_sig(doc,p)
        role=p["role"]
        if ignore_roles or (rec["directionality"] in ("symmetric","reciprocal") and role in ("participant","participant_a","participant_b")):
            ps.append(ident)
        else: ps.append((role,ident))
    return tuple(sorted(ps,key=repr))
def record_anchor(doc,rec):
    return (rec["record_kind"],rec["predicate"],participants_sig(doc,rec,True))
def record_base(doc,rec):
    return (rec["record_kind"],rec["predicate"],rec["directionality"],participants_sig(doc,rec))
def attribution_sig(doc,rec):
    a=rec["attribution"]
    ident=entity_sig(doc,a["attribution_entity_cluster_id"]) if a.get("attribution_entity_cluster_id") is not None else tuple(sorted(entity_sig(doc,c) for c in a.get("candidate_attribution_entity_cluster_ids",[])))
    return (a["source_kind"],a["attribution_entity_resolution"],ident)
def _evidence_variant_set(alt,normalize_period=False):
    spans=[]
    for s in alt:
        item=span_sig(s)
        if normalize_period and s["text"].endswith("."):
            item=(s["start_byte"],s["end_byte"]-1,s["text"][:-1])
        spans.append(item)
    return tuple(sorted(spans))
def evidence_alts(rec,normalize_period=False):
    return {_evidence_variant_set(alt,normalize_period) for alt in rec["evidence_alternatives"]}
def record_prefix(doc,rec):
    return record_base(doc,rec)+(rec["polarity"],rec["modality"],attribution_sig(doc,rec),rec["temporal_state"],rec["temporal_scope"])
def full_record_sig(doc,rec,evidence): return record_prefix(doc,rec)+(evidence,)
def gold_pred_record_match(gold,pred):
    """Maximum exact multiset matches while respecting every accepted gold evidence alternative."""
    remaining=list(enumerate(gold["semantic_records"])); tp=0; matched_pred=set(); matched_pairs=[]
    for pi,p in enumerate(pred["semantic_records"]):
        ps=full_record_sig(pred,p,_evidence_variant_set(p["evidence_alternatives"][0]))
        ps_norm=full_record_sig(pred,p,_evidence_variant_set(p["evidence_alternatives"][0],True))
        hit=None
        for gi,(gold_index,g) in enumerate(remaining):
            if any(full_record_sig(gold,g,alt) in (ps,ps_norm) for alt in evidence_alts(g,True)):
                hit=gi; break
        if hit is not None:
            gold_index,_=remaining.pop(hit); tp+=1; matched_pred.add(pi);matched_pairs.append((gold_index,pi))
    fp=len(pred["semantic_records"])-tp; fn=len(gold["semantic_records"])-tp
    return tp,fp,fn,matched_pred,matched_pairs
def _pair_anchor_records(gold,pred):
    gg=collections.defaultdict(list); pp=collections.defaultdict(list)
    for i,r in enumerate(gold["semantic_records"]): gg[record_anchor(gold,r)].append((i,r))
    for i,r in enumerate(pred["semantic_records"]): pp[record_anchor(pred,r)].append((i,r))
    pairs=[]
    for key in sorted(set(gg)&set(pp),key=repr):
        gs=gg[key]; ps=pp[key]; k=min(len(gs),len(ps))
        if not k: continue
        # Duplicate B7 claim instances are at most two; choose the minimum-error one-to-one alignment.
        if len(gs)<=6 and len(ps)<=6:
            best=None
            for gidx in itertools.combinations(range(len(gs)),k):
                for pidx in itertools.permutations(range(len(ps)),k):
                    cost=sum(_record_pair_cost(gold,gs[gi][1],pred,ps[pi][1]) for gi,pi in zip(gidx,pidx))
                    candidate=(cost,gidx,pidx)
                    if best is None or candidate<best: best=candidate
            _,gidx,pidx=best
            pairs.extend((gs[gi],ps[pi]) for gi,pi in zip(gidx,pidx))
        else:
            used=set()
            for gi,g in enumerate(gs[:k]):
                pi=min((x for x in range(len(ps)) if x not in used),key=lambda x:_record_pair_cost(gold,g[1],pred,ps[x][1]))
                used.add(pi); pairs.append((g,ps[pi]))
    return pairs
def _role_map(doc,rec): return {participant_sig(doc,p):p["role"] for p in rec["participants"]}
def _record_pair_cost(gdoc,g,pdoc,p):
    fields=[g["directionality"]==p["directionality"],g["polarity"]==p["polarity"],g["modality"]==p["modality"],
            attribution_sig(gdoc,g)==attribution_sig(pdoc,p),g["temporal_state"]==p["temporal_state"],g["temporal_scope"]==p["temporal_scope"],
            _role_map(gdoc,g)==_role_map(pdoc,p)]
    return sum(not x for x in fields)
def _counter_from(records,doc,field=None):
    c=collections.Counter()
    for rec in records:
        if field is not None and rec["directionality"]!=field: continue
        c[record_base(doc,rec)]+=1
    return c
def _counter_metrics(gold,pred,field=None):
    g=_counter_from(gold["semantic_records"],gold,field); p=_counter_from(pred["semantic_records"],pred,field)
    return prf(sum((g&p).values()),sum((p-g).values()),sum((g-p).values()))
def _boundary_valid(text,span):
    b=text.encode("utf-8"); a=span["start_byte"]; z=span["end_byte"]
    if not (0<=a<z<=len(b)): return False
    try: decoded=b[a:z].decode("utf-8")
    except UnicodeDecodeError: return False
    return decoded==span["text"]
def validate_prediction(text,pred):
    errors=[]; mids={m["mention_id"] for m in pred.get("mentions",[])}; cids={c["entity_cluster_id"] for c in pred.get("entity_clusters",[])}
    for m in pred.get("mentions",[]):
        if not _boundary_valid(text,m["span"]): errors.append("mention_span")
        if m.get("entity_cluster_id") is not None and m["entity_cluster_id"] not in cids: errors.append("mention_cluster_ref")
    for c in pred.get("entity_clusters",[]):
        if any(mid not in mids for mid in c["mention_ids"]): errors.append("cluster_mention_ref")
    for u in pred.get("unresolved_references",[]):
        if u["mention_id"] not in mids or any(c not in cids for c in u.get("candidate_cluster_ids",[])): errors.append("unresolved_ref")
    for r in pred.get("semantic_records",[]):
        if r.get("record_kind")=="event" and not r.get("event_id"): errors.append("event_id")
        if r.get("record_kind")!="event" and r.get("event_id") is not None: errors.append("non_event_id")
        for p in r.get("participants",[]):
            if p.get("resolution_status")=="resolved" and p.get("entity_cluster_id") not in cids: errors.append("participant_cluster_ref")
            if any(c not in cids for c in p.get("candidate_cluster_ids",[])): errors.append("participant_candidate_ref")
        a=r.get("attribution",{})
        if a.get("attribution_entity_cluster_id") is not None and a["attribution_entity_cluster_id"] not in cids: errors.append("attribution_ref")
        for alt in r.get("evidence_alternatives",[]):
            for sp in alt:
                if not _boundary_valid(text,sp): errors.append("evidence_span")
    return errors
def _b3(gold,pred,matched_spans):
    gmap=collections.defaultdict(set);pmap=collections.defaultdict(set)
    for s in matched_spans:
        g=gold["mentions_by_span"][s];p=pred["mentions_by_span"][s]
        if g.get("entity_cluster_id") is not None and p.get("entity_cluster_id") is not None:
            gmap[g["entity_cluster_id"]].add(s);pmap[p["entity_cluster_id"]].add(s)
    ps=[];rs=[]
    for s in set().union(*gmap.values()) if gmap else []:
        g=next(v for v in gmap.values() if s in v);p=next((v for v in pmap.values() if s in v),{s})
        overlap=len(g&p);ps.append(overlap/len(p));rs.append(overlap/len(g))
    p=sum(ps)/len(ps) if ps else 0.;r=sum(rs)/len(rs) if rs else 0.
    return {"precision":p,"recall":r,"f1":2*p*r/(p+r) if p+r else 0.,"mentions":len(ps)}
def _attribute_metrics(pairs,gdoc,pdoc):
    names=["directionality","polarity","modality","temporal_state","temporal_scope"]
    result={k:{"correct":0,"denominator":0,"accuracy":None} for k in names}
    result["attribution_kind"]={"correct":0,"denominator":0,"accuracy":None}
    result["attribution_entity"]={"correct":0,"denominator":0,"accuracy":None}
    result["role"]={"correct":0,"denominator":0,"accuracy":None}
    result["event_role"]={"correct":0,"denominator":0,"accuracy":None}
    for (gi,g),(pi,p) in pairs:
        for name in names:
            result[name]["denominator"]+=1; result[name]["correct"]+=int(g[name]==p[name])
        ga=g["attribution"];pa=p["attribution"]
        result["attribution_kind"]["denominator"]+=1;result["attribution_kind"]["correct"]+=int(ga["source_kind"]==pa["source_kind"])
        gident=(ga["attribution_entity_resolution"],_attribution_entity_identity(gdoc,ga))
        pident=(pa["attribution_entity_resolution"],_attribution_entity_identity(pdoc,pa))
        result["attribution_entity"]["denominator"]+=1;result["attribution_entity"]["correct"]+=int(gident==pident)
        gm=_role_map(gdoc,g);pm=_role_map(pdoc,p)
        for ident,role in gm.items():
            result["role"]["denominator"]+=1;result["role"]["correct"]+=int(pm.get(ident)==role)
            if g["record_kind"]=="event":
                result["event_role"]["denominator"]+=1;result["event_role"]["correct"]+=int(pm.get(ident)==role)
    for item in result.values(): item["accuracy"]=item["correct"]/item["denominator"] if item["denominator"] else None
    return result
def _attribution_entity_identity(doc,attr):
    cid=attr.get("attribution_entity_cluster_id")
    return entity_sig(doc,cid) if cid is not None else tuple(sorted(entity_sig(doc,c) for c in attr.get("candidate_attribution_entity_cluster_ids",[])))
def _unknown_counts(gold,pred,matched):
    gspan={(m["span"]["start_byte"],m["span"]["end_byte"]):m for m in gold["mentions"]}; pspan={(m["span"]["start_byte"],m["span"]["end_byte"]):m for m in pred["mentions"]}
    tp=fp=fn=0
    for s,m in pspan.items():
        is_un=m["identity_status"]=="unresolved"; gold_un=s in gspan and gspan[s]["identity_status"]=="unresolved"
        if is_un and gold_un:tp+=1
        elif is_un:fp+=1
    for s,m in gspan.items():
        if m["identity_status"]=="unresolved" and not (s in pspan and pspan[s]["identity_status"]=="unresolved"):fn+=1
    candidates=[]; exact=0
    gcluster=cluster_members(gold);pcluster=cluster_members(pred)
    def candidate_sig(doc,u,cluster_map): return tuple(sorted(cluster_map.get(c,("missing",c)) for c in u.get("candidate_cluster_ids",[])))
    for pm in pred.get("unresolved_references",[]):
        m=next((x for x in pred["mentions"] if x["mention_id"]==pm["mention_id"]),None)
        if not m:continue
        key=(m["span"]["start_byte"],m["span"]["end_byte"])
        gm=gspan.get(key)
        if gm is None or gm["identity_status"]!="unresolved":continue
        gu=next((u for u in gold["unresolved_references"] if u["mention_id"]==gm["mention_id"]),None)
        candidates.append(gu is not None)
        if gu and candidate_sig(gold,gu,gcluster)==candidate_sig(pred,pm,pcluster):exact+=1
    return {"unresolved_mention":prf(tp,fp,fn),"candidate_set_exact":{"correct":exact,"denominator":len(candidates),"accuracy":exact/len(candidates) if candidates else None}}
def _calibration(pred_rows):
    out={}
    for field in ("mention_confidence","record_confidence"):
        entries=[]
        for confidence,correct in pred_rows[field]:
            confidence=max(0.,min(1.,float(confidence)));entries.append((confidence,int(correct)))
        bins=[];ece=0.;n=len(entries)
        for bi in range(10):
            lo=bi/10;hi=(bi+1)/10
            group=[x for x in entries if lo<=x[0]<(hi if bi<9 else hi+1e-9)]
            if not group:continue
            conf=sum(x[0] for x in group)/len(group);acc=sum(x[1] for x in group)/len(group);ece+=len(group)/n*abs(conf-acc)
            bins.append({"lower":lo,"upper":hi,"count":len(group),"mean_confidence":conf,"accuracy":acc})
        out[field]={"count":n,"ece_10_equal_width":ece if n else None,"brier":sum((c-y)**2 for c,y in entries)/n if n else None,"bins":bins,
                    "selective":{"thresholds":{str(t):{"selected":sum(c>=t for c,y in entries),"coverage_of_predictions":sum(c>=t for c,y in entries)/n if n else 0.,
                    "accuracy":sum(y for c,y in entries if c>=t)/sum(c>=t for c,y in entries) if any(c>=t for c,y in entries) else None} for t in (0.5,0.75,0.9)}}}
    return out
def metric_doc(text,gold,pred):
    invalid=validate_prediction(text,pred)
    gtyped={(m["span"]["start_byte"],m["span"]["end_byte"],m["entity_type"]) for m in gold["mentions"]}
    ptyped={(m["span"]["start_byte"],m["span"]["end_byte"],m["entity_type"]) for m in pred["mentions"]}
    span=prf(len(gtyped&ptyped),len(ptyped-gtyped),len(gtyped-ptyped))
    gbound={(m["span"]["start_byte"],m["span"]["end_byte"]) for m in gold["mentions"]};pbound={(m["span"]["start_byte"],m["span"]["end_byte"]) for m in pred["mentions"]}
    matched=gbound&pbound;gm={ (m["span"]["start_byte"],m["span"]["end_byte"]):m for m in gold["mentions"]};pm={(m["span"]["start_byte"],m["span"]["end_byte"]):m for m in pred["mentions"]}
    kind=[(gm[s]["mention_kind"],pm[s]["mention_kind"]) for s in matched]
    kind_ok=sum(a==b for a,b in kind)
    coref_pairs=[];false_merge=0;pred_same=0
    resolved=[s for s in matched if gm[s]["entity_cluster_id"] is not None and pm[s]["entity_cluster_id"] is not None]
    tp=fp=fn=0
    for i,a in enumerate(resolved):
        for b in resolved[i+1:]:
            gs=gm[a]["entity_cluster_id"]==gm[b]["entity_cluster_id"];ps=pm[a]["entity_cluster_id"]==pm[b]["entity_cluster_id"]
            if ps:pred_same+=1
            if ps and not gs:false_merge+=1
            if gs and ps:tp+=1
            elif ps and not gs:fp+=1
            elif gs and not ps:fn+=1
    candidate_parts=_unknown_counts(gold,pred,matched)
    exact_tp,exact_fp,exact_fn,matched_pred,matched_record_pairs=gold_pred_record_match(gold,pred)
    record=prf(exact_tp,exact_fp,exact_fn)
    rel={d:_counter_metrics(gold,pred,d) for d in ("directed","symmetric","reciprocal")}
    pairs=_pair_anchor_records(gold,pred)
    attrs=_attribute_metrics(pairs,gold,pred)
    # Role reversal is counted only for matched directed, binary records.
    reversal_n=0;reversal_d=0
    for (gi,g),(pi,p) in pairs:
        if g["directionality"]!="directed" or len(g["participants"])!=2:continue
        reversal_d+=1; gr=_role_map(gold,g);pr=_role_map(pred,p)
        if len(gr)==2 and len(pr)==2 and all(pr.get(entity)==gr.get(other) for entity,other in zip(list(gr),list(gr)[::-1])):reversal_n+=1
    event_g=collections.Counter((r["predicate"],participants_sig(gold,r,True)) for r in gold["semantic_records"] if r["record_kind"]=="event")
    event_p=collections.Counter((r["predicate"],participants_sig(pred,r,True)) for r in pred["semantic_records"] if r["record_kind"]=="event")
    event=prf(sum((event_g&event_p).values()),sum((event_p-event_g).values()),sum((event_g-event_p).values()))
    def nested_set(doc):
        spans=[(m["span"]["start_byte"],m["span"]["end_byte"],m["entity_type"]) for m in doc["mentions"]]
        return {s for s in spans if any(o[0]<=s[0] and s[1]<=o[1] and o[:2]!=s[:2] for o in spans)}
    gn=nested_set(gold);pn=nested_set(pred);nested=prf(len(gn&pn),len(pn-gn),len(gn-pn))
    # Evidence exact alternative acceptance, conditional on same record anchor and fields.
    ev_correct=ev_d=0;unsupported=0
    gold_full=[]
    for r in gold["semantic_records"]:
        base=record_prefix(gold,r); gold_full.append((base,evidence_alts(r),evidence_alts(r,True)))
    for r in pred["semantic_records"]:
        base=record_prefix(pred,r); ev=_evidence_variant_set(r["evidence_alternatives"][0]) if r.get("evidence_alternatives") else ();evn=_evidence_variant_set(r["evidence_alternatives"][0],True) if r.get("evidence_alternatives") else ()
        options=[(raw,norm) for b,raw,norm in gold_full if b==base]; ev_d+=1
        raw_ok=any(ev in raw for raw,norm in options);normalized_ok=any(ev in raw or evn in raw or ev in norm or evn in norm for raw,norm in options)
        ev_correct+=int(raw_ok);unsupported+=int(not normalized_ok)
    evidence_gold_recalled=0;remaining_pred=list(pred["semantic_records"])
    for gr in gold["semantic_records"]:
        gp=record_prefix(gold,gr);graw=evidence_alts(gr);gnorm=evidence_alts(gr,True);hit=None
        for i,pr in enumerate(remaining_pred):
            if record_prefix(pred,pr)!=gp or not pr.get("evidence_alternatives"):continue
            praw=_evidence_variant_set(pr["evidence_alternatives"][0]);pnorm=_evidence_variant_set(pr["evidence_alternatives"][0],True)
            if praw in graw or pnorm in graw or praw in gnorm or pnorm in gnorm:hit=i;break
        if hit is not None:evidence_gold_recalled+=1;remaining_pred.pop(hit)
    pred_rows={"mention_confidence":[],"record_confidence":[]}
    for m in pred["mentions"]:
        key=(m["span"]["start_byte"],m["span"]["end_byte"],m["entity_type"])
        pred_rows["mention_confidence"].append((m.get("confidence",0.),key in gtyped))
    for pi,r in enumerate(pred["semantic_records"]):
        pred_rows["record_confidence"].append((r.get("confidence",0.),pi in matched_pred))
    # v04 correction: compare partitions (sets of member-span blocks), not raw identifier strings.
    cluster_exact=set(cluster_members(gold).values())==set(cluster_members(pred).values())
    unresolved_exact=candidate_parts["unresolved_mention"]["fp"]==0 and candidate_parts["unresolved_mention"]["fn"]==0 and candidate_parts["candidate_set_exact"]["accuracy"] in (1.,None)
    def full_mentions(doc):
        c=cluster_members(doc)
        return {(m["span"]["start_byte"],m["span"]["end_byte"],m["span"]["text"],m["entity_type"],m["mention_kind"],m["identity_status"],
                 entity_sig(doc,m["entity_cluster_id"]) if m["entity_cluster_id"] is not None else None) for m in doc["mentions"]}
    mention_exact=full_mentions(gold)==full_mentions(pred) and cluster_exact and unresolved_exact and len(gold["mentions"])==len(pred["mentions"])
    rec_exact=exact_tp==len(gold["semantic_records"])==len(pred["semantic_records"])
    gold_singletons=sum(1 for s in resolved if sum(gm[x]["entity_cluster_id"]==gm[s]["entity_cluster_id"] for x in gbound)==1)
    # v04 correction: a gold singleton is correct when the prediction also leaves it alone (partition agreement);
    # raw identifier equality between gold and predicted labels is not required.
    correct_singletons=sum(1 for s in resolved if
                           sum(gm[x]["entity_cluster_id"]==gm[s]["entity_cluster_id"] for x in gbound)==1 and
                           sum(pm[x]["entity_cluster_id"]==pm[s]["entity_cluster_id"] for x in pbound)==1)
    unknown={}
    for field in ("polarity","directionality","temporal_state"):
        gt=[g[field]=="unknown" for (gi,g),(pi,p) in pairs];pt=[p[field]=="unknown" for (gi,g),(pi,p) in pairs]
        unknown[field]=prf(sum(a and b for a,b in zip(gt,pt)),sum(b and not a for a,b in zip(gt,pt)),sum(a and not b for a,b in zip(gt,pt)))
    unknown["attribution_source_kind"]=prf(
        sum(g["attribution"]["source_kind"]=="unknown" and p["attribution"]["source_kind"]=="unknown" for (gi,g),(pi,p) in pairs),
        sum(p["attribution"]["source_kind"]=="unknown" and g["attribution"]["source_kind"]!="unknown" for (gi,g),(pi,p) in pairs),
        sum(g["attribution"]["source_kind"]=="unknown" and p["attribution"]["source_kind"]!="unknown" for (gi,g),(pi,p) in pairs))
    gold_unresolved_participants=sum(p["resolution_status"]=="unresolved" for r in gold["semantic_records"] for p in r["participants"])
    pred_unresolved_participants=sum(p["resolution_status"]=="unresolved" for r in pred["semantic_records"] for p in r["participants"])
    exact_unresolved_participants=0
    for gi,pi in matched_record_pairs:
        gr=gold["semantic_records"][gi];pr=pred["semantic_records"][pi]
        gold_items={(p["role"],participant_sig(gold,p)) for p in gr["participants"] if p["resolution_status"]=="unresolved"}
        pred_items={(p["role"],participant_sig(pred,p)) for p in pr["participants"] if p["resolution_status"]=="unresolved"}
        exact_unresolved_participants+=len(gold_items&pred_items)
    unresolved_participant={"gold":gold_unresolved_participants,"predicted":pred_unresolved_participants,"correct":exact_unresolved_participants,
      "precision":exact_unresolved_participants/pred_unresolved_participants if pred_unresolved_participants else 0.,
      "recall":exact_unresolved_participants/gold_unresolved_participants if gold_unresolved_participants else 0.}
    metrics={"mention_span_type":span,"boundary_only":prf(len(gbound&pbound),len(pbound-gbound),len(gbound-pbound)),
      "type_only":{"correct":sum(gm[s]["entity_type"]==pm[s]["entity_type"] for s in matched),"denominator":len(matched),
                   "accuracy":sum(gm[s]["entity_type"]==pm[s]["entity_type"] for s in matched)/len(matched) if matched else None},
      "mention_kind":{"correct":kind_ok,"denominator":len(matched),"accuracy":kind_ok/len(matched) if matched else None},"nested_mention":nested,
      "identity_status":{"correct":sum(gm[s]["identity_status"]==pm[s]["identity_status"] for s in matched),"denominator":len(matched),
                          "accuracy":sum(gm[s]["identity_status"]==pm[s]["identity_status"] for s in matched)/len(matched) if matched else None},
      "coreference_pairwise":prf(tp,fp,fn),"coreference_b_cubed":_b3({"mentions_by_span":gm}, {"mentions_by_span":pm}, matched),
      "false_merge_count":false_merge,"false_merge_rate_over_predicted_same_pairs":false_merge/pred_same if pred_same else 0,
      "singleton_mentions":{"gold_singletons":gold_singletons,"correct_singletons":correct_singletons,
                           "accuracy_over_gold_singletons":correct_singletons/gold_singletons if gold_singletons else None},
      "unresolved":candidate_parts,"unresolved_participant":unresolved_participant,"relation_by_directionality":rel,"event_detection":event,"record_attribute_accuracy":attrs,
      "role_reversal":{"errors":reversal_n,"denominator":reversal_d,"rate":reversal_n/reversal_d if reversal_d else None},
      "unknown_attribute":unknown,
      "evidence_set":{"raw_exact_accepted":ev_correct,"normalized_accepted":ev_d-unsupported,"predicted_records":ev_d,
                      "raw_accuracy":ev_correct/ev_d if ev_d else None,"normalized_accuracy":(ev_d-unsupported)/ev_d if ev_d else None,
                      "unsupported_predicted_records":unsupported,"gold_records_with_accepted_evidence":evidence_gold_recalled,
                      "gold_records":len(gold["semantic_records"]),"recall":evidence_gold_recalled/len(gold["semantic_records"]) if gold["semantic_records"] else None},
      "complete_record":record,"complete_document_exact":mention_exact and rec_exact,"mention_partition_exact":cluster_exact,
      "semantic_records_exact":rec_exact,"schema_errors":invalid,"calibration":_calibration(pred_rows),"calibration_entries":pred_rows}
    return metrics
def aggregate(rows_):
    out={"documents":len(rows_),"invalid_prediction_documents":sum(bool(r["metrics"]["schema_errors"]) for r in rows_),
         "complete_document_exact":sum(r["metrics"]["complete_document_exact"] for r in rows_)}
    for k in ("mention_span_type","boundary_only","complete_record"):
        vals=[r["metrics"][k] for r in rows_]
        out[k]=prf(sum(v["tp"] for v in vals),sum(v["fp"] for v in vals),sum(v["fn"] for v in vals))
    for key in ("coreference_pairwise","relation_by_directionality"):
        if key=="coreference_pairwise": names=[key]
        else: names=[f"relation_{x}" for x in ("directed","symmetric","reciprocal")]
        for name in names:
            vals=[r["metrics"][key] if key=="coreference_pairwise" else r["metrics"][key][name.split("_",1)[1]] for r in rows_]
            out[name]=prf(sum(v["tp"] for v in vals),sum(v["fp"] for v in vals),sum(v["fn"] for v in vals))
    for path in (("type_only",),("mention_kind",),("identity_status",),("record_attribute_accuracy","polarity"),("record_attribute_accuracy","modality"),
                 ("record_attribute_accuracy","directionality"),("record_attribute_accuracy","temporal_state"),("record_attribute_accuracy","temporal_scope"),
                 ("record_attribute_accuracy","attribution_kind"),("record_attribute_accuracy","attribution_entity"),("record_attribute_accuracy","role"),
                 ("record_attribute_accuracy","event_role"),("unresolved","unresolved_mention"),("unresolved","candidate_set_exact"),
                 ("event_detection",),("role_reversal",),("evidence_set",)):
        vals=[]
        for row in rows_:
            obj=row["metrics"]
            for p in path: obj=obj[p]
            vals.append(obj)
        if "correct" in vals[0] if vals else False:
            c=sum(v.get("correct",0) for v in vals);d=sum(v.get("denominator",0) for v in vals)
            out["/".join(path)]={"correct":c,"denominator":d,"accuracy":c/d if d else None}
        elif "errors" in vals[0] if vals else False:
            n=sum(v["errors"] for v in vals);d=sum(v["denominator"] for v in vals);out["/".join(path)]={"errors":n,"denominator":d,"rate":n/d if d else None}
        elif "tp" in vals[0] if vals else False:
            out["/".join(path)]=prf(sum(v["tp"] for v in vals),sum(v["fp"] for v in vals),sum(v["fn"] for v in vals))
        elif "raw_exact_accepted" in vals[0] if vals else False:
            d=sum(v["predicted_records"] for v in vals);raw=sum(v["raw_exact_accepted"] for v in vals);norm=sum(v["normalized_accepted"] for v in vals)
            eg=sum(v["gold_records_with_accepted_evidence"] for v in vals);egd=sum(v["gold_records"] for v in vals)
            out["/".join(path)]={"raw_exact_accepted":raw,"normalized_accepted":norm,"predicted_records":d,
              "raw_accuracy":raw/d if d else None,"normalized_accuracy":norm/d if d else None,
              "unsupported_predicted_records":sum(v["unsupported_predicted_records"] for v in vals),
              "gold_records_with_accepted_evidence":eg,"gold_records":egd,"recall":eg/egd if egd else None}
    out["coreference_b_cubed"]={k:sum(r["metrics"]["coreference_b_cubed"][k] for r in rows_)/len(rows_) if rows_ else 0 for k in ("precision","recall","f1")}
    out["nested_mention"]=prf(sum(r["metrics"]["nested_mention"]["tp"] for r in rows_),sum(r["metrics"]["nested_mention"]["fp"] for r in rows_),sum(r["metrics"]["nested_mention"]["fn"] for r in rows_))
    singleton_gold=sum(r["metrics"]["singleton_mentions"]["gold_singletons"] for r in rows_)
    singleton_correct=sum(r["metrics"]["singleton_mentions"]["correct_singletons"] for r in rows_)
    out["singleton_mentions"]={"gold_singletons":singleton_gold,"correct_singletons":singleton_correct,"accuracy":singleton_correct/singleton_gold if singleton_gold else None}
    out["false_merge_count"]=sum(r["metrics"]["false_merge_count"] for r in rows_)
    out["complete_document_rate"]=out["complete_document_exact"]/len(rows_) if rows_ else 0
    out["calibration"]=_calibration({k:[item for row in rows_ for item in row["metrics"]["calibration_entries"][k]] for k in ("mention_confidence","record_confidence")})
    out["unknown_attribute"]={key:prf(sum(r["metrics"]["unknown_attribute"][key]["tp"] for r in rows_),
      sum(r["metrics"]["unknown_attribute"][key]["fp"] for r in rows_),sum(r["metrics"]["unknown_attribute"][key]["fn"] for r in rows_))
      for key in (rows_[0]["metrics"]["unknown_attribute"] if rows_ else [])}
    ug=sum(r["metrics"]["unresolved_participant"]["gold"] for r in rows_);up=sum(r["metrics"]["unresolved_participant"]["predicted"] for r in rows_);uc=sum(r["metrics"]["unresolved_participant"]["correct"] for r in rows_)
    out["unresolved_participant"]={"gold":ug,"predicted":up,"correct_in_exact_record_matches":uc,"precision":uc/up if up else 0.,"recall":uc/ug if ug else 0.}
    return out
def main():
    locks=[]
    for lane in LANES:
        for seed in ([101] if lane=="K0_PRIOR" else SEEDS):
            d=PILOT/"predictions"/lane/f"seed-{seed}"; lp=d/"PREDICTION_LOCK.json"; pp=d/"dev-predictions.jsonl"
            if not lp.exists() or not pp.exists(): raise SystemExit(f"missing primary prediction: {lane}/{seed}")
            l=json.loads(lp.read_text(encoding="utf-8"))
            if sha(pp)!=l["prediction_file_sha256"]: raise SystemExit(f"prediction hash mismatch: {lane}/{seed}")
            locks.append({"lane":lane,"seed":seed,"primary_lock_sha256":sha(lp),"prediction_sha256":sha(pp)})
    diagnostic_locks=[]
    for lane in LANES[1:]:
        for seed in SEEDS:
            d=PILOT/"predictions"/lane/f"seed-{seed}"/"gold-upstream";lp=d/"GOLD_UPSTREAM_LOCK.json";pp=d/"gold-upstream-predictions.jsonl"
            if not lp.exists() or not pp.exists(): raise SystemExit(f"missing gold-upstream diagnostic: {lane}/{seed}")
            l=json.loads(lp.read_text(encoding="utf-8"))
            if sha(pp)!=l["prediction_file_sha256"] or not l.get("diagnostic_only"):raise SystemExit("gold-upstream commit mismatch")
            diagnostic_locks.append({"lane":lane,"seed":seed,"lock_sha256":sha(lp),"prediction_sha256":sha(pp)})
    inputs=rows(DATA/"dev"/"input.jsonl");targets=rows(DATA/"dev"/"targets.jsonl");source=rows(DATA/"dev"/"source_map.jsonl")
    if not(len(inputs)==len(targets)==len(source)):raise SystemExit("DEV scoring alignment failure")
    result={"schema":"ff-kestrel-00n.r13-development-score.v3","run_id":"FF-KESTREL-00N-R13-DEV-PILOT-20261129-06",
            "development_only":True,"qual_access":False,"protected_access":False,"primary_locks":locks,"gold_upstream_locks":diagnostic_locks,"conditions":{},"gold_upstream_diagnostic":{}}
    for lane in LANES:
        seeds=[101] if lane=="K0_PRIOR" else SEEDS;result["conditions"][lane]={}
        for seed in seeds:
            p=PILOT/"predictions"/lane/f"seed-{seed}"/"dev-predictions.jsonl";preds=rows(p);scored=[]
            for x,y,s,pr in zip(inputs,targets,source,preds):
                if x["document_id"]!=y["document_id"] or x["document_id"]!=pr["document_id"]:raise SystemExit("score row join mismatch")
                met=metric_doc(x["text"],y,pr["prediction"])
                scored.append({"family":s["family_id"],"root":s["counterfactual_root_id"],"sibling":s["sibling_index"],"variant":s["variant_index"],"metrics":met})
            roots={}
            for root in sorted({r["root"] for r in scored}):
                docs=[r for r in scored if r["root"]==root]
                roots[root]={"documents":len(docs),"complete_root_exact":len(docs)==4 and all(r["metrics"]["complete_document_exact"] for r in docs),"metrics":aggregate(docs)}
            root_metrics=list(roots.values())
            macro_keys=["mention_span_type","coreference_pairwise","relation_directed","relation_symmetric","relation_reciprocal","event_detection","complete_record"]
            root_macro={key:{stat:sum(v["metrics"][key][stat] for v in root_metrics)/len(root_metrics) if root_metrics else 0. for stat in ("precision","recall","f1")} for key in macro_keys}
            root_macro["complete_document_rate"]=sum(v["metrics"]["complete_document_rate"] for v in root_metrics)/len(root_metrics) if root_metrics else 0.
            result["conditions"][lane][str(seed)]={"overall":aggregate(scored),"family_metrics":{f:aggregate([r for r in scored if r["family"]==f]) for f in sorted({r["family"] for r in scored})},
              "counterfactual_roots":{"count":len(roots),"complete_root_exact":sum(v["complete_root_exact"] for v in roots.values()),"family_vector":[int(roots[k]["complete_root_exact"]) for k in sorted(roots)]},
              "macro_over_counterfactual_roots":root_macro,
              "scored_prediction_sha256":sha(p)}
    for lane in LANES[1:]:
        result["gold_upstream_diagnostic"][lane]={}
        for seed in SEEDS:
            p=PILOT/"predictions"/lane/f"seed-{seed}"/"gold-upstream"/"gold-upstream-predictions.jsonl";preds=rows(p);scored=[]
            for x,y,s,pr in zip(inputs,targets,source,preds):
                met=metric_doc(x["text"],y,pr["prediction"])
                scored.append({"family":s["family_id"],"root":s["counterfactual_root_id"],"metrics":met})
            result["gold_upstream_diagnostic"][lane][str(seed)]={"overall":aggregate(scored),"scored_prediction_sha256":sha(p),
                 "interpretation":"DEV gold mentions, entity identity and unresolved references supplied; semantic record labels were not supplied to the scorer."}
    out=PILOT/"receipts"/"DEVELOPMENT_METRICS_R13_V03.json"
    if out.exists():raise SystemExit("refusing to overwrite metric receipt")
    out.write_text(json.dumps(result,sort_keys=True,indent=2)+"\n",encoding="utf-8")
    print(json.dumps({"receipt":str(out),"primary":{k:{s:v["overall"] for s,v in d.items()} for k,d in result["conditions"].items()},
                      "gold_upstream":{k:{s:v["overall"] for s,v in d.items()} for k,d in result["gold_upstream_diagnostic"].items()}},sort_keys=True))
if __name__=="__main__": main()
