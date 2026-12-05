"""Post-commit crossed score diagnostics; never count these as graph-world roots."""
import re
from collections import defaultdict
import numpy as np
from common import *
from score import committed,summary
from surfaces import CELLS

def probe_metrics():
    committed();public=list(rows(OUT/'PROBE-PUBLIC.jsonl'));outputs=list(rows(OUT/'PROBE-SCORES.jsonl'))
    oracle={r['probe_id']:r for r in rows(OUT/'PROBE-ORACLE.jsonl')};byid={r['probe_id']:r for r in outputs}
    raw=np.load(OUT/'PROBE-RAW-FEATURES.npy',mmap_mode='r');scaled=np.load(OUT/'PROBE-SCALED-FEATURES.npy',mmap_mode='r')
    features=np.load(OUT/'FEATURES.npy',mmap_mode='r');scaler=np.load(OUT/'SELECTOR-SCALER.npz')
    worlds={(r['surface'],r['condition'],r['case_id']):r for r in rows(OUT/'REQUESTS.jsonl') if r['domain']=='FRESH' and r['initial']}
    matched_identity=0;groups=defaultdict(dict)
    for i,row in enumerate(public):
        result=byid[row['probe_id']];assert result['probe_id']==outputs[i]['probe_id']
        assert np.array_equal(raw[i].view(np.uint32),features[row['feature_id']].view(np.uint32))
        expected_scaled=(raw[i]-scaler['mean'])/scaler['std']
        assert np.array_equal(scaled[i].view(np.uint32),expected_scaled.view(np.uint32))
        q=int(re.fullmatch(r'Which premise gives the immediate container of Entity(\d+)\? The goal is Entity1\.',row['question']).group(1))
        patterns=((r'Entity(\d+) is immediately inside Entity(\d+)\.',False),
                  (r'Entity(\d+) immediately contains Entity(\d+)\.',True),
                  (r'Entity(\d+) is immediately contained by Entity(\d+)\.',False))
        matches=[(re.fullmatch(p,row['fact']),reverse) for p,reverse in patterns]
        match,reverse=next((m,r) for m,r in matches if m is not None);a,b=map(int,match.groups());child=b if reverse else a
        assert oracle[row['probe_id']]['expected_local_applicability']==(q==child)
        assert oracle[row['probe_id']]['not_a_world']
        assert result['score_minus_STOP']==result['premise_score']-result['STOP_score']
        groups[row['family_id'],row['condition']][row['cell']]=result
        if row['cell'] in ('Q0_P0','Q80_P80'):
            surface='A' if row['cell']=='Q0_P0' else 'U';world=worlds[surface,row['condition'],row['case_id']]
            assert world['feature_ids'][row['head_slot']]==row['feature_id']
            assert world['scores'][row['head_slot']]==result['premise_score'];matched_identity+=1
    cells={}
    for condition in CONDITIONS:
        for cell in CELLS:
            rs=[r for r in outputs if r['condition']==condition and r['cell']==cell]
            cells[condition+'|'+cell]=dict(occurrences=len(rs),score_above_STOP=sum(r['score_minus_STOP']>0 for r in rs),
                premise_scores=summary([r['premise_score'] for r in rs]),STOP_differences=summary([r['score_minus_STOP'] for r in rs]))
    details=[]
    for (family,condition),rs in sorted(groups.items()):
        s={k:v['premise_score'] for k,v in rs.items()};assert set(s)==set(CELLS)
        e0=s['Q0_P0']-s['Q80_P0'];e80=s['Q80_P80']-s['Q0_P80']
        details.append(dict(family_id=family,condition=condition,P0_question_alignment_effect=e0,P80_question_alignment_effect=e80,
            question_binding_contrast=.5*(e0+e80),P0_preference_under_Q80=s['Q80_P0']-s['Q80_P80'],
            mismatched_P0_above_STOP_and_matched_P80_not=rs['Q80_P0']['score_minus_STOP']>0 and rs['Q80_P80']['score_minus_STOP']<=0))
    effects={};families=sorted({r['family_id'] for r in details})
    rng=np.random.default_rng(read(OUT/'DESIGN-FREEZE.json')['statistics']['seed']);samples=rng.integers(0,60,(5000,60))
    for effect in ('P0_question_alignment_effect','P80_question_alignment_effect','question_binding_contrast','P0_preference_under_Q80'):
        means=np.array([np.mean([r[effect] for r in details if r['family_id']==family]) for family in families])
        boot=means[samples].mean(1)
        effects[effect]=dict(family_mean=float(means.mean()),family_cluster_bootstrap_95=list(map(float,np.quantile(boot,[.025,.975]))),
            family_values=means.tolist(),description='Grammar averaged within family before whole-family resampling')
    return dict(identity='FF-UB-47-SCORE-ONLY-CROSSED-PROBES',occurrences=len(outputs),independent_families=60,
        complete_world_accuracy_claimed=False,matched_world_score_identity_checks=matched_identity,cells=cells,
        fixed_P0_preference_pattern_by_grammar={c:sum(r['mismatched_P0_above_STOP_and_matched_P80_not'] for r in details if r['condition']==c) for c in CONDITIONS},
        family_level_effects=effects,threshold='Existing frozen learned STOP only;no tuning',protected_evaluation_opened=False),details
