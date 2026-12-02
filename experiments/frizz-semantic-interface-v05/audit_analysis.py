"""Post-contact accounting only. Never feeds references or failures into inference."""
import sys
from collections import Counter
from common import *

def analyze(inputs,references,root,groups=None):
    ins={r['case_id']:r for r in lines(inputs)};refs={r['case_id']:r for r in lines(references)}
    outputs={r['case_id']:r for r in lines(root/'RESULTS.jsonl')};scores={r['case_id']:r for r in lines(root/'SCORES.jsonl')}
    assert set(ins)==set(refs)==set(outputs)==set(scores)
    failures=[];first=Counter();categories=Counter();relations=Counter()
    for cid,s in scores.items():
        c=outputs[cid]['compiler']
        for n in c.get('document',{}).get('nodes',[]):categories[n['disposition']]+=1
        for r in c.get('document',{}).get('relations',[]):relations[r['kind']]+=1
        if s['operational_correct'] or s['boundary_correct']:continue
        issue=c['issues'][0] if c['issues'] else 'INCORRECT_ADMISSION_OR_DECISION'
        family='SOURCE_SCOPE' if any(w in issue for w in ('SOURCE','DOCUMENT','QUOTATION','CORRECTION')) else 'BINDING' if 'REFERENCE' in issue or 'BINDING' in issue else 'AUTHORITY' if 'AUTHORITY' in issue else 'CLAUSE_OR_LITERAL' if 'CLAUSE' in issue or 'LITERAL' in issue else 'OTHER'
        first[family]+=1
        failures.append(dict(case_id=cid,first_failure=family,issue=issue,input=ins[cid],reference=refs[cid],score=s,output=outputs[cid]))
    jsonl(root/'FAILURES.jsonl',failures)
    paired=[]
    if groups:
        for group in lines(groups):
            members=group.get('members',group.get('case_ids',[]));assert members and all(k in scores for k in members)
            all_correct=all(scores[k]['operational_correct'] if refs[k].get('frame') is not None else scores[k]['boundary_correct'] for k in members)
            paired.append(dict(group=group,all_members_correct=all_correct))
        jsonl(root/'GROUP-SCORES.jsonl',paired)
    write(root/'ANALYSIS.json',dict(failures=len(failures),first_failure_counts=dict(first),first_failure_not_all_defects=True,
        source_dispositions=dict(categories),source_relations=dict(relations),groups=len(paired),all_members_correct=sum(r['all_members_correct'] for r in paired),
        no_repairs_or_procedure_selection_from_this_analysis=True))

if __name__=='__main__':analyze(Path(sys.argv[1]),Path(sys.argv[2]),PACKAGE/sys.argv[3],Path(sys.argv[4]) if len(sys.argv)>4 else None)
