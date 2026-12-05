import shutil
import time
import numpy as np
import torch
from common import *
from pooling import encode,role_spans
from head import Head

def prepare():
    OUT.mkdir(exist_ok=True,parents=True);verify_parent(BASE);verify_parent(PARENT)
    for name in ['TRAIN.jsonl','DEV.jsonl']:
        shutil.copyfile(PARENT/name,OUT/name);assert sha(OUT/name)==sha(PARENT/name)
    examples=list(rows(OUT/'TRAIN.jsonl'))+list(rows(OUT/'DEV.jsonl'))
    for e in examples:role_spans(e['question'])
    spec=read(PARENT/'SPEC.json')
    spec.update({'identity':'FF-UB-03','surface':'subject mean ; whole-question mean ; object/value mean, final normalized contextual layer',
        'head':'2304 -> 64 GELU dropout0.1 -> 3','head_parameters':147715,'parent_head_parameters':49411,
        'only_changed_factor':'role-separated input surface with necessarily larger first classifier layer; not capacity-matched',
        'span':'visible question grammar and tokenizer offsets only; no BANK IDs, role annotations or labels',
        'unary_state':'third slot is the explicitly stated value, e.g. active; not an invented object entity',
        'training_implementation_sha256':sha(BASE/'source/fit.py'),
        'parent_manifest_sha256':sha(PARENT/'RUN-MANIFEST.json')})
    write(OUT/'SPEC.json',spec)
    return examples

def extract(examples):
    torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=False
    torch.backends.cudnn.allow_tf32=False;start=time.perf_counter()
    tok,model,_=frozen('extract').load_model();loaded=time.perf_counter()
    reference=np.load(PARENT/'features.npy',mmap_mode='r');f=np.empty((len(examples),2304),np.float32)
    lens=[len(tok(e['text'])['input_ids']) for e in examples];order=sorted(range(len(examples)),key=lambda i:lens[i])
    index=[None]*len(examples);delta=[];times=[];torch.cuda.reset_peak_memory_stats()
    for pos in range(0,len(order),4):
        ids=order[pos:pos+4];t=time.perf_counter();v,counts,lengths,roles=encode(tok,model,[examples[i] for i in ids])
        times.append(time.perf_counter()-t);assert np.allclose(v[:,768:1536],reference[ids],atol=1e-4,rtol=1e-4)
        delta.append(float(np.abs(v[:,768:1536]-reference[ids]).max()));f[ids]=v
        for j,i in enumerate(ids):
            index[i]={'case_id':examples[i]['case_id'],'tokens':lengths[j],
                      'role_tokens':{k:c[j] for k,c in counts.items()},'visible_question_spans':roles[j]}
        if pos%400==0:print('EXTRACT',pos,'/',len(order),flush=True)
    padding=[]
    for i in order[::max(1,len(order)//12)][:12]:
        v,_,_,_=encode(tok,model,[examples[i]])
        d=float(np.abs(v[0]-f[i]).max());assert np.allclose(v[0],f[i],atol=1e-4,rtol=1e-4)
        padding.append({'case_id':examples[i]['case_id'],'max_abs':d})
    np.save(OUT/'features.npy',f);write(OUT/'FEATURES-INDEX.json',index)
    write(OUT/'EXTRACTION.json',{'model_revision':REVISION,'frozen_parameters':151032576,
        'surface':'subject ; whole question ; object/value, each 768d','cases':len(examples),
        'query_cache_parity_all_cases':True,'maximum_query_cache_difference':max(delta),
        'padding_parity':padding,'dtype':'float32, TF32 disabled','batch_size':4,
        'load_seconds':loaded-start,'extraction_seconds':sum(times),'total_seconds':time.perf_counter()-start,
        'CUDA_peak_allocated_bytes':torch.cuda.max_memory_allocated(),'features_sha256':sha(OUT/'features.npy')})
    del model;torch.cuda.empty_cache()

def fit(examples):
    shared=frozen('fit');shared.Head=Head
    n=sum(e['split']=='TRAIN' for e in examples);f=np.load(OUT/'features.npy')
    mean=f[:n].mean(0);std=np.maximum(f[:n].std(0),1e-5)
    np.savez(OUT/'TRAIN-SCALER.npz',mean=mean,std=std)
    y=np.array([e['label'] for e in examples]);p,cost=shared.train('tiny-head',(f-mean)/std,y,n,300)
    np.save(OUT/'neural-probabilities.npy',p);summary=shared.summarize(examples,p)
    write(OUT/'RESULT.json',{'neural':summary,'cost':cost,'UB02_neural':read(PARENT/'RESULT.json')['neural'],
                           'lexical':read(BASE/'RESULT.json')['lexical']})
    lex=np.load(BASE/'lexical-probabilities.npy')
    jsonl(OUT/'predictions.jsonl',({**e,'neural_prediction':int(p[i].argmax()),'neural_probabilities':p[i].tolist(),
          'lexical_prediction':int(lex[i].argmax()),'lexical_probabilities':lex[i].tolist()} for i,e in enumerate(examples)))
    jsonl(OUT/'errors.jsonl',(e for e in rows(OUT/'predictions.jsonl') if e['split']=='DEV' and e['neural_prediction']!=e['label']))
    print('FIT_COMPLETE',{v:summary[v]['accuracy'] for v in VIEWS},flush=True)

if __name__=='__main__':
    examples=prepare();extract(examples);fit(examples)
