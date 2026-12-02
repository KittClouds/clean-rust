"""Freeze fresh public worlds and label-independent syntax competition."""
import ast
import random
import shutil
from collections import Counter
import numpy as np
from common import *
from worlds import generate,coordinates
from oracle import solve,validate
from executor import execute,verify_proof

def assignments(public):
    result=[]
    for row in public:
        # No question, current, goal, completeness, oracle, depth or target enters this rule.
        seed=stable([NAMESPACE,'syntax',canonical_sha(dict(names=row['names'],facts=row['facts']))])
        forms=[0]*4+[1]*4+[2]*4; random.Random(seed).shuffle(forms); result.append(forms)
    return np.asarray(result,np.int8)

def population():
    public,targets,families=generate(); truth=[]
    for wi,(r,t) in enumerate(zip(public,targets)):
        label,trace=solve(r); assert label==t['expected_label']
        assert sum(not s['stop'] for s in trace)==t['depth']
        truth.append({**t,'world_index':wi,'label':label,'oracle_trace':trace})
    return public,truth,families

def catalog(public):
    ids=np.full((len(public),40,12),-1,np.int32); pairs=[]; lookup={}
    for wi,r in enumerate(public):
        for current in range(40):
            if current==r['goal']: continue
            frame=coordinates(r,current)
            for j,f in enumerate(r['facts']):
                pair=(int(frame[f['child']][6:]),int(frame[f['parent']][6:]))
                if pair not in lookup: lookup[pair]=len(pairs); pairs.append(pair)
                ids[wi,current,j]=lookup[pair]
    language=frozen('language',UB26); texts={a:[language.render(x,y,a) for x,y in pairs] for a in ARMS}
    for a in ARMS: assert [language.parse(t['fact']) for t in texts[a]]==pairs
    return texts,ids

def audit(public,truth,families,texts,ids,syntax):
    assert len(public)==720 and len(families)==180 and syntax.shape==(720,12)
    assert all(Counter(map(int,v))=={0:4,1:4,2:4} for v in syntax)
    byfamily={}
    for row,assignment in zip(public,syntax):
        f=row['family_id']; value=assignment.tolist()
        if f in byfamily: assert value==byfamily[f]
        else: byfamily[f]=value
    priorfamilies=[r for root in (UB25,UB26,UB27,UB28) for r in rows(root/'FAMILIES.jsonl')]
    assert not {f['seed'] for f in families}&{f['seed'] for f in priorfamilies}
    oldworlds={canonical_sha({k:r[k] for k in ('facts','start','goal','complete')})
        for root in (UB25,UB26,UB28) for r in rows(root/'PUBLIC.jsonl')}
    assert not oldworlds&{canonical_sha({k:r[k] for k in ('facts','start','goal','complete')}) for r in public}
    for row,t in zip(public,truth):
        succ=validate(row); result=execute(row,lambda c:succ[c][1] if c in succ else 12)
        assert result['label']==t['label'] and verify_proof(row,result)
        assert execute(row,lambda c:12)['label']==3
        # Syntax cannot change when a public question or closure flag changes.
        modified={**row,'start':row['goal'],'goal':row['start'],'complete':[not x for x in row['complete']]}
        assert np.array_equal(assignments([modified])[0],syntax[t['world_index']])
    return dict(status='PASS_BEFORE_INFERENCE',roots=720,families=180,depths=[3,4,5],families_per_depth=60,
        candidates=12,entities=40,forms_per_mixed_menu=dict(original=4,contains=4,passive=4),
        unique_mixed_assignments=len({tuple(v) for v in byfamily.values()}),all_siblings_share_syntax=True,
        syntax_independent_of_query_contract_and_oracle=True,prior_seed_and_full_world_matches=0,
        exhaustive_public_currents_per_root=39,unique_local_contexts=len(texts['original']),
        oracle_executor_agreement=720,protected_evaluation_opened=False)

def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists(); verify_parent()
    for n in ('oracle.py','executor.py'): assert sha(HERE/n)==sha(UB25/'source'/n)
    public,truth,families=population(); texts,ids=catalog(public); syntax=assignments(public)
    checks=audit(public,truth,families,texts,ids,syntax)
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for n,r in (('PUBLIC.jsonl',public),('EVAL-ORACLE.jsonl',truth),('FAMILIES.jsonl',families)):
        jsonl(OUT/n,r)
    for a in ARMS: jsonl(OUT/(a+'-TEXTS.jsonl'),texts[a])
    save_npy(OUT/'STATE-FEATURE-IDS.npy',ids); save_npy(OUT/'SYNTAX-ASSIGNMENTS.npy',syntax)
    shutil.copy2(UB28/'TEACHING-head.pt',OUT/'SELECTOR-head.pt')
    shutil.copy2(UB28/'SELECTOR-SCALER.npz',OUT/'SELECTOR-SCALER.npz')
    write(OUT/'INPUT-AUDIT.json',checks)
    write(OUT/'MODEL-FREEZE.json',dict(parent=UB28_MANIFEST,model_revision=REVISION,
        artifacts={n:sha(OUT/n) for n in ('SELECTOR-head.pt','SELECTOR-SCALER.npz')},
        executor_sha256=sha(HERE/'executor.py'),training_updates=0,backbone_frozen=True))
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-29',status='FROZEN_BEFORE_NEW_INFERENCE',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parents=dict(UB25=UB25_MANIFEST,UB26=UB26_MANIFEST,UB27=UB27_MANIFEST,UB28=UB28_MANIFEST),
        population=checks,model_revision=REVISION,conditions=list(CONDITIONS),
        mixed_assignment='One fixed permutation of four of each trained form per12-fact world,seeded only by visible names and observed fact records. Same assignment persists across questions,closure siblings and all recurrent execution states. No gold-conditioned balancing.',
        inference='Exact frozen UB28 teaching head,scaler,STOP and UB25 executor;all12 candidates scored without masks. Three uniform menus compared to one mixed menu on each world. Commit all logits and rollouts before parsing new EVAL oracle.',
        features='Unchanged pointwise joint question768+premise768 final frozen UltraBERT surface;cache exact texts from UB28. Mixed logits route each candidate to its assigned form;there is no whole-menu encoder or cross-candidate attention.',
        primary='Full-chain success by depth,teacher-forced edges/STOP,first failed choice,valid proofs,paired family differences mixed-minus-each-uniform',
        diagnostics='Mixed gold-vs-chosen syntax confusion;edge and STOP margins grouped by gold form;form/semantic-role score distributions and matched-candidate form score shifts;correct-versus-each-competitor-form margins',
        bootstrap=dict(unit='family',replicates=5000,seed_rule='stable([SEED,key])'),
        limits='All three grammars were taught previously;familiar local contexts may recur. Fresh mixed menu competition is tested,not unseen grammar,branching search,learned transitivity or learned epistemic logic. One predeclared syntax assignment per family;no permutation search.',
        training_updates=0,protected_evaluation_opened=False))
    print('DESIGN_FROZEN',checks,flush=True)

if __name__=='__main__': main()
