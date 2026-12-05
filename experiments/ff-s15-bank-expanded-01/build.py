"""Batched process-owned generation; immutable shards and receipt-based resume."""
from campaign import *
from worlds import build_world,TYPES
from teacher import teach
from instrument import verify
from render import render,pair_families
from collections import Counter,defaultdict
from concurrent.futures import ProcessPoolExecutor,as_completed
import time

def dump(f,x):f.write(json.dumps(x,sort_keys=True,separators=(',',':'),allow_nan=False)+'\n')
def opportunities(w,t):
    cs=t['candidates'];fully=not w['required_hidden'];cl=[p for c in cs for p in c['clauses']]
    legal=[c for c in cs if c['canonical']['legal']]
    ds={c['canonical'].get('remaining_distance') for c in legal}-{None}
    capabilities={'observable_world_grounding','entity_role_binding','candidate_argument_grounding','permission_policy'}
    if any(not p['negative'] for p in cl):capabilities.add('positive_preconditions')
    if any(p['negative'] for p in cl):capabilities.add('negative_preconditions')
    capabilities|={'candidate_legality','epistemic_unknown','abstention_authority'}
    if fully and legal:capabilities|={'transition_effects','goal_progress','distance_cost_to_go'}
    if fully and t['metadata']['same_type_legal_count']>=2 and len(ds)>=2:capabilities.add('same_type_legal_comparison')
    if fully and len({c['action_type'] for c in legal})>=2 and len(ds)>=2:capabilities.add('cross_type_comparison')
    if t['optimal_set_available']:capabilities.add('optimal_set_membership')
    if t['selected_action_eligible']:capabilities.add('selected_action')
    extra=set()
    if any(p['predicate']=='AT' for p in cl):extra.add('AT_grounding')
    if any(p['predicate']=='HOLDS' for p in cl):extra.add('possession_grounding')
    failures=t['metadata']['focus_failed_clauses']
    if failures==1:extra.add('one_clause_failure')
    if failures>=2:extra.add('multi_clause_failure')
    if any(d in (1,2,3) for d in ds):extra.add('distance_1_3')
    if any(d in (4,5,6) for d in ds):extra.add('distance_4_6')
    if len(ds)>=2:extra.add('consequence_ordering')
    if any(c['observable_legality']=='UNRESOLVED' for c in cs):extra.add('UNKNOWN_ambiguity')
    if any(c['action_type']=='WAIT' and c['canonical']['legal'] and not c['canonical']['goal_progressing'] for c in legal) and any(c['canonical']['goal_progressing'] for c in legal):extra.add('WAIT_vs_progress')
    return sorted(capabilities|extra)

