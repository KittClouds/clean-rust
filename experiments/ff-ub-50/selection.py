"""Tokenizer-only exact alias selection, no encoder or head contact."""
import re
from common import *
from surfaces import packet,signature

def select(tokenizer):
    known=set()
    for root in (UB49,UB48):
        for name in ('EVAL-CATALOG.jsonl','TRAIN-CATALOG.jsonl'):
            if (root/name).exists():
                for r in rows(root/name):known.update(map(int,re.findall(r'Entity(\d+)',r['text'])))
    base=[signature(tokenizer,packet(17,16,f,d)) for f in FORMS for d in ('IN','OUT')]
    def rank(alias,role):
        changed=[signature(tokenizer,packet(alias if role=='C' else 17,alias if role=='N' else 16,f,d)) for f in FORMS for d in ('IN','OUT')]
        return dict(alias=alias,signature_mismatches=sum(a['signature']!=b['signature'] for a,b in zip(base,changed)),
            total_length_difference=sum(abs(a['length']-b['length']) for a,b in zip(base,changed)),signatures=[p['signature'] for p in changed])
    current_ranks=[rank(a,'C') for a in range(2,40) if a not in (9,16,17)]
    current_matches=sorted((r for r in current_ranks if r['signature_mismatches']==0),key=lambda r:(abs(r['alias']-17),r['alias']))[:2]
    assert len(current_matches)==2,'INSUFFICIENT_CURRENT_TOKEN_MATCHES'
    currents=[17,0,9,80,90]+[r['alias'] for r in current_matches]
    neighbor_ranks=[rank(a,'N') for a in range(2,40) if a not in set(currents)|{16}]
    neighbor_matches=sorted((r for r in neighbor_ranks if r['signature_mismatches']==0),key=lambda r:(abs(r['alias']-16),r['alias']))[:2]
    unseen_ranks=[rank(a,'N') for a in range(82,120) if a not in known and a not in currents]
    unseen_matches=sorted((r for r in unseen_ranks if r['signature_mismatches']==0),key=lambda r:(abs(r['alias']-96),r['alias']))[:1]
    unseen_changed=sorted((r for r in unseen_ranks if r['signature_mismatches']>0),
        key=lambda r:(r['signature_mismatches'],r['total_length_difference'],abs(r['alias']-96),r['alias']))[:1]
    assert len(neighbor_matches)==2 and len(unseen_matches)==len(unseen_changed)==1,'INSUFFICIENT_NEIGHBOR_STRATA'
    neighbors=[16]+[r['alias'] for r in neighbor_matches+unseen_matches+unseen_changed]
    assert not set(currents)&set(neighbors)
    reserved=[a for a in range(2,80) if a in known and a not in set(currents)|set(neighbors)][:37]
    assert len(reserved)==37
    return dict(currents=currents,neighbors=neighbors,background_aliases=reserved,third_question_alias=reserved[0],
        exact_matched_currents=[r['alias'] for r in current_matches],exact_matched_familiar_neighbors=[r['alias'] for r in neighbor_matches],
        exact_matched_unseen_neighbor=unseen_matches[0]['alias'],changed_signature_unseen_neighbor=unseen_changed[0]['alias'],
        current_ranks=current_ranks,familiar_neighbor_ranks=neighbor_ranks,unseen_neighbor_ranks=unseen_ranks,
        baseline_signatures=[p['signature'] for p in base],historical_identifier_inventory=sorted(known),
        rule='FixedCurrent17,0,9,80,90 plus2 nearest exact-signature familiar matches to17. Neighbor16 plus2 nearest familiar matches,1 unseen match nearest96,1 unseen minimal-positive-signature change nearest96. Background first37 historically observed2..79 aliases disjoint from all interventions.',
        signature_contract='Six templates:all3 forms x both edge directions;exact total token counts and ordered identifier piece counts',
        model_contact=False,labels_or_scores_used=False)
