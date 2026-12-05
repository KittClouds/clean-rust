"""Batched span reduction; one GPU-to-CPU copy per field, no surface change."""
import extract_v03 as repaired
import extract as original
from common import *
from spans import indices
REFERENCE_POOL=original.pool

def pool(h,offsets,bounds):
    if not bounds:return torch.empty((0,1024),dtype=torch.float16)
    flat=[];starts=[]
    for a,b in bounds:
        starts.append(len(flat));flat.extend(indices(offsets,a,b))
    return torch.nn.functional.embedding_bag(
        torch.tensor(flat,device=h.device),h.float(),
        torch.tensor(starts,device=h.device),mode='mean').half().cpu()

def main():
    original.extraction_lock();spec=OUT/'EXTRACTION-REPAIR-v04.json'
    if not spec.exists():
        receipt(spec,{'source_sha256':sha(Path(__file__)),
            'parent_repair_sha256':sha(OUT/'EXTRACTION-REPAIR-v03.json'),
            'change':'vectorized mean span pooling using embedding_bag, one CPU transfer per field',
            'unchanged':['all token indices','full text','Qwen weights','candidate universe','target masks'],
            'scientific_fit_started':False})
    if read(spec)['source_sha256']!=sha(Path(__file__)):raise ValueError('pool repair drift')
    original.forward=repaired.forward
    torch.nn.functional.scaled_dot_product_attention=repaired.efficient_gqa
    if '--qualify' in sys.argv:
        tokenizer,tower,_=original.model();b=next(batches('TRAIN'))
        with torch.inference_mode():
            h,off,n=repaired.forward(tokenizer,tower,[b['views'][0]['input_text']])
            s=__import__('spans').spans(b['views'][0]);bounds=[(a,z) for _,a,z in s['world']]+s['candidate']+s['bindings']+[s['goal']]
            start=time.perf_counter();ref=REFERENCE_POOL(h[0],off[0].tolist(),bounds);torch.cuda.synchronize();old=time.perf_counter()-start
            start=time.perf_counter();actual=pool(h[0],off[0].tolist(),bounds);torch.cuda.synchronize();new=time.perf_counter()-start
            maxerr=float((ref.float()-actual.float()).abs().max())
            if not torch.allclose(ref.float(),actual.float(),atol=.002,rtol=.002):raise ValueError('mean pool parity failed')
        receipt(OUT/'POOL-QUALIFICATION-v04.json',{'status':'PASS','repair_sha256':sha(spec),
            'max_absolute_difference':maxerr,'reference_seconds':old,'vectorized_seconds':new,
            'pooled_spans':len(bounds),'tolerance':{'absolute':.002,'relative':.002}})
        print('POOL PARITY PASS',old,new,flush=True)
    else:
        if read(OUT/'POOL-QUALIFICATION-v04.json')['status']!='PASS':raise ValueError('pool unqualified')
        original.pool=pool;original.run()
if __name__=='__main__':main()
