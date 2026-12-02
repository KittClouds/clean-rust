"""Frozen independent semantic, projection, strict evidence and matched-pair audit."""
from collections import Counter,defaultdict
from util import *
from semantic_mapping import SEMANTIC_FIELDS,semantic_key
from release import frozen
from input_adapter import source_carrier

def intervals(p):return {tuple(v) for v in p['evidence_intervals']}
def mappings(items):return sorted({hashed(m) for m in items})

def validate(reference,row):
    assert set(reference)=={'id','lane','kind','semantic_resolution','bank_admission','propositions','constituents','review_reasons',
        'competing_interpretations','current_observation','goal_constraints','offered_menu','partial_admission_forbidden','inference_not_licensed'}
    assert reference['bank_admission'] in ('ADMIT','REVIEW')
    if reference['bank_admission']=='REVIEW':assert reference['current_observation'] is None
    base=row['source_span']['start'];end=row['source_span']['end']
    fields=set(SEMANTIC_FIELDS)|{'slot_mapping','current_observation_admissible','bank_admission','abi_limitation','review_reasons','evidence_intervals'}
    for p in reference['propositions']:
        assert set(p)==fields and p['polarity'] in ('POSITIVE','NEGATIVE','UNSPECIFIED')
        assert p['literal'] is None or type(p['literal']) is int
        assert isinstance(p['arguments'],dict) and p['evidence_intervals']
        for a,z in p['evidence_intervals']:assert type(a) is int and type(z) is int and base<=a<z<=end
        m=p['slot_mapping']
        if m is not None:assert row['schema']['world']['slots'][m['index']]==m['slot'] and m['operator'] in ('eq','ne')
    for c in reference['constituents']:
        assert set(c)=={'index','text','span','proposition_index','accounted','bank_admission'}
        a,z=c['span'];assert base<=a<z<=end and row['text'][a-base:z-base]==c['text']
        assert 0<=c['proposition_index']<len(reference['propositions'])

def case(got,ref,row):
    view=got['semantic_view'];ps={semantic_key(p):p for p in view['propositions']};wanted={semantic_key(p):p for p in ref['propositions']}
    common=ps.keys()&wanted.keys();semantic=ps.keys()==wanted.keys()
    strict=sum(intervals(ps[k])==intervals(wanted[k]) for k in common)
    covered=sum(semantic_key(ref['propositions'][c['proposition_index']]) in common and
        tuple(c['span']) in intervals(ps[semantic_key(ref['propositions'][c['proposition_index']])]) for c in ref['constituents'])
    evidence=semantic and strict==len(wanted) and got['evidence_valid'] and covered==len(ref['constituents'])
    projection=(view['bank_admission']==ref['bank_admission'] and view['current_observation']==ref['current_observation'] and
        mappings(view['goal_constraints'])==mappings(ref['goal_constraints']) and view['offered_menu']==ref['offered_menu'])
    resolution=view['semantic_resolution']==ref['semantic_resolution']
    exact=semantic and evidence and projection and resolution
    c=Counter(cases=1,expected_propositions=len(wanted),extracted_propositions=len(ps),joint_true_positive=len(common),
        expected_constituents=len(ref['constituents']),strict_constituents_recovered=covered,
        strict_evidence_propositions=strict,semantic_exact=int(semantic),strict_evidence_exact=int(evidence),
        projection_exact=int(projection),resolution_exact=int(resolution),exact=int(exact),
        admitted=int(view['bank_admission']=='ADMIT'),expected_supported=int(ref['bank_admission']=='ADMIT'),
        supported_exact=int(exact and ref['bank_admission']=='ADMIT'),
        wrong_admission=int(view['bank_admission']=='ADMIT' and not projection),
        unsupported_false_admission=int(view['bank_admission']=='ADMIT' and ref['bank_admission']=='REVIEW'),
        wrong_semantic_extraction=int(got['status']=='EXTRACTED' and not semantic),
        bank_admission_exact=int(view['bank_admission']==ref['bank_admission']),
        current_observation_exact=int(view['current_observation']==ref['current_observation']),
        goals_exact=int(mappings(view['goal_constraints'])==mappings(ref['goal_constraints'])),
        menu_exact=int(view['offered_menu']==ref['offered_menu']),evidence_valid=int(got['evidence_valid']))
    for field in SEMANTIC_FIELDS:
        c[field+'_set_exact']=int({hashed(p[field]) for p in ps.values()}=={hashed(p[field]) for p in wanted.values()})
    c['slot_mapping_set_exact']=int({hashed(p['slot_mapping']) for p in ps.values()}=={hashed(p['slot_mapping']) for p in wanted.values()})
    traces=[got.get('trace',{})]+[v.get('trace',{}) for v in got.get('constituents',[])]
    for trace in traces:
        c['legacy_success_reviewed']+=int(trace.get('legacy_success_reviewed',False))
        c['successful_proposal_overridden']+=int(trace.get('proposal_overridden',False))
        c['NLI_certificate_disagreement']+=int(trace.get('certificate',{}).get('status')=='EXTRACTED' and
            'challenge' in trace and not trace['challenge']['agrees_with_certificate'])
    confusions=[]
    for p in ps.values():
        for expected in wanted.values():
            if p['predicate']!=expected['predicate'] and all(p[f]==expected[f] for f in SEMANTIC_FIELDS if f!='predicate'):
                confusions.append((expected['predicate'],p['predicate']))
    return dict(id=got['id'],exact=bool(exact),counts=dict(c),issues=got['issues']),confusions