def worker(job):
    split,stage,start,end=job;stem=f'{stage}-{start:06d}-{end:06d}'
    receipt=OUT/'receipts'/split/(stem+'.json')
    if receipt.exists():
        r=read(receipt)
        assert all(sha(OUT/p)==h for p,h in r['files'].items()),'Resume hash mismatch'
        return r
    paths={'roots':OUT/'targets'/split/(stem+'.jsonl.gz'),'public':OUT/'public'/split/(stem+'.jsonl.gz'),'contrasts':OUT/'contrasts'/split/(stem+'.jsonl.gz')}
    assert not any(p.exists() for p in paths.values()),'Partial unreceipted shard: preserve and repair as new identity'
    count=Counter();hist=defaultdict(Counter);coverage=Counter();families=Counter();clauses=defaultdict(Counter);begin=time.time()
    with gzwrite(paths['roots']) as rf,gzwrite(paths['public']) as pf,gzwrite(paths['contrasts']) as cf:
        for i in range(start,end):
            fid='F:'+digest([NAMESPACE,split,stage,i])[:32];siblings=[];seen=set()
            for sibling in (0,1):
                w=build_world(split,stage,i,sibling);w['stage']=stage
                obs,target=teach(w);verify(w,obs,target)
                root='W:'+digest([fid,sibling])[:32]
                target['metadata']['counterfactual_family_id']=fid
                caps=opportunities(w,target);seen.update(caps)
                for c in caps:coverage[c]+=1
                record={'root_id':root,'family_id':fid,'split':split,'stage':stage,'index':i,'sibling':sibling,'canonical_world':w,'observation':obs,'teacher':target,'provenance_class':'SYNTHETIC_ONLY','semantic_ancestor':'BANK-v2-compatible/new-population'}
                dump(rf,record);siblings.append(record)
                for family in pair_families(split,stage,i):
                    inp=render(obs,family)
                    dump(pf,{'world_id':root+'@'+family,'root_id':root,'family_id':fid,'split':split,'curriculum_stage':stage,'renderer_family':family,'model_inputs':inp})
                    count['renderings']+=1;hist['renderer'][family]+=1
                count['roots']+=1;count['candidates']+=len(target['candidates'])
                m=target['metadata']
                for name in ('candidate_count','legal_candidate_count','same_type_legal_count','consequence_diversity','transition_depth','composition_depth','focus_failed_clauses'):hist[name][str(m[name])]+=1
                count['selected_eligible']+=target['selected_action_eligible'];count['optimal_nonempty']+=target['optimal_set_available']
                count['two_same_type']+=m['same_type_legal_count']>=2;count['three_same_type']+=m['same_type_legal_count']>=3
                hist['focus_type'][m['focus_type']]+=1
                hist['disposition'][target['disposition']]+=1
                for c in target['candidates']:
                    hist['status'][c['observable_legality']]+=1
                    for p in c['clauses']:
                        key=p['clause_id'];clauses[key][p['observable_status']]+=1
                count['max_candidates']=max(count['max_candidates'],len(target['candidates']))
            if stage=='uncertainty':
                assert siblings[0]['observation']==siblings[1]['observation'],'Hidden-truth input leak'
                assert [(a['observable_legality'],[p['observable_status'] for p in a['clauses']]) for a in siblings[0]['teacher']['candidates']]==[(a['observable_legality'],[p['observable_status'] for p in a['clauses']]) for a in siblings[1]['teacher']['candidates']]
            a,b=siblings;changed=[];unchanged=[]
            ta={c['candidate_id']:c for c in a['teacher']['candidates']};tb={c['candidate_id']:c for c in b['teacher']['candidates']}
            for cid in sorted(ta.keys()&tb.keys()):
                for k in sorted(ta[cid]['canonical'].keys()|tb[cid]['canonical'].keys()):
                    (changed if ta[cid]['canonical'].get(k)!=tb[cid]['canonical'].get(k) else unchanged).append([cid,k])
            sa=set(map(tuple,a['canonical_world']['state']));sb=set(map(tuple,b['canonical_world']['state']))
            dump(cf,{'family_id':fid,'split':split,'stage':stage,'parent_root':a['root_id'],'sibling_root':b['root_id'],
              'facts_removed':sorted(sa-sb),'facts_added':sorted(sb-sa),'goal_before':a['canonical_world']['goal'],'goal_after':b['canonical_world']['goal'],
              'actions_removed':sorted(ta.keys()-tb.keys()),'actions_added':sorted(tb.keys()-ta.keys()),'scheduled_changed':a['canonical_world']['scheduled']!=b['canonical_world']['scheduled'],
              'changed_candidate_targets':changed,'unchanged_candidate_targets':unchanged,'identical_observation':a['observation']==b['observation']})
            for c in seen:families[c]+=1
            count['families']+=1
    r={'job':job,'counts':dict(count),'histograms':{k:dict(v) for k,v in hist.items()},'coverage_roots':dict(coverage),'coverage_families':dict(families),
      'clauses':{k:dict(v) for k,v in clauses.items()},'files':{str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in paths.values()},'seconds':time.time()-begin,'instrument':'100% independent transition parity + observable replay'}
    write(receipt,r);return r

def run():
    jobs=[(split,stage,i,min(i+250,n)) for split,stages in BUDGET.items() for stage,n in stages.items() for i in range(0,n,250)]
    begin=time.time();receipts=[]
    with ProcessPoolExecutor(max_workers=4) as pool:
        pending={pool.submit(worker,j):j for j in jobs}
        for f in as_completed(pending):
            r=f.result();receipts.append(r)
            print(json.dumps({'completed':len(receipts),'shards':len(jobs),'job':r['job'],'roots':r['counts']['roots'],'seconds':round(time.time()-begin,1)}),flush=True)
    return sorted(receipts,key=lambda r:r['job'])

if __name__=='__main__':
    run()
