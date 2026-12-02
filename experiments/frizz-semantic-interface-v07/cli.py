"""Executable adapter; original typed bytes go straight to the sealed engine."""
import argparse
from util import *
from bridge import old,OLD
from engine import compile_input,integrate
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['compile','nl','nl-batch','typed-batch']);p.add_argument('input');p.add_argument('output');a=p.parse_args()
    inp=Path(a.input);out=Path(a.output)
    if a.mode=='typed-batch':
        old('engine_io','verify_binary',OLD['common'].ENGINE)
        old('engine_io','run',[OLD['common'].ENGINE,'batch',inp,out],out.with_suffix('.RUN.json'))
    elif a.mode=='compile':write(out,compile_input(read(inp)))
    else:
        work=out.with_name(out.name+'.work');work.mkdir(parents=True,exist_ok=False)
        envs=list(lines(inp)) if a.mode=='nl-batch' else [read(inp)];got=integrate(envs,work)
        if a.mode=='nl-batch':jsonl(out,got)
        else:write(out,got[0])
