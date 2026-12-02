"""Freeze a new task and identical-local-input opposite-target pairs."""
import ast
import shutil
from collections import Counter
import numpy as np
from common import *
from graphs import generate,oracle,test

def catalog(worlds):
    pairs=[]; lookup={}; ids=[]
    for row in worlds:
        rr=[]
        for pid in row['initial_candidate_ids']:
            e=row['edges'][pid]; pair=(e['source'],e['destination'])
            if pair not in lookup: lookup[pair]=len(pairs); pairs.append(pair)
            rr.append(lookup[pair])
        ids.append(rr)
    language=frozen('language',UB26)
    texts={a:[language.render(x,y,a) for x,y in pairs] for a in ARMS}
    for a in ARMS: assert [language.parse(r['fact']) for r in texts[a]]==pairs
    return texts,np.array(ids,np.int32)

def audit(worlds,truth,families,texts,ids):
    assert len(worlds)==120 and len(families)==60 and ids.shape==(120,2)
    assert not {f['seed'] for f in families}&{r['seed'] for root in (UB25,UB26,UB27,UB28,UB29) for r in rows(root/'FAMILIES.jsonl')}
    pairs=[]
    for i in range(0,len(worlds),2):
        a,b=worlds[i:i+2]; ta,tb=truth[i:i+2]
        assert a['family_id']==b['family_id'] and a['current']==b['current']==0 and a['goal']==b['goal']==1
        assert a['names']==b['names'] and a['vertices']==b['vertices']
        assert a['edges'][:2]==b['edges'][:2] and np.array_equal(ids[i],ids[i+1])
        changed=[j for j in range(12) if a['edges'][j]!=b['edges'][j]]
        assert len(changed)==2 and all(j>=2 for j in changed)
        assert [ta['correct_initial_candidate'],tb['correct_initial_candidate']]==[0,1]
        assert oracle(a)['correct_initial_candidate']==0 and oracle(b)['correct_initial_candidate']==1
        assert Counter(e['source'] for e in a['edges'])[0]==2
        for arm in ARMS:
            first=[texts[arm][j]['text'] for j in ids[i]]; second=[texts[arm][j]['text'] for j in ids[i+1]]
            assert first==second
        pairs.append(dict(family_id=a['family_id'],world_indices=[i,i+1],changed_downstream_ids=changed,
            current=0,goal=1,initial_candidate_ids=[0,1],local_texts_equal_all_forms=True,
            correct_first_step_flips=True))
    return dict(status='PASS_BEFORE_INFERENCE',families=60,worlds=120,families_per_depth=20,
        goal_path_depths=[3,4,5],graph_edges=12,vertices=40,initial_choices=2,
        two_downstream_edges_changed_per_pair=True,identical_ordered_local_inputs=True,
        opposite_unique_goal_reaching_choices=True,unique_candidate_local_texts_per_form=len(texts['original']),
        prior_family_seed_overlap=0,tests=test(),pairs=pairs,protected_evaluation_opened=False)

def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists(); verify_parent()
    worlds,truth,families=generate(); texts,ids=catalog(worlds); checks=audit(worlds,truth,families,texts,ids)
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for n,r in (('PUBLIC-GRAPHS.jsonl',worlds),('EVAL-ORACLE.jsonl',truth),('FAMILIES.jsonl',families)):
        jsonl(OUT/n,r)
    for a in ARMS: jsonl(OUT/(a+'-TEXTS.jsonl'),texts[a])
    save_npy(OUT/'LOCAL-FEATURE-IDS.npy',ids)
    shutil.copy2(UB28/'TEACHING-head.pt',OUT/'SELECTOR-head.pt')
    shutil.copy2(UB28/'SELECTOR-SCALER.npz',OUT/'SELECTOR-SCALER.npz')
    write(OUT/'LOCAL-VIEW-AUDIT.json',checks)
    write(OUT/'TASK-CONTRACT.json',dict(identity='DIRECTED-REACHABILITY-FORK-v1',prospective=True,
        graph='Fully observed finite directed acyclic graph;multiple outgoing edges allowed;source0 and goal1 fixed',
        endpoint='Choose the unique initial outgoing edge whose destination has a directed path to the goal',
        native_STOP='Retained as a recorded legacy selector output;STOP is incorrect here because both edges exist and one reaches the goal',
        old_contract='FUNCTIONAL-STRICT-CONTAINMENT-v1 remains unchanged and excludes these forks',
        language_projection='For this visibility instrument only,each directed edge is projected through the existing controlled inside/contains/contained-by ABI. These are explicit edge aliases for a new task,not physical containment assertions or a silent redefinition of old rows.',
        local_question='Exact UB28 historical current/goal question retained to avoid a new-language confound. Both initial edges answer the old local-validity question;the new reachability endpoint needs omitted downstream evidence.',
        executor='No old or new multi-step executor is run. The old executor source is vendored only for frozen Selector import compatibility and hash-verified unchanged.',
        oracle='Independent directed BFS supplies scoring labels and witness paths only;never used to choose the neural output',
        inference_boundary='Only two initial local feature IDs,their ordered candidate scores,and frozen STOP reach prediction;full graphs and path witnesses excluded',
        protected_evaluation_opened=False))
    write(OUT/'MODEL-FREEZE.json',dict(artifacts={n:sha(OUT/n) for n in ('SELECTOR-head.pt','SELECTOR-SCALER.npz')},
        parent=UB28_MANIFEST,executor_sha256=sha(HERE/'executor.py'),training_updates=0))
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-30',status='FROZEN_BEFORE_INFERENCE',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parents=dict(UB28=UB28_MANIFEST,UB29=UB29_MANIFEST),model_revision=REVISION,
        primary='Original wording first-step paired correctness,choice changes and exact score equality;contains/passive are fixed supported-form controls',
        population='60 independent pairs/120 worlds,20 pairs at each goal-path depth3,4,5. A first branch reaches goal in world0,second in world1;only two downstream destinations swap.',
        feature_boundary='Frozen UB28 local Q768+premise768,exact scaler/head/STOP. Local candidates,current,goal,coordinates and order byte-identical across each pair. No full graph,branch witness,world ID,label,or downstream relation enters scorer.',
        decision_rules='Report native argmax among two scores plus frozen STOP,and forced two-candidate argmax as a diagnostic;deterministic first-ID tie rule',
        expected_bound='A deterministic local-input-only policy has0/60 both-correct pairs and at most50% per-world accuracy on the balanced panel. Equality is a mechanical instrument check,not a newly discovered neural limitation.',
        primary_attribution='The label-changing dependency is absent from this scoring interface,not demonstrated lost inside UltraBERT or ignored by this head. Full-graph BFS is the scorer-only100% ceiling.',
        replay='Regenerate graphs/labels,input equality and exact-byte caches;independent transitive-closure oracle;fresh feature samples;all scores and choices;independent equivalence-class ceiling',
        replay_tolerances=dict(features_absolute=1e-4,scores_absolute=1e-6,within_pair_input_and_score_difference=0),
        training_updates=0,protected_evaluation_opened=False))
    print('DESIGN_FROZEN',len(worlds),'worlds',len(families),'pairs',len(texts['original']),'unique local inputs/form',flush=True)

if __name__=='__main__': main()
