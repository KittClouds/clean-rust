"""Exact semantic sets including missed acquisition, independently supplied refs."""
from collections import Counter,defaultdict
from util import *
from ancestor import FIELDS
from review import key

def candidates(cs):return [(c['candidate_id'],c['type'],hashed(c['roles'])) for c in cs]
def score(destination,reference_path,independent=False):
    root=PACKAGE/destination;commit=read(root/'PREDICTION-COMMIT.json')
    inputs={r['id']:r for r in lines(root/'INPUTS.jsonl')};refs={r['id']:r for r in lines(reference_path)}
    assert set(refs)==set(inputs),'Reference coverage must be exact'
    total={}
    for provider in commit['providers']:
        out=root/(provider+'-RESULTS.jsonl');assert sha(out)==commit['output_hashes'][out.name]
        totals=Counter();slices=defaultdict(Counter);confusions=Counter();rows=[]
        for got in lines(out):
            ref=refs[got['id']];wanted=ref['propositions'];ps=got['propositions'];x={key(p) for p in ps};y={key(p) for p in wanted}
            exact=(got['status']=='EXTRACTED' and x==y and candidates(got.get('candidates',[]))==candidates(ref.get('candidates',[]))) if ref['expected_status']=='EXTRACTED' else got['status']==ref['expected_status']
            admitted=got['status']=='EXTRACTED'
            c=Counter(cases=1,expected_propositions=len(y),extracted_propositions=len(x),joint_true_positive=len(x&y),exact=int(exact),
                admitted=int(admitted),wrong_admission=int(admitted and not exact),unsupported_false_admission=int(admitted and ref['expected_status']!='EXTRACTED'),
                expected_supported=int(ref['expected_status']=='EXTRACTED'),supported_exact=int(exact and ref['expected_status']=='EXTRACTED'))
            for field in FIELDS:c[field+'_exact']=int(admitted and {p[field] for p in ps}=={p[field] for p in wanted})
            for p in ps:
                for expected in wanted:
                    if all(p[f]==expected[f] for f in ('subject','object','value','scope')) and p['predicate']!=expected['predicate']:confusions[(expected['predicate'],p['predicate'])]+=1
            trace=got.get('trace',{})
            c['legacy_success_reviewed']=int(trace.get('legacy_success_reviewed',False))
            c['successful_proposal_overridden']=int(trace.get('proposal_overridden',False))
            c['NLI_certificate_disagreement']=int('challenge' in trace and trace.get('certificate',{}).get('status')=='EXTRACTED' and not trace['challenge']['agrees_with_certificate'])
            totals.update(c);r=inputs[got['id']]
            for label in (r['schema']['world']['lane'],r.get('kind','atomic'),r.get('category','unspecified'),r['family']):slices[label].update(c)
            rows.append(dict(id=got['id'],exact=bool(exact),counts=dict(c),issues=got['issues']))
        tp=totals['joint_true_positive'];ex=totals['extracted_propositions'];expected=totals['expected_propositions']
        metric=dict(totals=dict(totals),slices={k:dict(v) for k,v in slices.items()},conditional_precision=tp/max(1,ex),
            acquisition_recall=tp/max(1,expected),micro_F1=2*tp/max(1,ex+expected),
            predicate_confusions=[dict(expected=a,predicted=b,count=n) for (a,b),n in confusions.items()],independent_agent_adjudication=independent)
        jsonl(root/(provider+'-SCORES.jsonl'),rows);write(root/(provider+'-METRICS.json'),metric);total[provider]=metric
    write(root/'SUMMARY.json',dict(providers=total,reference_path=str(reference_path),reference_sha256=sha(reference_path),independent_agent_adjudication=independent))
    print({p:v['totals'] for p,v in total.items()},flush=True)
if __name__=='__main__':score(sys.argv[1],sys.argv[2],len(sys.argv)>3 and sys.argv[3]=='independent')
