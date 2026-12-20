"""Root/family denominators, executable usefulness floors, concrete split bindings."""
from campaign import *
from collections import Counter,defaultdict

def census():
    receipts=[read(p) for p in sorted((OUT/'receipts').glob('*/*.json'))]
    by={};files={};cells={};clauses=defaultdict(Counter)
    for split in ('TRAIN','DEV'):
        counts=Counter();cr=Counter();cf=Counter();hist=defaultdict(Counter)
        for r in receipts:
            if r['job'][0]!=split:continue
            stage=r['job'][1]
            c=cells.setdefault(split+'/'+stage,{'counts':Counter(),'histograms':defaultdict(Counter)})
            for name,n in r['counts'].items():
                if name=='max_candidates':counts[name]=max(counts[name],n);c['counts'][name]=max(c['counts'][name],n)
                else:counts[name]+=n;c['counts'][name]+=n
            cr.update(r['coverage_roots']);cf.update(r['coverage_families'])
            for name,h in r['histograms'].items():hist[name].update(h);c['histograms'][name].update(h)
            files.update(r['files'])
            for name,support in r['clauses'].items():clauses[split+'/'+name].update(support)
        by[split]={'counts':dict(counts),'coverage_roots':dict(cr),'coverage_families':dict(cf),'histograms':{k:dict(v) for k,v in hist.items()}}
    gates=[]
    def gate(name,passed,evidence):
        gates.append({'gate':name,'pass':bool(passed),'evidence':evidence})
    for split in ('TRAIN','DEV'):
        for stage,n in BUDGET[split].items():
            c=cells[split+'/'+stage]['counts'];gate('CELL_'+split+'_'+stage,c['families']==n and c['roots']==2*n and c['renderings']==4*n,dict(c))
        c=cells[split+'/same-type-comparison']['counts'];gate('SAME_TYPE_'+split,c['two_same_type']/c['roots']>=.8 and c['three_same_type']/c['roots']>=.4,dict(c))
        required=CAPABILITIES+['AT_grounding','possession_grounding','one_clause_failure','multi_clause_failure','distance_1_3','distance_4_6','consequence_ordering','UNKNOWN_ambiguity','WAIT_vs_progress']
        for capability in required:
            n=by[split]['coverage_families'].get(capability,0);floor=200 if split=='DEV' else 1000
            gate('SUPPORT_'+split+'_'+capability,n>=floor,{'independent_seed_families':n,'floor':floor})
    for split in ('TRAIN','DEV'):
        status=by[split]['histograms']['status'];gate('THREE_STATUS_'+split,all(status.get(s,0)>200 for s in ('CERTAIN_LEGAL','CERTAIN_ILLEGAL','UNRESOLVED')),status)
        # All nine types supported as canonical focus situations, not millions of irrelevant negatives.
        ty=Counter()
        for stage in ('grounding','legality-single','legality-composed','effects'):
            ty.update(cells[split+'/'+stage]['histograms']['focus_type'])
        gate('ACTION_ROOT_SUPPORT_'+split,all(ty.get(t,0)>=200 for t in sim.ENV_ACTIONS),dict(ty))
    assert all(g['pass'] for g in gates),[g for g in gates if not g['pass']]
    coverage={c:{'TRAIN_roots':by['TRAIN']['coverage_roots'].get(c,0),'DEV_roots':by['DEV']['coverage_roots'].get(c,0),
      'TRAIN_independent_families':by['TRAIN']['coverage_families'].get(c,0),'DEV_independent_families':by['DEV']['coverage_families'].get(c,0),
      'contrast_families':by['TRAIN']['coverage_families'].get(c,0)+by['DEV']['coverage_families'].get(c,0),'status':'PASS'} for c in required}
    write(OUT/'CAPABILITY-COVERAGE-MATRIX.json',{'denominator':'Two roots per independent seed family; two renderings/root. Roots/renderings are not independent trials. Capability participation is a derived teaching opportunity, not demonstrated model learnability.','capabilities':coverage,'splits':by,
      'cells':{k:{'counts':dict(v['counts']),'histograms':{h:dict(x) for h,x in v['histograms'].items()}} for k,v in cells.items()},'factor_support':{k:dict(v) for k,v in clauses.items()},'gates':gates})
    for split in ('TRAIN','DEV'):
        bindings={role:{p:h for p,h in files.items() if p.startswith(role+'/'+split+'/')} for role in ('public','targets','contrasts')}
        assert all(bindings.values())
        write(OUT/f'{split}-MANIFEST.json',{'split':split,'counts':by[split]['counts'],'bindings':bindings,'binding_hash':digest(bindings),'subpopulations':{'acquisition':[s for s in STAGES if s!='integration'],'integration':['integration']},'root_join':'root_id','family_group':'family_id','canonical_candidate_order':'action ID sorted; every root candidate preserved; transition-only actions are not padded candidate slots'})
    write(OUT/'LINEAGE-MANIFEST.json',{'namespace':NAMESPACE,'split_assignment':'seed namespace includes split/stage/index before generation','counterfactual_siblings_per_family':2,'renderings_per_root':2,'external_imports':0,'historical_rows_imported':0,'files':files,'independent_family_counts':{s:by[s]['counts']['families'] for s in by}})
    print(json.dumps({'coverage':'PASS','counts':{s:by[s]['counts'] for s in by},'gates':len(gates)}));return by

if __name__=='__main__':census()
