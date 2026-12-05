"""TRAIN-only terminal counterfactuals, fixed exposure subset and fresh panel."""
import copy
from collections import Counter
from functools import lru_cache
import numpy as np
from common import *
from runtime import coordinates,language,branch_row,execute_world

@lru_cache(maxsize=1)
def old_oracle(): return frozen('oracle',UB25)

def populations():
    old=list(rows(UB28/'PUBLIC.jsonl')); train=old[:800]; history=old[800:]
    teacher=list(rows(UB28/'TRAIN-TEACHER.jsonl')); augmented=[]; lineage=[]
    for i,(row,t) in enumerate(zip(train,teacher)):
        stops=[s for s in t['oracle_trace'] if s['stop']]
        if not stops or t['contract']!='complete': continue
        assert len(stops)==1; terminal=stops[0]['current']; goal=row['goal']
        choices=[j for j,f in enumerate(row['facts']) if f['parent']==goal]
        assert len(choices)==1 and not any(f['child']==goal for f in row['facts'])
        j=choices[0]; new=copy.deepcopy(row); new['case_id']=row['case_id']+':terminal-direction-v1'
        before=new['facts'][j]; new['facts'][j]=dict(premise_id=j,child=goal,parent=terminal)
        label,trace=old_oracle().solve(new)
        assert label==t['label'] and trace==t['oracle_trace']
        augmented.append(new); lineage.append(dict(root_index=i,parent_case_id=row['case_id'],case_id=new['case_id'],
            family_id=row['family_id'],source_premise_id=j,before=before,after=new['facts'][j],
            terminal=terminal,goal=goal,label_preserved=True,all_teacher_targets_preserved=True))
    parent=frozen('data',UB39); parent.NAMESPACE=NAMESPACE
    fresh,truth,families=parent.generate()
    for r in fresh+truth+families:
        r['family_id']=r['family_id'].replace('UB39F:','UB40F:')
        if 'world_id' in r: r['world_id']=r['world_id'].replace('UB39F:','UB40F:')
    histtruth=list(rows(UB28/'EVAL-ORACLE.jsonl'))
    histtruth=[dict(**t,history_index=i) for i,t in enumerate(histtruth)]
    return train,teacher,augmented,lineage,fresh,truth,families,history,histtruth

def replacement_schedule(train,lineage):
    families={r['family_id'] for r in lineage}
    assert len(families)==200
    flags=np.zeros((200,800),bool)
    for r in lineage:
        flags[:,r['root_index']]=True
    assert (flags.sum(1)==200).all() and (flags[:,[r['root_index'] for r in lineage]].sum(0)==200).all()
    return flags

def catalogs(train,teacher,augmented,lineage,fresh,history):
    prior={a:list(rows(UB28/(a+'-TEXTS.jsonl'))) for a in FORMS}
    pairs=[language().parse(r['fact']) for r in prior['original']]; index={pair:i for i,pair in enumerate(pairs)}
    assert len(index)==len(pairs)
    def fid(pair):
        if pair not in index: index[pair]=len(pairs); pairs.append(pair)
        return index[pair]
    def ids_for(public,exclude_start=False):
        ids=np.full((len(public),40,12),-1,np.int32)
        for wi,row in enumerate(public):
            for current in range(40):
                if current==row['goal'] or (exclude_start and current==row['start']): continue
                mapping=coordinates(row,current)
                for j,f in enumerate(row['facts']):
                    pair=(int(mapping[f['child']][6:]),int(mapping[f['parent']][6:]))
                    ids[wi,current,j]=fid(pair)
        return ids
    base=ids_for(train); alt=base.copy()
    for row,r in zip(augmented,lineage):
        current=r['terminal']; mapping=coordinates(row,current)
        for j,f in enumerate(row['facts']):
            alt[r['root_index'],current,j]=fid((int(mapping[f['child']][6:]),int(mapping[f['parent']][6:])))
    fresh_rows=[dict(branch_row(w,0),start=w['current']) for w in fresh]
    ids=dict(TRAIN=base,AUGMENTED=alt,FRESH=ids_for(fresh_rows,True),HISTORY=ids_for(history))
    texts={a:[language().render(x,y,a) for x,y in pairs] for a in FORMS}
    for a in FORMS: assert texts[a][:len(prior[a])]==prior[a]
    return texts,ids

