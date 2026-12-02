"""Offsets select the question after joint encoding, never token IDs or labels."""
import torch

def character_span(example):
    prefix='Observation: '+example['observation_text']+'\nQuestion: '
    assert example['text']==prefix+example['question']
    assert example['question']
    return len(prefix),len(example['text'])

def span_mask(offsets,special,attention,spans):
    starts=torch.tensor([s[0] for s in spans],device=offsets.device)[:,None]
    ends=torch.tensor([s[1] for s in spans],device=offsets.device)[:,None]
    mask=(offsets[:,:,1]>starts)&(offsets[:,:,0]<ends)&attention.bool()&~special.bool()
    assert bool((mask.sum(1)>0).all()),'Empty question span; never substitute whole-row pooling'
    return mask

def encode(tok,model,examples):
    inputs=tok([e['text'] for e in examples],padding=True,truncation=False,
               return_offsets_mapping=True,return_special_tokens_mask=True,return_tensors='pt')
    offsets=inputs.pop('offset_mapping');special=inputs.pop('special_tokens_mask')
    spans=[character_span(e) for e in examples]
    mask=span_mask(offsets,special,inputs['attention_mask'],spans)
    counts=mask.sum(1).tolist();lengths=inputs['attention_mask'].sum(1).tolist()
    assert max(lengths)<=2048,'No silent truncation'
    inputs=inputs.to('cuda');mask=mask.to('cuda')[:,:,None]
    with torch.inference_mode():
        h=model(**inputs).last_hidden_state.float()
        q=(h*mask).sum(1)/mask.sum(1)
        whole_mask=inputs['attention_mask'][:,:,None]
        whole=(h*whole_mask).sum(1)/whole_mask.sum(1)
    assert torch.isfinite(q).all()
    return q.cpu().numpy(),whole.cpu().numpy(),counts,lengths
