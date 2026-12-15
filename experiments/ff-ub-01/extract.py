import time
import sys
import numpy as np
import torch
from common import *

def load_model():
    from transformers import AutoModelForMaskedLM,AutoTokenizer
    review=read('C:/phoenix-target-overgraph/ultrabert-inspection-20261014-v01/RELEASE-INSPECTION.json')['repos'][0]
    for name,h in review['files'].items():
        if name.endswith('.py') or name=='config.json':assert sha(MODEL/name)==h
    tok=AutoTokenizer.from_pretrained(MODEL,local_files_only=True)
    wrapper,info=AutoModelForMaskedLM.from_pretrained(MODEL,local_files_only=True,
        trust_remote_code=True,dtype=torch.float32,attn_implementation='sdpa',
        use_kernels=False,output_loading_info=True)
    assert not info['missing_keys'] and not info.get('mismatched_keys'),info
    model=wrapper.ultrabert
    assert sum(p.numel() for p in model.parameters())==151032576
    for p in model.parameters():p.requires_grad_(False)
    model.eval().to('cuda')
    return tok,model,info

def encode(tok,model,texts):
    encoded=tok(texts,padding=True,truncation=False,return_tensors='pt').to('cuda')
    with torch.inference_mode():
        h=model(**encoded).last_hidden_state
        mask=encoded['attention_mask'].unsqueeze(-1)
        v=(h.float()*mask).sum(1)/mask.sum(1)
    assert torch.isfinite(v).all()
    return v.cpu().numpy(),encoded['attention_mask'].sum(1).cpu().tolist()

def main():
    torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=False
    torch.backends.cudnn.allow_tf32=False
    assert torch.cuda.is_available()
    start=time.perf_counter();tok,model,loading=load_model();loaded=time.perf_counter()
    examples=list(rows(OUT/'TRAIN.jsonl'))+list(rows(OUT/'DEV.jsonl'))
    lengths=[len(tok(e['text'],add_special_tokens=True)['input_ids']) for e in examples]
    assert max(lengths)<=2048,('Explicit overlength; never truncate',max(lengths))
    index=sorted(range(len(examples)),key=lambda i:lengths[i]);features=np.empty((len(examples),768),np.float32)
    torch.cuda.reset_peak_memory_stats();times=[]
    for pos in range(0,len(index),4):
        ids=index[pos:pos+4];before=time.perf_counter()
        vectors,_=encode(tok,model,[examples[i]['text'] for i in ids]);features[ids]=vectors
        times.append(time.perf_counter()-before)
        if pos%200==0:print(f'EXTRACT {pos}/{len(index)} elapsed={time.perf_counter()-loaded:.1f}s',flush=True)
    parity=[]
    for i in index[::max(1,len(index)//12)][:12]:
        v,_=encode(tok,model,[examples[i]['text']]);delta=float(np.max(np.abs(v[0]-features[i])))
        assert np.allclose(v[0],features[i],atol=1e-4,rtol=1e-4),delta
        parity.append({'case_id':examples[i]['case_id'],'max_abs_batch_difference':delta})
    np.save(OUT/'features.npy',features)
    write(OUT/'FEATURES-INDEX.json',[{'case_id':e['case_id'],'split':e['split'],'variant':e['variant'],'tokens':l} for e,l in zip(examples,lengths)])
    model_hashes={p.name:sha(p) for p in MODEL.iterdir() if p.is_file()}
    write(OUT/'EXTRACTION.json',{'model':'dmis-lab/UltraBERT-150M','revision':REVISION,
        'model_files':model_hashes,'model_source_path':str(MODEL),'loading_info':{k:sorted(v) if isinstance(v,set) else v for k,v in loading.items()},'encoder_parameters':151032576,
        'surface':'final normalized layer masked mean over observation plus question; padding excluded',
        'frozen':True,'dtype':'released float32 backbone, float32 pooling/cache; TF32 disabled','truncation':False,
        'cases':len(examples),'min_tokens':min(lengths),'max_tokens':max(lengths),
        'load_seconds':loaded-start,'extract_seconds':sum(times),'total_seconds':time.perf_counter()-start,
        'CUDA_peak_allocated_bytes':torch.cuda.max_memory_allocated(),'CUDA_peak_reserved_bytes':torch.cuda.max_memory_reserved(),
        'batch_size':4,'padding_parity':parity,'features_sha256':sha(OUT/'features.npy'),
        'torch':torch.__version__,'transformers':__import__('transformers').__version__,
        'protected_evaluation_opened':False})
    print('EXTRACTION_COMPLETE',len(examples),flush=True)

if __name__=='__main__':main()
