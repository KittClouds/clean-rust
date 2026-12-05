"""Review every successful proposal; agreement is evidence, not a certificate."""
from ancestor import call,nli,FIELDS,Boundary
from explicit import classify

PROVIDERS=('legacy','nli-joint','hybrid','stacked','explicit','reviewed')
def key(p):return tuple(p.get(k) for k in FIELDS)

def baseline(row,provider):
    compatible=dict(row)
    if row['source_status']=='NEUTRAL_UNSPECIFIED':compatible['source_status']='current'
    if row.get('interpretation_text'):
        compatible['text']=row['interpretation_text']
        compatible['source_span']=dict(start=0,end=len(compatible['text']),quote=compatible['text'])
    got=call('acquire','extract',compatible,provider)
    if row['source_status']=='NEUTRAL_UNSPECIFIED':got['default_current_proposal_not_supplied_scope']=True
    for p in got['propositions']:p['source_span']=row['source_span']
    return got

def challenge(row,certificate):
    schema=row['schema'];effective=row.get('interpretation_text',row['text'])
    text,mentions,names=call('acquire','symbols',schema,effective,None if effective!=row['text'] else row.get('scan'))
    role=certificate['propositions'][0]['scope'] if certificate['status']=='EXTRACTED' else 'OBSERVATION' if row['source_status']=='NEUTRAL_UNSPECIFIED' else call('acquire','scope',row['source_status'])
    try:rec=call('acquire','proposals',schema,mentions,names,role,'joint')
    except Boundary:rec=[]
    if certificate['status']=='EXTRACTED':
        text=certificate['trace']['operative_text']
        if role=='GOAL':text='The goal is that '+text
    none=['The text contains no supported assertion about a registered entity.',
        'The text states ownership, not current possession.',
        'The text leaves the value unknown rather than asserting a known true or false value.']
    hypotheses=[h for p,h in rec]+none
    scores=nli().choose(text,hypotheses)
    ranking=sorted(range(len(scores)),key=lambda i:scores[i][1],reverse=True)
    best=ranking[0];runner=scores[ranking[1]][1] if len(ranking)>1 else 0
    winner=rec[best][0] if best<len(rec) else None
    wanted=certificate['propositions'] if certificate['status']=='EXTRACTED' else []
    return dict(semantic_evidence_only=True,model_agreement_is_not_truth=True,text=text,
        top_label=winner['predicate'] if winner else 'NONE',top_score=scores[best][1],
        margin=scores[best][1]-runner,top_proposition=winner,
        agrees_with_certificate=bool(winner and any(key(winner)==key(p) for p in wanted)),
        plausible_competitors=[dict(proposition=p,hypothesis=h,probabilities=s) for (p,h),s in zip(rec,scores)],
        NONE=[dict(hypothesis=h,probabilities=s) for h,s in zip(none,scores[len(rec):])])

def extract(row,provider):
    if provider not in PROVIDERS:raise ValueError('UNKNOWN_PROVIDER')
    if provider=='explicit':return classify(row)
    if provider!='reviewed':return baseline(row,provider)
    proposal=baseline(row,'stacked')
    certificate=classify(row)
    # Run the semantic challenge on all proposed or certified high-consequence facts.
    trace=dict(provider='REVIEWED_EXPLICIT_SEMANTIC_GATE',proposal=proposal,certificate=certificate)
    if certificate['status']=='EXTRACTED' or proposal['status']=='EXTRACTED':
        trace['challenge']=challenge(row,certificate)
    if certificate['status']!='EXTRACTED':
        return dict(status=certificate['status'],propositions=[],issues=certificate['issues'],trace=trace,
            withheld_proposal=proposal['propositions'])
    trace['legacy_success_reviewed']=proposal['status']=='EXTRACTED'
    trace['proposal_overridden']=proposal['status']=='EXTRACTED' and {key(p) for p in proposal['propositions']}!={key(p) for p in certificate['propositions']}
    trace['accepted_basis']='Whole-construction explicit semantic certificate; NLI evidence never sufficient alone'
    return dict(status='EXTRACTED',propositions=certificate['propositions'],issues=[],trace=trace)

