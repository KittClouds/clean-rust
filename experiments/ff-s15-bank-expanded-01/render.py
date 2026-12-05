"""Versioned, reversible observations. No label-bearing renderer branches."""
from campaign import *

FAMILIES=('ledger','cards','compact','reverse-ledger')
def render(obs,family):
    # Structured relations are first-class deployment inputs, not truth metadata.
    # The text channel is an independently reversible rendering of exactly them.
    names={b['id']:b['name'] for b in obs['bindings']}
    lines=[]
    for key,value in obs.items():
        encoded=json.dumps(value,sort_keys=True,ensure_ascii=False,separators=(',',':'))
        if family=='ledger':line=f'{key} = {encoded}'
        elif family=='cards':line=f'[{key}] {encoded}'
        elif family=='compact':line=f'{key}\t{encoded}'
        else:line=f'{key} = {encoded}'
        lines.append(line)
    if family=='reverse-ledger':lines.reverse()
    text='\n'.join(lines)
    if parse(text,family)!=obs:raise AssertionError('Renderer failed roundtrip')
    return {**obs,'input_text':text}

def parse(text,family):
    result={}
    for line in text.splitlines():
        if family=='cards':key,encoded=line[1:].split('] ',1)
        elif family=='compact':key,encoded=line.split('\t',1)
        else:key,encoded=line.split(' = ',1)
        if key in result:raise ValueError('Duplicate observation field')
        result[key]=json.loads(encoded)
    return result

def pair_families(split,stage,index):
    # Every cell has all renderer families, with no dependency on labels.
    offset=index%len(FAMILIES)
    return FAMILIES[offset],FAMILIES[(offset+1)%len(FAMILIES)]