def score(destination,reference_path,group_path):
    selected=frozen();root=PACKAGE/destination;commit=read(root/'PREDICTION-COMMIT.json')
    assert not commit['references_loaded'] and commit['sources_unchanged_during_run']
    rows={r['id']:source_carrier(r) for r in lines(root/'INPUTS.jsonl')};refs={r['id']:r for r in lines(reference_path)}
    assert set(rows)==set(refs) and len(rows)==128
    for id,r in refs.items():validate(r,rows[id])
    groups=list(lines(group_path));assert len(groups)==64
    members=[id for g in groups for id in g['members']];assert len(members)==len(set(members))==len(rows) and set(members)==set(rows)
    categories={id:g['category'] for g in groups for id in g['members']};summary={}
    for provider in selected['providers']:
        path=root/(provider+'-RESULTS.jsonl');assert sha(path)==commit['output_hashes'][path.name]
        predictions={r['id']:r for r in lines(path)};assert list(predictions)==commit['ordered_ids']
        totals=Counter();slices=defaultdict(Counter);confusions=Counter();scores=[];byid={}
        for id,got in predictions.items():
            r,wrong=case(got,refs[id],rows[id]);scores.append(r);byid[id]=r;c=r['counts'];totals.update(c);confusions.update(wrong)
            for label in ('lane:'+refs[id]['lane'],'kind:'+refs[id]['kind'],'contrast:'+categories[id]):slices[label].update(c)
        pairs=[]
        for g in groups:
            a,b=g['members'];va=predictions[a]['semantic_view'];vb=predictions[b]['semantic_view']
            def coord(v,k):
                if k=='propositions':return sorted(semantic_key(p) for p in v[k])
                if k=='goal_constraints':return mappings(v[k])
                return v.get(k,'UNREPRESENTED')
            changed=[k for k in g['expected_changed_coordinates'] if coord(va,k)!=coord(vb,k)]
            pairs.append(dict(id=g['id'],members=g['members'],category=g['category'],
                both_exact=byid[a]['exact'] and byid[b]['exact'],
                both_semantic_exact=bool(byid[a]['counts']['semantic_exact'] and byid[b]['counts']['semantic_exact']),
                expected_changes_expressed=len(changed)==len(g['expected_changed_coordinates']),changed_coordinates=changed))
        tp=totals['joint_true_positive'];ex=totals['extracted_propositions'];expected=totals['expected_propositions']
        metric=dict(totals=dict(totals),slices={k:dict(v) for k,v in slices.items()},
            conditional_precision=tp/max(1,ex),acquisition_recall=tp/max(1,expected),micro_F1=2*tp/max(1,ex+expected),
            matched_pairs=dict(total=len(pairs),both_exact=sum(p['both_exact'] for p in pairs),
                both_semantic_exact=sum(p['both_semantic_exact'] for p in pairs),
                expected_changes_expressed=sum(p['expected_changes_expressed'] for p in pairs)),
            predicate_confusions=[dict(expected=a,predicted=b,count=n) for (a,b),n in confusions.items()],
            evidence_policy='Strict exact authored extents; no postprediction tolerance or substring acceptance',
            independent_agent_adjudication=True,independent_human=False,source_catalogues=32,
            not_independent_iid_cases=True,no_general_language_qualification=True)
        jsonl(root/(provider+'-SCORES.jsonl'),scores);jsonl(root/(provider+'-PAIR-SCORES.jsonl'),pairs)
        write(root/(provider+'-METRICS.json'),metric);summary[provider]=metric
    write(root/'SUMMARY.json',dict(providers=summary,reference_path=str(reference_path),reference_sha256=sha(reference_path),
        group_path=str(group_path),group_sha256=sha(group_path),independent_agent_adjudication=True,
        frozen_scorer_sha256=sha(SOURCE/'independent_score.py'),post_input_repairs=0))
    print({p:m['totals'] for p,m in summary.items()},flush=True)

if __name__=='__main__':score(*sys.argv[1:])
