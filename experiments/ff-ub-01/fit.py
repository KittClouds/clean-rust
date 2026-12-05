import re
import time
import zlib
from collections import defaultdict
import numpy as np
import torch
from torch import nn
from common import *

class Head(nn.Module):
    def __init__(self):
        super().__init__()
        self.net=nn.Sequential(nn.Linear(768,64),nn.GELU(),nn.Dropout(.1),nn.Linear(64,3))
    def forward(self,x):return self.net(x)

def metrics(y,p):
    cm=np.zeros((3,3),np.int64);np.add.at(cm,(y,p),1)
    support=cm.sum(1);predicted=cm.sum(0)
    rec=np.divide(cm.diagonal(),support,out=np.zeros(3),where=support>0)
    prec=np.divide(cm.diagonal(),predicted,out=np.zeros(3),where=predicted>0)
    f1=np.divide(2*rec*prec,rec+prec,out=np.zeros(3),where=rec+prec>0)
    return {'cases':len(y),'accuracy':float((y==p).mean()),'balanced_accuracy':float(rec[support>0].mean()),
        'macro_F1':float(f1[support>0].mean()),'support':support.tolist(),'confusion':cm.tolist(),
        'precision':prec.tolist(),'recall':rec.tolist(),'FALSE_as_UNKNOWN':int(cm[1,2]),
        'UNKNOWN_as_FALSE':int(cm[2,1]),'false_certainty':float(cm[2,:2].sum()/max(1,support[2]))}

def lexical_features(examples):
    # One cheap hashed word/character model, no external ML dependency.
    x=np.zeros((len(examples),8192),np.float32)
    for i,e in enumerate(examples):
        text=e['text'].lower();words=re.findall(r"[a-z0-9']+",text)
        grams=['w:'+s for s in words]+['b:'+a+' '+b for a,b in zip(words,words[1:])]
        grams += ['c:'+text[j:j+n] for n in (3,4,5) for j in range(len(text)-n+1)]
        counts=defaultdict(int)
        for gram in grams:counts[zlib.crc32(gram.encode())%8192]+=1
        for j,value in counts.items():x[i,j]=np.log1p(value)
    return x

def train(name,x,y,train_count,epochs,linear=False):
    torch.manual_seed(SEED);device='cuda'
    model=nn.Linear(8192,3) if linear else Head();model=model.to(device)
    xt=torch.as_tensor(x[:train_count],device=device);yt=torch.as_tensor(y[:train_count],device=device)
    optimizer=torch.optim.AdamW(model.parameters(),lr=.01 if linear else .001,weight_decay=.01)
    g=torch.Generator().manual_seed(SEED);curve=[];start=time.perf_counter()
    for epoch in range(epochs):
        model.train();order=torch.randperm(train_count,generator=g);losses=[]
        bs=train_count if linear else 128
        for ids in order.split(bs):
            optimizer.zero_grad(set_to_none=True)
            logits=model(xt[ids]);loss=nn.functional.cross_entropy(logits,yt[ids]);loss.backward()
            optimizer.step();losses.append(float(loss.detach()))
        if epoch%25==0 or epoch==epochs-1:
            model.eval()
            with torch.inference_mode():acc=float((model(xt).argmax(-1)==yt).float().mean())
            item={'epoch':epoch+1,'TRAIN_loss':sum(losses)/len(losses),'TRAIN_accuracy':acc}
            curve.append(item);print(name,item,flush=True)
    model.eval();pred=[]
    with torch.inference_mode():
        for i in range(0,len(x),256):pred.append(model(torch.as_tensor(x[i:i+256],device=device)).softmax(-1).cpu().numpy())
    torch.save({'state':model.cpu().state_dict(),'identity':name,'seed':SEED,'epochs':epochs},OUT/(name+'.pt'))
    return np.concatenate(pred),{'curve':curve,'seconds':time.perf_counter()-start,'parameters':sum(p.numel() for p in model.parameters())}

