"""Read TRAIN/DEV only; immutable anchor fingerprints and learning opportunities."""
from campaign import *
from collections import Counter

def run():
    sys.path.insert(0,str(REPO/'experiments/s15-lexi-phase6g-observable-01'))
    import g7_obs
    h=read(ANCHOR/'PHASE5-HANDOFF-v02.json');result={};fingerprints={}
    for split in ('TRAIN','DEV'):
        counts=Counter();types=Counter();hist={k:Counter() for k in ('candidates','legal','same_type','depth','hidden','renderer','disposition','clauses','unknown_clauses')};seen=set()
        paths=sorted((ANCHOR/'data'/split).glob('*.jsonl.gz'))
        for path in paths:
            fingerprints[str(path.relative_to(ANCHOR))]=sha(path)
            public=ANCHOR/'public'/split/path.name
            assert public.exists();fingerprints[str(public.relative_to(ANCHOR))]=sha(public)
            for r,p in zip(rows(path),rows(public),strict=True):
                assert r['world_id']==p['world_id'];counts['rendered_rows']+=1;hist['renderer'][p['renderer_family']]+=1
                root=r['META']['canonical_id']
                if root in seen:continue
                seen.add(root);counts['roots']+=1
                cs=r['SUPERVISION_ABI']['candidates'];actions={a['id']:a for a in r['ACTION_POLICY']['available_actions']}
                legal=Counter(actions[c['id']]['type'] for c in cs if c['candidate_legal'])
                maximum=max(legal.values(),default=0);counts['same_type_2_plus']+=maximum>=2;counts['same_type_3_plus']+=maximum>=3
                if r['TARGETS']['disposition']['value']=='EXECUTE':
                    counts['EXECUTE_roots']+=1
                    selected=r['TARGETS']['executed_action']['value'];ty=actions[selected]['type'];types[ty]+=1
                    counts['EXECUTE_selected_type_has_alternative']+=legal[ty]>=2
                hist['candidates'][len(cs)]+=1;hist['legal'][sum(legal.values())]+=1;hist['same_type'][maximum]+=1
                hist['depth'][str(r['CAPABILITY_AXES'].get('transition_depth'))]+=1
                hist['hidden'][r['BOOKKEEPING']['after_hidden_count']]+=1;hist['disposition'][r['TARGETS']['disposition']['value']]+=1
                parsed=g7_obs.parse(p);n=unknown=0
                gm={}
                for g in parsed['gates']:gm.setdefault(tuple(g['edge']),[]).append(tuple(g['cond']))
                for a in actions.values():
                    compiled=sim.Act(a,gm)
                    for sign,ks in ((False,compiled.pre),(True,compiled.neg)):
                        for k in ks:n+=1;unknown+=int(g7_obs.status(k,sign,parsed['records'])==g7_obs.UNK)
                hist['clauses'][n]+=1;hist['unknown_clauses'][unknown]+=1
                counts['roots_with_unresolved_candidate_clause']+=unknown>0
        result[split]={'counts':dict(counts),'selected_action_types':dict(types),'histograms':{k:dict(v) for k,v in hist.items()}}
    fingerprints['RELEASE-MANIFEST.json']=sha(ANCHOR/'RELEASE-MANIFEST.json')
    fingerprints['BANK-V3-CORE-SEALED.json']=sha(ANCHOR/'BANK-V3-CORE-SEALED.json')
    result['anchor']=str(ANCHOR);result['nonprotected_fingerprints']=fingerprints
    result['protected_access']=False;result['model_contact']=False
    result['limitations']=['Observable audit uses the already-qualified public-text parser; uncertainty is candidate-clause-level, not a blanket judgment on old disposition labels.',
      'The original bank lacks exhaustive per-candidate successor distance/cost teacher targets. Not reconstructed from learner scores.',
      'Conflict remains diagnostic-only. This successor does not promote it or claim an independent repaired conflict capability.',
      'B3 100k head sample has no guaranteed direction of DEV bias; negative cue claims remain qualified. B0 replay validates labels, not all learners/renderers.']
    write(OUT/'CURRENT-BANK-AUDIT.json',result)
    lines=['# Current BANK-v3 anchor audit','',f'Read-only anchor: `{ANCHOR}`. TRAIN/DEV only; no evaluation, protected truth, or model weights opened.','',
      '| Split | Roots | Renderings | Same-type ≥2 | Same-type ≥3 | EXECUTE selected-type alternatives | Roots with UNKNOWN clause |','|---|---:|---:|---:|---:|---:|---:|']
    for split in ('TRAIN','DEV'):
        c=result[split]['counts'];lines.append(f"| {split} | {c['roots']} | {c['rendered_rows']} | {c['same_type_2_plus']} | {c['same_type_3_plus']} | {c['EXECUTE_selected_type_has_alternative']} / {c['EXECUTE_roots']} | {c['roots_with_unresolved_candidate_clause']} |")
    lines+=['','These are root-level opportunities, not inflated candidate totals. Observability, explicit teacher structure, and comparison density are repaired prospectively in fresh worlds.','',*result['limitations']]
    (OUT/'CURRENT-BANK-AUDIT.md').write_text('\n'.join(lines),encoding='utf-8')
    return result
