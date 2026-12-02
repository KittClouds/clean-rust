"""Input-only context selection after the already-qualified role coordinates."""
from common import *

LAYOUT=frozen('layout',UB17)


def select(row):
    LAYOUT.install()
    obs=row['observation_text']; question=row['canonical_question']
    cq=frozen('compiler',UB07).compile_question(question)
    trace=LAYOUT.SELECTOR.select_evidence(obs,cq['object_or_state'])
    # Selection receives the item spelling, not proposed holder, truth or identity IDs.
    spans=trace['candidate_fact_spans']+trace['closure_spans']
    facts=[obs[s['start']:s['end']] for s in trace['candidate_fact_spans']]
    closure=[obs[s['start']:s['end']] for s in trace['closure_spans']]
    assert len(closure)==3
    assert all(LAYOUT.SELECTOR._holds_object(f)[1]==cq['object_or_state'] for f in facts)
    selected=' '.join(facts+closure)
    text='Observation: '+selected+'\nQuestion: '+question
    local_trace={'candidate_fact_spans':[],'closure_spans':[]}
    cursor=0
    for i,sentence in enumerate(facts+closure):
        key='candidate_fact_spans' if i<len(facts) else 'closure_spans'
        local_trace[key].append(dict(start=cursor,end=cursor+len(sentence),text=sentence))
        assert selected[cursor:cursor+len(sentence)]==sentence
        cursor+=len(sentence)+1
    # No normalizer/re-numbering/parser-derived truth enters the encoder input.
    return dict(text=text,observation_text=selected,canonical_question=question,
        text_sha256=bytes_sha(text.encode()),fact_texts=facts,closure_texts=closure,
        local_trace=local_trace,
        source_span_indices=[dict(start=s['start'],end=s['end']) for s in spans],
        item=cq['object_or_state'],coordinate_policy='preserved from full observation; no remapping',
        uses_holder_for_fact_selection=False,uses_labels_or_hidden_ids=False)


def catalog(train,evaluation):
    unique=[]; index={}; links={'TRAIN':[],'EVAL':[]}; traces=[]
    for partition,rr in (('TRAIN',train),('EVAL',evaluation)):
        for i,r in enumerate(rr):
            selected=select(r); text=selected['text']
            if text not in index:
                index[text]=len(unique)
                unique.append({k:selected[k] for k in ('text','observation_text','canonical_question','text_sha256','local_trace')})
            uid=index[text]; links[partition].append(uid)
            traces.append(dict(partition=partition,row_index=i,relevant_index=uid,**selected))
    return unique,links,traces