def summarize(examples,prob):
    y=np.array([e['label'] for e in examples]);p=prob.argmax(-1)
    result={}
    for variant in ['TRAIN','base','paraphrase','renamed','negated','distractors','entity_swap']:
        idx=np.array([i for i,e in enumerate(examples) if (e['split']=='TRAIN' if variant=='TRAIN' else e['split']=='DEV' and e['variant']==variant)])
        result[variant]=metrics(y[idx],p[idx])
        result[variant]['by_predicate']={pred:metrics(y[j],p[j]) for pred in ('AT','HOLDS','STATE')
            if len(j:=np.array([i for i in idx if examples[i]['predicate']==pred]))}
    grouped=defaultdict(dict)
    for i,e in enumerate(examples):
        if e['split']=='DEV':grouped[e['root_id']][e['variant']]=i
    pairs={}
    for variant in ['paraphrase','renamed','negated','distractors','entity_swap']:
        tuples=[(vs['base'],vs[variant]) for vs in grouped.values()]
        pairs[variant]={'pairs':len(tuples),'both_correct':sum(p[a]==y[a] and p[b]==y[b] for a,b in tuples),
            'base_only_correct':sum(p[a]==y[a] and p[b]!=y[b] for a,b in tuples),
            'shift_only_correct':sum(p[a]!=y[a] and p[b]==y[b] for a,b in tuples),
            'both_wrong':sum(p[a]!=y[a] and p[b]!=y[b] for a,b in tuples),
            'prediction_disagreement':sum(p[a]!=p[b] for a,b in tuples),
            'changed_truth':sum(y[a]!=y[b] for a,b in tuples),
            'changed_truth_both_correct':sum(y[a]!=y[b] and p[a]==y[a] and p[b]==y[b] for a,b in tuples)}
        pairs[variant]={k:int(v) for k,v in pairs[variant].items()}
    result['paired']=pairs
    return result

def main():
    torch.set_num_threads(4)
    train_rows=list(rows(OUT/'TRAIN.jsonl'));dev=list(rows(OUT/'DEV.jsonl'));examples=train_rows+dev
    n=len(train_rows);y=np.array([e['label'] for e in examples]);f=np.load(OUT/'features.npy')
    mu=f[:n].mean(0);sd=np.maximum(f[:n].std(0),1e-5);x=(f-mu)/sd
    np.savez(OUT/'TRAIN-SCALER.npz',mean=mu,std=sd)
    write(OUT/'FIT-SPEC.json',{'head':'768 -> 64 GELU dropout0.1 -> 3','epochs':300,
        'backbone_frozen':True,'surface':'final layer full-sequence masked mean',
        'selection':'fixed final epoch, no DEV selection','head_optimizer':'AdamW lr0.001 weight_decay0.01 batch128',
        'lexical':'8192 hashed word1/2 + char3/4/5 log-count TFIDF, TRAIN-only IDF, linear softmax',
        'lexical_optimizer':'AdamW lr0.01 weight_decay0.01 fullbatch300epochs',
        'normalization':'TRAIN-only means/std or IDF; no DEV statistics','seed':SEED})
    neural,cost=train('tiny-head',x,y,n,300)
    start=time.perf_counter();lex=lexical_features(examples)
    idf=np.log((n+1)/(np.count_nonzero(lex[:n],axis=0)+1))+1;lex*=idf
    lex/=np.maximum(np.linalg.norm(lex,axis=1,keepdims=True),1e-9)
    np.save(OUT/'lexical-features.npy',lex);np.save(OUT/'lexical-IDF.npy',idf)
    lex_seconds=time.perf_counter()-start
    baseline,lexcost=train('lexical',lex,y,n,300,True);lexcost['feature_seconds']=lex_seconds
    np.save(OUT/'neural-probabilities.npy',neural);np.save(OUT/'lexical-probabilities.npy',baseline)
    results={'neural':summarize(examples,neural),'lexical':summarize(examples,baseline),
        'cost':{'neural':cost,'lexical':lexcost},'evaluation':'306 independent DEV seed families; shifts paired, never independent extra roots'}
    # Paired family bootstrap on every shift, with the same sampled roots in both models.
    rng=np.random.default_rng(SEED);ci={}
    for variant in ['base','paraphrase','renamed','negated','distractors','entity_swap']:
        idx=np.array([i for i,e in enumerate(examples) if e['split']=='DEV' and e['variant']==variant])
        a=(neural[idx].argmax(1)==y[idx]).astype(float);b=(baseline[idx].argmax(1)==y[idx]).astype(float)
        sampled=rng.integers(0,len(idx),(2000,len(idx)))
        ci[variant]={'neural_accuracy_95CI':np.quantile(a[sampled].mean(1),[.025,.975]).tolist(),
            'paired_neural_minus_lexical_95CI':np.quantile((a-b)[sampled].mean(1),[.025,.975]).tolist()}
    results['family_bootstrap']=ci
    write(OUT/'RESULT.json',results)
    jsonl(OUT/'predictions.jsonl',({**e,'neural_prediction':int(neural[i].argmax()),'neural_probabilities':neural[i].tolist(),
        'lexical_prediction':int(baseline[i].argmax()),'lexical_probabilities':baseline[i].tolist()} for i,e in enumerate(examples)))
    jsonl(OUT/'errors.jsonl',(e for e in rows(OUT/'predictions.jsonl') if e['split']=='DEV' and e['neural_prediction']!=e['label']))
    print(json.dumps({k:{v:r[v]['accuracy'] for v in ['TRAIN','base','paraphrase','renamed','negated','distractors','entity_swap']} for k,r in results.items() if k in ('neural','lexical')}),flush=True)

if __name__=='__main__':main()
