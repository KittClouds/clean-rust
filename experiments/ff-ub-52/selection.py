"""Only tokenizer metadata selects neutral Goal strings; never neural values."""
from common import *
from surfaces import packet,signature
EXCLUDED={0,1,9,15,16,17,18,80,90}
def witness_signatures(tokenizer,goal):
    return [signature(tokenizer,packet(17,1,form,direction,q,goal)) for form in FORMS for direction in ('IN','OUT') for q in (17,1)]
def select(tokenizer):
    baseline=witness_signatures(tokenizer,1);rank=[]
    for alias in range(2,128):
        if alias in EXCLUDED:continue
        values=witness_signatures(tokenizer,alias)
        distance=sum(abs(x['length']-y['length'])+sum(abs(a-b) for a,b in zip(x['signature'][1],y['signature'][1])) for x,y in zip(values,baseline))
        exact=all(x['signature']==y['signature'] and x['offsets']==y['offsets'] for x,y in zip(values,baseline))
        rank.append(dict(alias=alias,token_count_distance=distance,exact_token_counts_and_offsets=exact))
    matched=[v for v in rank if v['exact_token_counts_and_offsets']];changed=[v for v in rank if v['token_count_distance']>0]
    assert matched and changed,'NO_NEUTRAL_GOAL_STRATUM_PRECONTACT'
    g0=min(matched,key=lambda r:r['alias'])['alias'];g1=min(changed,key=lambda r:(r['token_count_distance'],r['alias']))['alias']
    return dict(matched_neutral=g0,changed_neutral=g1,candidate_pool=list(range(2,128)),excluded=sorted(EXCLUDED),rank=rank,
        rule='Smallest numeric identifier with exact counts and offsets across12witnesspackets;changed control minimizes positive token-count distance,then numeric identifier. No scores or labels.',
        witness_signatures={str(g):witness_signatures(tokenizer,g) for g in (1,g0,g1)})
