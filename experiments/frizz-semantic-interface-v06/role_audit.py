"""Unseen caption constructions, fixed labels; report only, never fit here."""
from common import *
from role_head import classify
from collections import Counter
CASES={
 'CURRENT_ASSERTION':['Observed conditions at present:','The latest direct inspection records:','Facts independently confirmed now:'],
 'HISTORICAL_ASSERTION':['The record from last week:','Archived conditions before the current inspection:'],
 'REPORTED_CLAIM':['An allegation that has not been corroborated:','A witness account not yet accepted:'],
 'QUOTED_MATERIAL':['The following passage is cited, not asserted:','A quotation included for illustration only:'],
 'SUPERSEDED_SOURCE':['An invalidated prior record:','The obsolete source has been rescinded:'],
 'CORRECTION':['An amendment to the previous assertion:','Replacement of the earlier mistaken fact:'],
 'GOAL':['End conditions we want to achieve:','Desired completion criteria:','The required final result:'],
 'OFFERED_ACTION':['Operations available for consideration:','Choices presented to the decision engine:','The available action catalogue:'],
 'CONTEXT_NONOPERATIVE':['Ancillary background, not a world observation:','An imagined setting for illustration:'],
 'AMBIGUOUS_OR_UNSUPPORTED':['The referent is not uniquely identifiable:','The author has left the intended meaning unresolved:','An unclear operational statement:']}
if __name__=='__main__':
    root=PACKAGE/(sys.argv[1] if len(sys.argv)>1 else 'role-held-constructions-v01');root.mkdir(parents=True)
    rows=[dict(text=t,expected=r,proposal=classify(t)) for r,ts in CASES.items() for t in ts]
    jsonl(root/'RESULTS.jsonl',rows)
    write(root/'METRICS.json',dict(cases=len(rows),top_class_correct=sum(r['proposal']['role']==r['expected'] for r in rows),
        confident_correct=sum(r['proposal']['role']==r['expected'] and r['proposal']['score']>=.60 and r['proposal']['margin']>=.20 for r in rows),
        confident_wrong=sum(r['proposal']['role']!=r['expected'] and r['proposal']['score']>=.60 and r['proposal']['margin']>=.20 for r in rows),
        category_support=dict(Counter(r['expected'] for r in rows)),fresh_independent=False,training=False,
        caution='Producer authored prospective caption holdout; not Chief independent document qualification.'))
    print(read(root/'METRICS.json'),flush=True)
