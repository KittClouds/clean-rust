"""Public fresh-family rendering and sealed UB20 equal-token intervention."""
from collections import Counter

from common import *

LAYOUT = frozen('layout', UB17)
LOCKS = frozen('locks', UB20)


def jobs():
    return [dict(regions=n, positive_status=1, negative=False, cell_index=110000+2*i,
                 stratum='regular', partition='UB23-FRESH-EVAL')
            for n in (1,2,3) for i in range(40)]


def make_hybrid(base):
    """UB17 D semantics: only selected fact/closure paraphrased after mapping."""
    LAYOUT.install()
    r = dict(base); obs = r['observation_text']
    sentences = LAYOUT.SELECTOR._sentences(obs)
    _, facts, _ = LAYOUT.hybrid_layout(obs)
    tail = sentences[-5:]
    assert tail[0]['text'].startswith('Location and possession records are complete for these items:')
    item = r['compiled']['object_or_state']
    texts = []
    for row in facts:
        f = LOCKS.fact(row['text'])
        texts.append(LOCKS.OLD.paraphrase(row['text']) if f[0]=='HOLDS' and f[2]==item else row['text'])
    new_tail = [tail[0]['text'].replace('Location and possession records are complete for these items:',
                                     'The complete location/holder inventories cover:'),
                tail[1]['text'].replace('State records are complete for:', 'The complete state inventories cover:'),
                *LAYOUT.PARA_RULES]
    obs = ' '.join([x['text'] for x in sentences[:2]] + texts + new_tail)
    r.update(observation_text=obs, text='Observation: '+obs+'\nQuestion: '+r['canonical_question'],
             selection_trace=LAYOUT.SELECTOR.select_evidence(obs,item), variant='D')
    for name, spans in (('selected_fact_texts','candidate_fact_spans'),('selected_closure_texts','closure_spans')):
        r[name] = [obs[x['start']:x['end']] for x in r['selection_trace'][spans]]
    assert len(r['selected_fact_texts'])==1
    p = public_clause().public_observation(obs); q=r['compiled']
    assert public_clause().hols_truth(p,q['subject'],q['object_or_state'])==r['label']
    return r


def locked(source, tokenizer):
    LAYOUT.install()
    # The sealed UB20 helper uses its qualified locks module by a plain import.
    sys.modules['locks']=LOCKS
    helper = frozen('prepare',UB20)
    sentences = LAYOUT.SELECTOR._sentences(source['observation_text'])
    texts = [x['text'] for x in sentences]
    _, facts, _ = LAYOUT.hybrid_layout(source['observation_text'])
    b = LOCKS.tokenize(tokenizer,source['text']); changed,attempts=[],[]
    for row in facts:
        sem = LOCKS.fact(row['text']); s = row['sentence_index']
        if sem[0]=='HOLDS' and sem[2]==source['compiled']['object_or_state']:
            continue
        for alt in LOCKS.alternatives(row['text']):
            if alt==row['text']: continue
            assert LOCKS.fact(alt)==sem
            trial=texts.copy(); trial[s]=alt
            candidate=helper.render(source,trial)
            a=LOCKS.tokenize(tokenizer,candidate['text'])
            try:
                LOCKS.assert_lock(source,candidate,b,a,[x['sentence_index'] for x in changed]+[s])
            except AssertionError as error:
                attempts.append(dict(before=row['text'],after=alt,accepted=False,reason=str(error)))
                continue
            attempts.append(dict(before=row['text'],after=alt,accepted=True))
            texts=trial; changed.append(dict(sentence_index=s,predicate=sem[0],before=row['text'],after=alt))
            break
    result=helper.render(source,texts); helper.semantic_check(source,result)
    lock=None
    if changed:
        lock=LOCKS.assert_lock(source,result,b,LOCKS.tokenize(tokenizer,result['text']),
                              [x['sentence_index'] for x in changed])
    result.update(variant='L',changed_nonselected_facts=changed)
    return result,lock,attempts


def build(tokenizer):
    # Normalizer uses old layout. Install the hybrid adapter only for hybrids/locks.
    maker=frozen('prepare',UB14); normalize=frozen('prepare',UB15).normalized
    english=frozen('english',BASE)
    worlds,cases,locks,eligibility=[],[],[],[]
    for job in jobs():
        LAYOUT.restore()
        world,_=maker.build_family(job); worlds.append(world)
        for kind in ('unlisted_holder','positive_fact_control'):
            holder=world['wrong_holder'] if kind=='unlisted_holder' else world['observed_holder']
            query=('HOLDS',holder,world['item'])
            for contract in ('complete','partial'):
                rendered=[]
                for variant in ('base','paraphrase'):
                    LAYOUT.restore()
                    text=english.render(world['observations'][contract],query,False,world['root_id'],variant)
                    label=(1 if contract=='complete' else 2) if kind=='unlisted_holder' else 0
                    raw={**text,'family_id':world['family_id'],'root_id':world['root_id'],
                         'kind':kind,'contract':contract,'regions':job['regions'],'label':label,
                         'variant':variant,'query':list(query),'negative':False,'partition':'FRESH-EVAL'}
                    rendered.append(normalize(raw))
                d=make_hybrid(rendered[0]); l,lock,attempts=locked(d,tokenizer)
                indices={}
                for r in (*rendered,d,l):
                    r=dict(r); variant=r['variant']; i=len(cases); indices[variant]=i
                    r.update(case_id=f"UB23:{world['family_id']}:{kind}:{contract}:{variant}",
                             unique_index=i,text_sha256=bytes_sha(r['text'].encode()))
                    cases.append(r)
                eligibility.append(dict(family_id=world['family_id'],kind=kind,contract=contract,
                                        eligible=lock is not None,attempts=attempts))
                if lock:
                    locks.append(dict(D_index=indices['D'],L_index=indices['L'],**lock))
    eligible=Counter(r['family_id'] for r in eligibility if r['eligible'])
    retained={f for f,n in eligible.items() if n==4}
    # Original/paraphrase stay population-complete even if a lock family fails.
    locked_indices={i for r in locks for i in (r['D_index'],r['L_index'])
                    if cases[i]['family_id'] in retained}
    locks=[r for r in locks if r['D_index'] in locked_indices]
    for r in cases:
        r['locked_family_eligible']=r['family_id'] in retained
    return worlds,cases,locks,eligibility


