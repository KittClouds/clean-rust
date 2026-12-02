import shutil
import time
import numpy as np
import torch
from common import *
from pooling import encode,character_span

def prepare():
    OUT.mkdir(exist_ok=True,parents=True)
    receipt=read(BASE/'COMPLETION-RECEIPT.json')
    assert sha(BASE/'RUN-MANIFEST.json')==receipt['manifest_sha256']
    for name,h in read(BASE/'RUN-MANIFEST.json')['files'].items():assert sha(BASE/name)==h,name
    for name in ['TRAIN.jsonl','DEV.jsonl']:
        shutil.copyfile(BASE/name,OUT/name);assert sha(OUT/name)==sha(BASE/name)
    spec=read(BASE/'FIT-SPEC.json')
    spec.update({'identity':'FF-UB-02','surface':'final normalized layer question-span mean after joint contextual encoding',
        'only_changed_factor':'pooling mask; same text/cases/backbone/head architecture/training implementation/seed/order/epochs',
        'span':'offset overlap with question characters, excluding Question: prefix, special tokens and padding',
        'lexical':'frozen FF-UB-01 artifact reused without fitting','parent_manifest_sha256':sha(BASE/'RUN-MANIFEST.json')})
    write(OUT/'SPEC.json',spec)

def extract(examples):
    torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=False
    torch.backends.cudnn.allow_tf32=False
    library=inherited('extract');start=time.perf_counter()
    tok,model,info=library.load_model();loaded=time.perf_counter()
    old=np.load(BASE/'features.npy',mmap_mode='r');features=np.empty_like(old)
    lens=[len(tok(e['text'])['input_ids']) for e in examples];order=sorted(range(len(examples)),key=lambda i:lens[i])
    index=[None]*len(examples);delta=[];timings=[]
    torch.cuda.reset_peak_memory_stats()
    for pos in range(0,len(order),4):
        ids=order[pos:pos+4];start_batch=time.perf_counter()
        q,whole,counts,lengths=encode(tok,model,[examples[i] for i in ids])
        timings.append(time.perf_counter()-start_batch)
        assert np.allclose(whole,old[ids],atol=1e-4,rtol=1e-4),'Backbone/input identity changed'
        delta.append(float(np.max(np.abs(whole-old[ids]))));features[ids]=q
        for j,i in enumerate(ids):
            index[i]={'case_id':examples[i]['case_id'],'tokens':lengths[j],'question_tokens':counts[j],
                      'question_characters':character_span(examples[i])}
        if pos%400==0:print('EXTRACT',pos,'/',len(order),flush=True)
    parity=[]
    for i in order[::max(1,len(order)//12)][:12]:
        v,_,_,_=encode(tok,model,[examples[i]])
        maximum=float(np.max(np.abs(v[0]-features[i])))
        assert np.allclose(v[0],features[i],atol=1e-4,rtol=1e-4)
        parity.append({'case_id':examples[i]['case_id'],'max_abs':maximum})
    np.save(OUT/'features.npy',features);write(OUT/'FEATURES-INDEX.json',index)
    write(OUT/'EXTRACTION.json',{'model_revision':REVISION,'encoder_parameters':151032576,
        'model_source':str(MODEL),'dtype':'float32, TF32 disabled','cases':len(examples),
        'surface':'question tokens only, final normalized layer; full context encoded',
        'full_sequence_cache_parity_all_cases':True,'maximum_whole_mean_difference':max(delta),
        'padding_parity':parity,'question_token_min':min(i['question_tokens'] for i in index),
        'question_token_max':max(i['question_tokens'] for i in index),'batch_size':4,
        'load_seconds':loaded-start,'extraction_seconds':sum(timings),'total_seconds':time.perf_counter()-start,
        'CUDA_peak_allocated_bytes':torch.cuda.max_memory_allocated(),
        'features_sha256':sha(OUT/'features.npy'),'torch':torch.__version__,
        'transformers':__import__('transformers').__version__})
    del model
    torch.cuda.empty_cache()

def fit(examples):
    shared=inherited('fit');n=sum(e['split']=='TRAIN' for e in examples)
    f=np.load(OUT/'features.npy');mu=f[:n].mean(0);sd=np.maximum(f[:n].std(0),1e-5)
    np.savez(OUT/'TRAIN-SCALER.npz',mean=mu,std=sd)
    y=np.array([e['label'] for e in examples])
    probabilities,cost=shared.train('tiny-head',(f-mu)/sd,y,n,300)
    np.save(OUT/'neural-probabilities.npy',probabilities)
    old=read(BASE/'RESULT.json');lex=np.load(BASE/'lexical-probabilities.npy')
    write(OUT/'RESULT.json',{'neural':shared.summarize(examples,probabilities),
         'lexical':old['lexical'],'FF_UB_01_neural':old['neural'],'cost':cost})
    jsonl(OUT/'predictions.jsonl',({**e,'neural_prediction':int(probabilities[i].argmax()),
        'neural_probabilities':probabilities[i].tolist(),'lexical_prediction':int(lex[i].argmax()),
        'lexical_probabilities':lex[i].tolist()} for i,e in enumerate(examples)))
    jsonl(OUT/'errors.jsonl',(e for e in rows(OUT/'predictions.jsonl')
                           if e['split']=='DEV' and e['neural_prediction']!=e['label']))
    print('FIT_COMPLETE',{v:shared.summarize(examples,probabilities)[v]['accuracy'] for v in VIEWS},flush=True)

def main():
    prepare();examples=list(rows(OUT/'TRAIN.jsonl'))+list(rows(OUT/'DEV.jsonl'))
    extract(examples);fit(examples)

if __name__=='__main__':main()
