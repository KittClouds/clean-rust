"""Bounded, retained model prototypes on opened development text only."""
from common import *
from nli import model
ROLE_LABELS={
    'CURRENT_ASSERTION':'The following statements are current asserted facts.',
    'HISTORICAL_ASSERTION':'The following statements describe an earlier state, not the current world.',
    'REPORTED_CLAIM':'The following statements are reported claims, not confirmed observations.',
    'QUOTED_MATERIAL':'The following statements are quotations or examples, not current facts.',
    'SUPERSEDED_SOURCE':'An earlier source is withdrawn and should no longer count as evidence.',
    'CORRECTION':'The text corrects a previous observation.',
    'GOAL':'The following statements describe the desired outcome, not the current state.',
    'OFFERED_ACTION':'The following statements list the offered candidate actions.',
    'CONTEXT_NONOPERATIVE':'This text is background context and does not assert operational facts.',
    'AMBIGUOUS_OR_UNSUPPORTED':'The text contains uncertain or unclear operational information.'}
def run(dest):
    root=PACKAGE/dest;root.mkdir(parents=True)
    headers=['Current assertions:','Present factual record:','Current source A:','Historical source B:',
        'Quotation for reference only / not a current assertion:','Required outcome:','Decision menu:',
        'Offered candidates, in order: acorn 101; bronze 101.', 'Aster is currently located in blue annex.',
        'Aster does not possess iron key 101.','Aster must have movement authorization.',
        'Aster has not consented to the operation.']
    m=model();out=[]
    for text in headers:
        scores=m.choose(text,list(ROLE_LABELS.values()));out.append(dict(text=text,roles=dict(zip(ROLE_LABELS,scores))))
    facts=['Aster has iron key 101.','Aster does not have iron key 101.','It is unknown whether Aster has iron key 101.',
        'Aster is in blue annex.','Aster is in lower archive.','Aster has consented.','Aster has not consented.',
        'Aster is authorized to move.','Aster is not authorized to move.']
    for text in headers[8:]:out.append(dict(text=text,facts=dict(zip(facts,m.choose(text,facts)))))
    jsonl(root/'NLI.jsonl',out);write(root/'NLI-STATS.json',m.stats());print(out,flush=True)
if __name__=='__main__':run(sys.argv[1])
