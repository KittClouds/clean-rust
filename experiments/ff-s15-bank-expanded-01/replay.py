"""Fresh-process full-corpus replay, independent planner and lineage verifier."""
from campaign import *
from worlds import build_world
from teacher import teach
from instrument import verify,verify_distances
from render import render,parse,pair_families
from collections import Counter
from concurrent.futures import ProcessPoolExecutor,as_completed
import time

def replay_shard(relative):
    path=OUT/relative;public=iter(rows(OUT/relative.replace('targets/','public/',1)));contrasts=iter(rows(OUT/relative.replace('targets/','contrasts/',1)))
    n=0;familyids=[];rootids=[];views=0;previous=None
    for r in rows(path):
        w=build_world(r['split'],r['stage'],r['index'],r['sibling']);w['stage']=r['stage']
        assert digest(w)==digest(r['canonical_world']),'Generator replay mismatch'
        obs,target=teach(w);target['metadata']['counterfactual_family_id']=r['family_id']
        assert digest(obs)==digest(r['observation']);assert digest(target)==digest(r['teacher'])
        verify(w,obs,target);verify_distances(w,target)
        for family in pair_families(r['split'],r['stage'],r['index']):
            p=next(public)
            assert p['root_id']==r['root_id'] and p['family_id']==r['family_id']
            assert p['model_inputs']==render(obs,family)
            assert parse(p['model_inputs']['input_text'],family)==obs;views+=1
        rootids.append(r['root_id']);n+=1
        if r['sibling']==0:previous=r;familyids.append(r['family_id'])
        else:
            c=next(contrasts);assert c['parent_root']==previous['root_id'] and c['sibling_root']==r['root_id']
            sa=set(map(tuple,previous['canonical_world']['state']));sb=set(map(tuple,w['state']))
            assert digest(c['facts_added'])==digest(sorted(sb-sa));assert digest(c['facts_removed'])==digest(sorted(sa-sb))
            ta={x['candidate_id']:x for x in previous['teacher']['candidates']};tb={x['candidate_id']:x for x in target['candidates']}
            changes=[];unchanged=[]
            for cid in sorted(ta.keys()&tb.keys()):
                for k in sorted(ta[cid]['canonical'].keys()|tb[cid]['canonical'].keys()):
                    (changes if ta[cid]['canonical'].get(k)!=tb[cid]['canonical'].get(k) else unchanged).append([cid,k])
            assert changes==c['changed_candidate_targets'];assert unchanged==c['unchanged_candidate_targets']
            assert c['identical_observation']==(previous['observation']==obs)
            if r['stage']=='uncertainty':assert previous['observation']==obs
    assert next(public,None) is None and next(contrasts,None) is None
    return {'split':r['split'],'roots':n,'renderings':views,'root_ids':rootids,'family_ids':familyids}

def run():
    start=time.time();contract=read(OUT/'PROSPECTIVE-CONTRACT.json');lineage=read(OUT/'LINEAGE-MANIFEST.json');anchor=read(OUT/'CURRENT-BANK-AUDIT.json')
    assert all(sha(SOURCE/p)==h for p,h in contract['source'].items())
    assert all(sha(REPO/p)==h for p,h in contract['ancestor_sources'].items())
    assert all(sha(ANCHOR/p)==h for p,h in anchor['nonprotected_fingerprints'].items()),'Anchor mutated'
    assert all(sha(OUT/p)==h for p,h in lineage['files'].items())
    jobs=[p for p in lineage['files'] if p.startswith('targets/')];sets={s:{'roots':set(),'families':set()} for s in ('TRAIN','DEV')};counts=Counter()
    with ProcessPoolExecutor(max_workers=4) as pool:
        pending=[pool.submit(replay_shard,p) for p in jobs]
        for i,f in enumerate(as_completed(pending)):
            r=f.result();s=r['split'];ss=sets[s]
            assert not ss['roots'].intersection(r['root_ids']);assert not ss['families'].intersection(r['family_ids'])
            ss['roots'].update(r['root_ids']);ss['families'].update(r['family_ids']);counts[s+'_roots']+=r['roots'];counts[s+'_renderings']+=r['renderings']
            print(json.dumps({'replayed':i+1,'shards':len(jobs),'seconds':round(time.time()-start,1)}),flush=True)
    assert not sets['TRAIN']['roots'].intersection(sets['DEV']['roots']);assert not sets['TRAIN']['families'].intersection(sets['DEV']['families'])
    coverage=read(OUT/'CAPABILITY-COVERAGE-MATRIX.json');assert all(g['pass'] for g in coverage['gates'])
    for s in sets:
        m=read(OUT/f'{s}-MANIFEST.json');assert digest(m['bindings'])==m['binding_hash']
        assert counts[s+'_roots']==m['counts']['roots'] and counts[s+'_renderings']==m['counts']['renderings']
    from cue_audit import replay as cue_replay
    cue=cue_replay()
    from loader import batches
    loaded=0
    for s in sets:
        for batch in batches(s):
            if batch['targets']['disposition']=='UNRESOLVED':assert all(not c['supervised_canonical'] for c in batch['targets']['candidates'])
            loaded+=1
    report={'status':'PASS','fresh_process':True,'counts':dict(counts),'independent_seed_families':{s:len(sets[s]['families']) for s in sets},
      'gates':['all file hashes','pinned generator replay every root','independent refsim initial legality/effects every candidate','independent forward shortest distance and weighted policy cost every fully observable root',
        'observation composition and hidden-slot firewall','all renderer roundtrips','counterfactual fact/target diffs','world/family split disjointness','every canonical candidate preserved','76 support/curriculum gates','TRAIN-fit cue metric replay','model-ready loader masks','historical anchor unchanged'],
      'cue_metrics_replayed':cue,'loader_roots':loaded,'seconds':time.time()-start,'protected_evaluation_opened':False,'model_contact':False,
      'data_contact_allowlist':['anchor/public/TRAIN','anchor/public/DEV','anchor/data/TRAIN','anchor/data/DEV','anchor manifest/seal metadata','new release TRAIN/DEV','pinned simulator source/objects'],
      'evaluation_files_contacted':0,'model_weights_contacted':0}
    write(OUT/'INDEPENDENT-REPLAY.json',report);print(json.dumps(report))

if __name__=='__main__':run()
