import numpy as np
import torch
from common import *
from extract import load_model,encode

def main():
    torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=False
    tok,m,info=load_model()
    examples=list(rows(OUT/'TRAIN.jsonl'))
    lengths=[len(tok(e['text'])['input_ids']) for e in examples]
    i,j=np.argmin(lengths),np.argmax(lengths)
    records={}
    for dtype in [torch.float16,torch.float32]:
        m.to(dtype=dtype)
        batch,_=encode(tok,m,[examples[i]['text'],examples[j]['text']])
        single,_=encode(tok,m,[examples[i]['text']])
        delta=np.abs(batch[0]-single[0])
        records[str(dtype)]={'max_abs':float(delta.max()),'RMS':float(np.sqrt((delta**2).mean())),
             'cosine':float(np.dot(batch[0],single[0])/(np.linalg.norm(batch[0])*np.linalg.norm(single[0])))}
    write(OUT/'PADDING-DIAGNOSTIC.json',{'short_tokens':lengths[i],'long_tokens':lengths[j],
        'results':records,'extraction_v01_failed':True,'no_head_fitted':True})
    print(records,flush=True)

if __name__=='__main__':main()
