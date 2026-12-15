"""Source-selected adapter, not a general raw-document language interface."""
import argparse,tempfile
from common import *
from run import scanner,integrate
from compose import composed,frame
from bridge import old,OLD
def main():
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['assertion','frame','typed-batch']);p.add_argument('input');p.add_argument('output');p.add_argument('--provider',choices=['legacy','leaf','nli-unique','nli-joint','hybrid','stacked'],default='legacy');a=p.parse_args()
    out=Path(a.output)
    if a.mode=='typed-batch':
        engine=OLD['common'].ENGINE;old('engine_io','verify_binary',engine)
        old('engine_io','run',[engine,'batch',a.input,out],out.with_suffix('.RUN.json'));return
    r=read(a.input);root=out.with_name(out.name+'.work');root.mkdir(parents=True,exist_ok=False)
    if a.mode=='assertion':
        if set(r)!={'schema','text','source_status'}:raise ValueError('Assertion ABI is exactly schema/text/source_status; source selection is externally supplied')
        inp=dict(r,id='public-assertion',source_span=dict(start=0,end=len(r['text']),quote=r['text']))
        inp['scan']=scanner([inp],root)[inp['id']];write(out,composed(inp,a.provider))
    else:
        if set(r)!={'schema','blocks'}:raise ValueError('Frame ABI is exactly schema/blocks; selected block statuses are fixtures')
        row=dict(r,id='public-frame',unsupported_source_selection=[])
        blocks=[dict(id='public-frame:block:'+str(i),schema=r['schema'],**b) for i,b in enumerate(r['blocks'])]
        c=frame(row,a.provider,scanner(blocks,root))
        compiled=dict(interpretation_status=c['status'],execution_status='PENDING_TYPED_VALIDATION' if c['typed_frame'] else 'BLOCKED',typed_frame=c['typed_frame'],issues=c['issues'])
        result=integrate([compiled],root/'engine')[0]
        result.update(source_selection_supplied=True,not_general_document_interface=True,block_results=c['blocks'],tool_execution_performed=False)
        write(out,result)
if __name__=='__main__':main()
