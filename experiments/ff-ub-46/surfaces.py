"""Query-anchor release. Every public surface is applied before tokenization."""
import re
from common import stable,canonical_sha,FORMS
from runtime import coordinates,language

SURFACES=('A','B','C','D')
ANCHORS={'A':(0,1),'B':(80,1),'C':(0,81),'D':(80,81),'LEGACY':(0,1)}

def mapping(row,current,surface):
    base=coordinates(row,current)
    if surface=='LEGACY': return base
    # Reuse UB45's exact public permutation algorithm before its +40 alias shift.
    shift=1+stable(['FF45-B-rotation-v01',row['family_id'],current,row['goal']])%37
    current_alias,goal_alias=ANCHORS[surface]
    result={}
    for entity,name in base.items():
        n=int(name[6:])
        alias=current_alias if n==0 else goal_alias if n==1 else 42+(n-2+shift)%38
        result[entity]='Entity'+str(alias)
    assert len(set(result.values()))==40
    return result

def anchor_packet(packet,surface):
    current_alias,goal_alias=ANCHORS[surface]
    def rename(match):
        n=int(match.group(1));return 'Entity'+str(current_alias if n==0 else goal_alias if n==1 else n)
    return {k:re.sub(r'Entity(\d+)',rename,v) for k,v in packet.items()}

def packets(row,current,surface,condition):
    m=mapping(row,current,surface); c,g=ANCHORS[surface]
    question=f'Which premise gives the immediate container of Entity{c}? The goal is Entity{g}.'
    forms=row['public_statement_forms'] if condition=='mixed' else [condition]*len(row['facts'])
    result=[]
    for j,f in enumerate(row['facts']):
        r=language().render(int(m[f['child']][6:]),int(m[f['parent']][6:]),forms[j])
        # Only the two literal query-role identifiers change; template and pooling stay fixed.
        r['question']=question;r['text']='Premise: '+r['fact']+'\nQuestion: '+question
        result.append(dict(premise_id=f['premise_id'],form=forms[j],**r))
    return result

def signature(tokenizer,packet):
    b=tokenizer(packet['text'],truncation=False,return_offsets_mapping=True,return_special_tokens_mask=True)
    offsets=b['offset_mapping']; identifiers=[]
    for match in re.finditer(r'Entity(\d+)',packet['text']):
        pieces=[i for i,(a,z) in enumerate(offsets) if z>match.start() and a<match.end()]
        identifiers.append(dict(identifier=match.group(),alias=int(match.group(1)),char_span=list(match.span()),
            token_positions=pieces,piece_count=len(pieces)))
    a=len('Premise: ');z=a+len(packet['fact']);q=len('Premise: '+packet['fact']+'\nQuestion: ')
    premise=[i for i,(x,y) in enumerate(offsets) if y>a and x<z and not b['special_tokens_mask'][i]]
    question=[i for i,(x,y) in enumerate(offsets) if y>q and not b['special_tokens_mask'][i]]
    assert len(b['input_ids'])<=2048 and premise and question
    return dict(token_ids=b['input_ids'],token_offsets=[list(v) for v in offsets],length=len(b['input_ids']),
        identifiers=identifiers,premise_token_positions=premise,question_token_positions=question,
        truncation=False,count_signature=[len(b['input_ids']),[v['piece_count'] for v in identifiers]])
