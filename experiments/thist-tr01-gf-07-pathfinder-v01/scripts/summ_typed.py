import json,sys,collections,statistics as st
d=json.load(open(sys.argv[1]))
agg=collections.defaultdict(lambda: collections.defaultdict(list))
checks=[]
for q in d['tasks']['queries']:
    for c in q['conds']:
        if c['cond']=='union3_organs_check': checks.append(c['equal_to_direct']); continue
        if q['abstention']: continue
        s=c['score']; key=(c['cond'],c['e'])
        if s['doc_recall10'] is not None: agg[key]['doc_recall10'].append(s['doc_recall10'])
        agg[key]['doc_rr'].append(s['doc_rr'])
        if s['span_recall10'] is not None: agg[key]['span_recall10'].append(s['span_recall10'])
print('non-abstention queries:', sum(not q['abstention'] for q in d['tasks']['queries']), 'union organ checks equal:', sum(checks),'/',len(checks))
for k,v in agg.items(): print(f"{k[0]:12} e={k[1]:<5} doc_recall@10 {st.mean(v['doc_recall10']):.3f} doc_MRR {st.mean(v['doc_rr']):.3f} span_recall@10 {st.mean(v['span_recall10']):.3f}  n={len(v['doc_recall10'])}")
# per-regime for unanchored vs union3 e=0.05
reg=collections.defaultdict(lambda: collections.defaultdict(list))
for q in d['tasks']['queries']:
    if q['abstention']: continue
    for c in q['conds']:
        if c['cond'] in('unanchored','recruited1','union3') and c['e'] in (0.0,0.05): reg[q['regime']][c['cond']].append(c['score']['doc_recall10'])
for r,v in reg.items(): print(r, {k:round(st.mean(x),3) for k,x in v.items()}, len(v['unanchored']))
cr=collections.defaultdict(list)
for c in d['crowding']: cr[c['order']].append(c)
for k,v in cr.items(): print('crowding',k,'distinct docs in occ top10 median',st.median(x['distinct_docs_in_occurrence_top10'] for x in v),'min',min(x['distinct_docs_in_occurrence_top10'] for x in v),'depth for 10 docs median',st.median(x['occurrence_depth_for_10_docs'] for x in v),'max',max(x['occurrence_depth_for_10_docs'] for x in v))
for a in d['typed']['automata']: print(a)
