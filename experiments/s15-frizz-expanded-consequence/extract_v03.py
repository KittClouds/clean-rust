"""Windows memory-efficient GQA compatibility, versioned and parity-qualified."""
import extract as original
from common import *
from torch.nn.attention import sdpa_kernel,SDPBackend
SDPA=torch.nn.functional.scaled_dot_product_attention

def efficient_gqa(query,key,value,*args,**kwargs):
    if kwargs.pop('enable_gqa',False):
        groups=query.shape[-3]//key.shape[-3]
        if groups*key.shape[-3]!=query.shape[-3]:raise ValueError('invalid GQA groups')
        key=key.repeat_interleave(groups,dim=-3)
        value=value.repeat_interleave(groups,dim=-3)
    with sdpa_kernel(SDPBackend.EFFICIENT_ATTENTION):
        return SDPA(query,key,value,*args,**kwargs)

BASE_FORWARD=original.forward
@torch.inference_mode()
def forward(tokenizer,tower,texts):
    torch.cuda.empty_cache()
    return BASE_FORWARD(tokenizer,tower,texts)

def main():
    original.extraction_lock();spec=OUT/'EXTRACTION-REPAIR-v03.json'
    if not spec.exists():
        receipt(spec,{'source_sha256':sha(Path(__file__)),
            'parent_spec_sha256':sha(OUT/'EXTRACTION-SPECIFICATION.json'),
            'v02_repair_sha256':sha(OUT/'EXTRACTION-REPAIR-v02.json'),
            'v02_outcome':'No available fused kernel: Windows build lacks Flash and efficient SDPA requires equal head counts',
            'change':'repeat grouped K/V heads exactly; use memory-efficient SDPA; release unused allocator blocks',
            'unchanged':['Qwen weights','full text','causal attention','depth','pooling','menus','targets'],
            'scientific_fit_started':False})
    if read(spec)['source_sha256']!=sha(Path(__file__)):raise ValueError('repair drift')
    torch.nn.functional.scaled_dot_product_attention=efficient_gqa
    original.forward=forward
    if '--qualify' in sys.argv:
        emit=original.receipt
        def qualification(p,v):
            if Path(p).name=='EXTRACTION-QUALIFICATION.json':
                p=OUT/'EXTRACTION-QUALIFICATION-v03.json';v['repair_sha256']=sha(spec)
            emit(p,v)
        original.receipt=qualification;original.qualify()
    else:
        if read(OUT/'EXTRACTION-QUALIFICATION-v03.json')['status']!='PASS':raise ValueError('repair unqualified')
        original.run()
if __name__=='__main__':main()
