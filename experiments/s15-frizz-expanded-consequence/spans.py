"""Exact observable JSON item spans in reversible bank text; no target access."""
import re,json
WORLD_FIELDS=('observed_relations','complete_slots','gates','scheduled_observations','transition_actions','policy','tick','fact_queries','bindings')
def spans(v):
    text=v['input_text'];sections={};world=[];actions=[];goal=None;cursor=0
    for line in text.splitlines(keepends=True):
        raw=line.rstrip('\r\n')
        m=re.fullmatch(r'\[([a-z_]+)\] (.*)|([a-z_]+)(?: = |\t)(.*)',raw)
        if not m:raise ValueError('unrecognized reversible field line')
        key=m.group(1) or m.group(3);encoded=m.group(2) if m.group(1) else m.group(4)
        start=cursor+raw.index(encoded);value=json.loads(encoded)
        if value!=v[key] or key in sections:raise ValueError('observable text projection mismatch')
        entries=[]
        if isinstance(value,list):
            pos=1
            for item in value:
                while encoded[pos] in ' ,':pos+=1
                parsed,end=json.JSONDecoder().raw_decode(encoded,pos)
                if parsed!=item:raise ValueError('item boundary mismatch')
                entries.append((start+pos,start+end));pos=end
        else:entries=[(start,start+len(encoded))]
        sections[key]=entries
        if key in WORLD_FIELDS:world.extend((key,a,b) for a,b in entries)
        if key=='actions':actions=entries
        if key=='goal':goal=entries[0]
        cursor+=len(line)
    if set(sections)!=set(v)-{'input_text'} or len(actions)!=len(v['actions']) or goal is None:raise ValueError('incomplete input span contract')
    return {'world':world,'candidate':actions,'goal':goal,'bindings':sections['bindings']}
def indices(offsets,start,end):
    ix=[i for i,(a,b) in enumerate(offsets) if b>a and b>start and a<end]
    if not ix or offsets[ix[-1]][1]<end:raise ValueError('incomplete observable token span')
    return ix