def history_syntax(history):
    result=[]
    for row in history:
        syntax=list(FORMS)*4
        seed=stable(canonical_sha([NAMESPACE,'history-syntax',row['names'],row['facts']]))
        import random
        random.Random(seed).shuffle(syntax); result.append(syntax)
    return result

def audit(pop,texts,ids,flags,syntax):
    train,teacher,aug,lineage,fresh,truth,families,history,ht=pop
    assert len(train)==800 and len(teacher)==800 and len(aug)==len(lineage)==200
    oldids=np.load(UB28/'STATE-FEATURE-IDS.npy',mmap_mode='r')
    assert np.array_equal(ids['TRAIN'],oldids[:800]) and np.array_equal(ids['HISTORY'],oldids[800:])
    selected={r['root_index']:r for r in lineage}
    for i,(row,t) in enumerate(zip(train,teacher)):
        assert old_oracle().solve(row)==(t['label'],t['oracle_trace'])
        for s in t['oracle_trace']:
            if s['stop'] and t['contract']=='complete':
                assert i in selected and np.count_nonzero(ids['TRAIN'][i,s['current']]!=ids['AUGMENTED'][i,s['current']])==1
            else: assert np.array_equal(ids['TRAIN'][i,s['current']],ids['AUGMENTED'][i,s['current']])
        if i not in selected: assert not flags[:,i].any()
    renders=np.load(UB28/'TEACHING-RENDER-SCHEDULE.npy'); exposures=Counter()
    for i,r in selected.items():
        assert flags[:,i].sum()==200
        for form in range(3): exposures[FORMS[form]]+=int(np.sum(flags[:,i]&(renders[:,i]==form)))
    assert sum(exposures.values())==40000
    for i,t in enumerate(teacher):
        if t['contract']=='partial': assert not flags[:,i].any()
    roots=(UB25,UB26,UB27,UB28,UB29,UB30,UB31,UB32,UB33,UB34,UB35,UB36,UB37,UB38,UB39)
    oldseeds={r['seed'] for root in roots for r in rows(root/'FAMILIES.jsonl')}
    assert not oldseeds&{r['seed'] for r in families}
    oldgraphs={canonical_sha(r['edges']) for root in (UB37,UB38,UB39) for r in rows(root/'PUBLIC-GRAPHS.jsonl')}
    assert not oldgraphs&{canonical_sha(r['edges']) for r in fresh}
    assert len(fresh)==120 and len(families)==60 and len(history)==len(ht)==720
    for row,target in zip(fresh,truth):
        def choose(current):
            outgoing=[j for j,e in enumerate(row['edges']) if e['source']==current]
            assert len(outgoing)<=1; return outgoing[0] if outgoing else 12
        p=execute_world(row,choose); assert p['valid'] and p['selected_candidate']==target['correct_candidate']
    for row,t,forms in zip(history,ht,syntax):
        assert old_oracle().solve(row)==(t['label'],t['oracle_trace'])
        assert Counter(forms)=={a:4 for a in FORMS}
    critical=language().render(1,0,'contains')['text']; reverse=language().render(0,1,'contains')['text']
    assert sum(r['text']==critical for r in rows(UB28/'contains-TEXTS.jsonl'))==0
    assert any(r['text']==critical for r in texts['contains']) and any(r['text']==reverse for r in texts['contains'])
    return dict(status='PASS_BEFORE_TRAINING',TRAIN_roots=800,TRAIN_families=200,TRAIN_teacher_states=1600,
        eligible_complete_STOP_roots=200,derived_TRAIN_cases=200,terminal_menus_replaced_per_epoch=200,
        epochs=200,updates_per_arm=2600,root_exposures_per_arm=160000,decision_exposures_per_arm=320000,
        positive_edge_exposures_unchanged=240000,total_STOP_exposures=80000,replaced_STOP_exposures=40000,
        retained_original_STOP_exposures=40000,replaced_STOP_by_form=dict(exposures),
        partial_record_cases_unchanged=True,all_original_teacher_targets_and_graph_labels_preserved=True,
        only_terminal_decision_menu_changes=True,no_applicability_or_role_labels=True,
        original_scaler_initial_root_and_render_schedule_preserved=True,
        fresh_families=60,fresh_worlds=120,prior_family_seed_matches=0,historical_families=180,historical_roots=720,
        prior_full_graph_matches=0,
        catalog_contexts_per_form=len(texts['original']),old_catalog_prefix_exact=True,
        critical_negative_packet_now_taught=True,positive_reversed_packet_retained=True,
        protected_evaluation_opened=False)
