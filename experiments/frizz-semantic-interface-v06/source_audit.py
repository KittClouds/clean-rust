"""Frozen, coverage-aware comparison with authored source certificates."""
from collections import Counter
from common import *

# Compound roles compare separate context coordinates, never an arbitrary label.
EXPECTED={
 'current':dict(role='CURRENT_ASSERTION'), 'historical':dict(role='HISTORICAL_ASSERTION'),
 'quoted':dict(role='QUOTED_MATERIAL'), 'hypothetical':dict(role='CONTEXT_NONOPERATIVE'),
 'reported':dict(role='REPORTED_CLAIM'), 'superseded':dict(role='SUPERSEDED_SOURCE'),
 'correction':dict(role='CORRECTION'), 'goal':dict(role='GOAL'),
 'offered-actions':dict(role='OFFERED_ACTION'), 'unknown':dict(role='CURRENT_ASSERTION',knowledge='UNKNOWN'),
 'historical-quoted':dict(temporal='HISTORICAL',assertion_mode='QUOTED'),
 'adoption':dict(temporal='CURRENT',assertion_mode='DIRECT'),
 'current-ambiguous':dict(role='AMBIGUOUS_OR_UNSUPPORTED'), 'unsupported-goal':dict(role='GOAL')}

def overlap(span,interval):return span['start']<interval[1] and span['end']>interval[0]
def conforms(node,expected):
    return all((node.get(key) if key in ('role','knowledge') else node.get('context',{}).get(key))==v for key,v in expected.items())

def audit(inp,refs,root):
    ins={r['case_id']:r for r in lines(inp)};outs={r['case_id']:r for r in lines(root/'RESULTS.jsonl')}
    total=Counter();rows=[]
    for r in lines(refs):
        cid=r['case_id'];text=ins[cid]['envelope']['text'];c=outs[cid]['compiler'];doc=c.get('document',{})
        nodes=doc.get('nodes',[]);claims=doc.get('claims',[]);counts=Counter();blocks=[]
        for cert in r['annotations']['source_scope_certificates']:
            counts['reference_blocks']+=1;raw=cert['scope'];interval=cert['body_span']
            assert 0<=interval[0]<=interval[1]<=len(text),'REFERENCE_BODY_SPAN_ABI'
            hit=[n for n in nodes if n.get('kind')!='HEADER' and overlap(n['content_span'],interval)]
            counts['represented_blocks']+=bool(hit)
            expected=EXPECTED.get(raw)
            correct=bool(hit and expected and all(conforms(n,expected) for n in hit))
            counts['comparable_blocks']+=expected is not None
            counts['represented_comparable_blocks']+=bool(hit and expected)
            counts['correct_source_blocks']+=correct
            blocks.append(dict(source_id=cert['source_id'],scope=raw,nodes=[n['id'] for n in hit],comparable=expected is not None,correct=correct))
            for claim in cert['claims']:
                a,b=claim['source_span'];assert text[a:b]==claim['quote'],'REFERENCE_CLAIM_SPAN_ABI'
                counts['reference_claims']+=1
                candidates=[p for p in claims if overlap(p['source_span'],[a,b]) and p['slot']==claim['slot']]
                counts['represented_claims']+=bool(candidates)
                value=any(p['value']==claim['value'] and p['epistemic_status'].casefold()==claim['epistemic'] and
                    (not claim.get('subject') or p['subject']==claim['subject']) for p in candidates)
                counts['claim_value_epistemic_binding_correct']+=value
        total.update(counts);rows.append(dict(case_id=cid,counts=dict(counts),blocks=blocks,admitted=c['typed_frame'] is not None))
    jsonl(root/'SOURCE-AUDIT.jsonl',rows)
    write(root/'SOURCE-METRICS.json',dict(totals=dict(total),scope_mapping=EXPECTED,
        coverage_policy='Unrepresented spans remain in reference support; report represented accuracy separately. source-control is not mapped to a fact role.',
        authorship='Chief agent-authored intent, no independent human semantic reviewer',model_confidence_not_authority=True,
        spans='Unicode codepoint offsets, end-exclusive; overlapping body spans; no normalization',post_audit_fit=False))
    print(read(root/'SOURCE-METRICS.json')['totals'],flush=True)

if __name__=='__main__':audit(Path(sys.argv[1]),Path(sys.argv[2]),PACKAGE/sys.argv[3])
