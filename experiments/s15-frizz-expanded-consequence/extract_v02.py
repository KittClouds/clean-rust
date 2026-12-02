"""Versioned allocator repair; unchanged full-context surface and frozen weights."""
import extract as original
from common import *
from torch.nn.attention import sdpa_kernel, SDPBackend

BASE_FORWARD=original.forward

@torch.inference_mode()
def forward(tokenizer,tower,texts):
    # Variable full contexts can strand large cached blocks on Windows. Release
    # unused blocks between owned forwards; never change text or live tensors.
    torch.cuda.empty_cache()
    with sdpa_kernel([SDPBackend.FLASH_ATTENTION,SDPBackend.EFFICIENT_ATTENTION]):
        return BASE_FORWARD(tokenizer,tower,texts)

def main():
    original.extraction_lock()
    spec_path=OUT/'EXTRACTION-REPAIR-v02.json'
    if not spec_path.exists():
        receipt(spec_path,{'source_sha256':sha(Path(__file__)),
            'parent_spec_sha256':sha(OUT/'EXTRACTION-SPECIFICATION.json'),
            'failed_attempt_sha256':sha(OUT/'extract-execution-failure.json'),
            'change':'release unused CUDA allocator blocks between forwards; prohibit quadratic math-SDPA fallback',
            'unchanged':['weights','text','depth','pooling','menus','targets'],
            'scientific_fit_started':False})
    if read(spec_path)['source_sha256']!=sha(Path(__file__)):raise ValueError('repair source drift')
    original.forward=forward
    if '--qualify' in sys.argv:
        # Preserve v01 qualification; separately bind repaired-path qualification.
        old_receipt=original.receipt
        def repaired_receipt(p,v):
            if Path(p).name=='EXTRACTION-QUALIFICATION.json':
                p=OUT/'EXTRACTION-QUALIFICATION-v02.json';v['repair_sha256']=sha(spec_path)
            old_receipt(p,v)
        original.receipt=repaired_receipt
        original.qualify()
    else:
        if read(OUT/'EXTRACTION-QUALIFICATION-v02.json')['status']!='PASS':raise ValueError('repair unqualified')
        original.run()

if __name__=='__main__':main()
