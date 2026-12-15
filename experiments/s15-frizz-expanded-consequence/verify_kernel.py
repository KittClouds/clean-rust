"""Independent small-shape GQA equivalence check against PyTorch math SDPA."""
from extract_v03 import *
torch.manual_seed(0)
torch.backends.cuda.matmul.allow_tf32=False
records=[]
for length in (31,128,513):
    q=torch.randn(1,8,length,256,device='cuda',dtype=torch.bfloat16)
    k=torch.randn(1,2,length,256,device='cuda',dtype=torch.bfloat16)
    v=torch.randn_like(k)
    with sdpa_kernel(SDPBackend.MATH):
        reference=SDPA(q,k,v,is_causal=True,enable_gqa=True)
    actual=efficient_gqa(q,k,v,is_causal=True,enable_gqa=True)
    relative=float((reference.float()-actual.float()).square().mean().sqrt()/reference.float().square().mean().sqrt())
    cosine=float(torch.nn.functional.cosine_similarity(reference.float().flatten(),actual.float().flatten(),dim=0))
    if relative>.01 or cosine<.999:raise ValueError('GQA compatibility parity failure')
    records.append({'length':length,'relative_RMS':relative,'cosine':cosine})
receipt(OUT/'GQA-KERNEL-PARITY-v03.json',{'status':'PASS','source_sha256':sha(Path(__file__)),
    'repair_sha256':sha(OUT/'EXTRACTION-REPAIR-v03.json'),'controls':records})
print('GQA MATH/EFFICIENT PARITY PASS',flush=True)
