"""One cheap alternative, fixed role labels; no long-form world generation."""
from common import *
from probe import ROLE_LABELS
import time
def run(dest):
    root=PACKAGE/dest;root.mkdir(parents=True)
    import torch
    torch.set_num_threads(4)
    from gliner2 import AutoExtractor
    start=time.perf_counter();model=AutoExtractor.from_pretrained(str(GLINER),local_files_only=True)
    model.eval().requires_grad_(False);load=time.perf_counter()-start
    texts=['Current assertions:','Current source A:','Historical source B:','Required outcome:','Decision menu:',
        'Quotation for reference only / not a current assertion:','Aster is in storage.',
        'Aster does not possess the key.','Aster must have consented.','Source A is superseded by source B.']
    out=model.batch_classify_text(texts,{'role':list(ROLE_LABELS.values())},batch_size=4,threshold=0.0,include_confidence=True)
    jsonl(root/'GLINER.jsonl',(dict(text=t,output=o) for t,o in zip(texts,out)))
    write(root/'STATS.json',dict(load_seconds=load,seconds=time.perf_counter()-start,GPU_used=False,training=False))
    print(out,flush=True)
if __name__=='__main__':run(sys.argv[1])
