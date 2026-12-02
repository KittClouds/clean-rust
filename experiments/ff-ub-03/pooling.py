"""Role spans from visible query grammar only; no BANK IDs or teacher lookup."""
import re
import torch
from common import frozen,PARENT

PATTERNS=[
 ('entity',r'Does (?P<subject>.+?) (?:not )?hold (?P<object>.+?)\?'),
 ('entity',r'Is (?P<subject>.+?) (?:not )?at (?P<object>.+?)\?'),
 ('value',r'Is (?P<subject>.+?) (?:not )?(?P<object>active|inactive|open|closed)\?'),
 ('entity',r'Is the claim that (?P<subject>.+?) holds (?P<object>.+?) (?:true|false)\?'),
 ('entity',r'Is the claim that (?P<subject>.+?) is at (?P<object>.+?) (?:true|false)\?'),
 ('value',r'Is the claim that (?P<subject>.+?) is (?P<object>active|inactive|open|closed) (?:true|false)\?')]

def role_spans(question):
    # The paraphrase form must be handled before the generic "Is" grammar.
    patterns=PATTERNS[3:]+PATTERNS[:3]
    for kind,pattern in patterns:
        match=re.fullmatch(pattern,question)
        if match:
            return {'subject':match.span('subject'),'question':(0,len(question)),
                    'object':match.span('object'),'object_kind':kind}
    raise ValueError('Unsupported visible question grammar: '+question)

def encode(tok,model,examples):
    shared=frozen('pooling',PARENT)
    inputs=tok([e['text'] for e in examples],padding=True,truncation=False,
               return_offsets_mapping=True,return_special_tokens_mask=True,return_tensors='pt')
    offsets=inputs.pop('offset_mapping');special=inputs.pop('special_tokens_mask')
    role=[];spans={k:[] for k in ['subject','question','object']}
    for e in examples:
        start,end=shared.character_span(e);r=role_spans(e['question']);role.append(r)
        for k in spans:spans[k].append(tuple(start+v for v in r[k]))
    masks={k:shared.span_mask(offsets,special,inputs['attention_mask'],s) for k,s in spans.items()}
    lengths=inputs['attention_mask'].sum(1).tolist();assert max(lengths)<=2048
    counts={k:m.sum(1).tolist() for k,m in masks.items()}
    inputs=inputs.to('cuda')
    with torch.inference_mode():
        h=model(**inputs).last_hidden_state.float();vectors=[]
        for k in ['subject','question','object']:
            m=masks[k].to('cuda')[:,:,None];vectors.append((h*m).sum(1)/m.sum(1))
        v=torch.cat(vectors,1)
    assert torch.isfinite(v).all()
    return v.cpu().numpy(),counts,lengths,role
