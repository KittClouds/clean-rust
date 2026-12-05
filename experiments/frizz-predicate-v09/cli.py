"""Small source-selected semantic inputs, no operational ACT authority."""
import argparse
from util import *
from native import batch
from composition import composed
from review import PROVIDERS
from ancestor import old,MODULES
from input_adapter import parser_input,provenance
from semantic_mapping import project,evidence_valid

def main():
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['compile','typed-batch']);p.add_argument('input');p.add_argument('output');p.add_argument('--provider',choices=PROVIDERS,default='reviewed');a=p.parse_args()
    out=Path(a.output)
    if a.mode=='typed-batch':
        engine=MODULES['bridge'].OLD['common'].ENGINE;old('engine_io','verify_binary',engine)
        old('engine_io','run',[engine,'batch',a.input,out],out.with_suffix('.RUN.json'));return
    r=read(a.input)
    if not {'schema','text','source_status'}<=r.keys() or set(r)-{'schema','text','source_status','kind'}:
        raise ValueError('Input ABI: schema/text/source_status and optional kind; no interpretation or target fields')
    r.update(id='public-input',family='public',source_span=dict(start=0,end=len(r['text']),quote=r['text']))
    root=out.with_name(out.name+'.work');root.mkdir(parents=True,exist_ok=False)
    scan=batch([r],root)[r['id']];got=provenance(r,composed(parser_input(dict(r,scan=scan)),a.provider))
    got['semantic_view']=project(r,got);got['evidence_valid']=evidence_valid(r,got)
    got.update(tool_execution_performed=False,not_general_document_interface=True,source_selection_supplied=True,
        no_ACT_authority=True,model_confidence_is_not_semantic_proof=True)
    write(out,got)
if __name__=='__main__':main()

