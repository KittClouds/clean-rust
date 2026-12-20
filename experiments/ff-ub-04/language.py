"""Three new controlled-English renderings of unchanged public observations."""
import random
import re
from common import stable,frozen

FACTS={
 'AT':['The location log places {x} at {y}.',"{x}'s recorded location is {y}.",'A report locates {x} at {y}.'],
 'HOLDS':['The possession register lists {y} under holder {x}.','{x} is recorded as holding {y}.',"{y}'s recorded holder is {x}."],
 'CONTAINS':['The contents of {x} include {y}.','{x} has {y} within it.','The container recorded for {y} is {x}.'],
 'STATE':['The record marks {x} as {value} for {field}.','For {x}, the {field} entry reads {value}.','{x} has a reported {field} value of {value}.']}
LOC=['Files giving each item\'s location or who holds it are exhaustive for: ',
     'All locations and holders have been listed for these items: ',
     'The item-location and item-holder lists are exhaustive for: ']
STATE=['Exhaustive state files are supplied for: ','All recorded state fields have been listed for: ',
       'The state-value lists are exhaustive for these fields: ']
RULES=['Treat an unlisted fact in an exhaustive file as false. Elsewhere, a missing report leaves the claim undecided.',
       'A missing entry rules out a claim only when its corresponding record is exhaustive. An absent entry in a partial record settles nothing.',
       'An exhaustive list excludes anything it does not mention. Any record not declared exhaustive may omit facts, so silence in that record means the answer is unknown.']
INTRO=['Here is the current report.','Read these recorded observations.','This log describes the available evidence.']

def question(key,negative,n,style):
    p,*a=key;x=n[a[0]];neg='not ' if negative else ''
    if style==0:
        if p=='AT':return f'Is {x} {neg}located at {n[a[1]]}?'
        if p=='HOLDS':return f'Is {n[a[1]]} {neg}held by {x}?'
        return f'Does {x} {neg}have the state {a[2]}?'
    if style==1:
        if p=='AT':return f'Is {n[a[1]]} {neg}the location of {x}?'
        if p=='HOLDS':return f'Is {x} {neg}the holder of {n[a[1]]}?'
        return f'Is {x} currently {neg}{a[2]}?'
    core=f'{x} is at {n[a[1]]}' if p=='AT' else f'{x} holds {n[a[1]]}' if p=='HOLDS' else f'{x} is {a[2]}'
    return f'Is it {"incorrect" if negative else "correct"} that {core}?'

def render(observation,case,style):
    n=case['entity_names'];facts=frozen('english').keys(observation)
    rng=random.Random(stable(case['root_id']+':training-language:'+str(style)))
    lines=[]
    for key in sorted(facts):
        p,*a=key
        if p not in FACTS:continue
        args={'x':n[a[0]]}
        if p=='STATE':args.update(field=a[1],value=a[2])
        else:args['y']=n[a[1]]
        lines.append(FACTS[p][rng.randrange(3)].format(**args))
    rng.shuffle(lines);closed_style=(style+stable(case['root_id'])%3)%3
    loc=sorted(n[s[1]] for s in observation['complete_slots'] if s[0]=='location')
    state=sorted(n[s[1]]+"'s "+s[2] for s in observation['complete_slots'] if s[0]=='state')
    lines += [LOC[closed_style]+(', '.join(loc) or 'none')+'.',
              STATE[closed_style]+(', '.join(state) or 'none')+'.',RULES[closed_style]]
    obs=' '.join([INTRO[style],*lines]);q=question(case['query'],case['negative'],n,style)
    return {'observation_text':obs,'question':q,'text':'Observation: '+obs+'\nQuestion: '+q,
            'rendering_index':style+1,'case_id':case['case_id']+f':train-language-{style+1}'}

def decode(rendered,names):
    """Replay the finite projection grammar into facts/completeness/query."""
    inverse={v:k for k,v in names.items()};facts=set();closed=set()
    text=rendered['observation_text']
    for p,templates in FACTS.items():
        for template in templates:
            fields=re.findall(r'\{(\w+)\}',template)
            pattern=re.escape(template)
            for field in fields:pattern=pattern.replace(re.escape('{'+field+'}'),f'(?P<{field}>[A-Za-z0-9]+)')
            for m in re.finditer(pattern,text):
                d=m.groupdict()
                facts.add((p,inverse[d['x']],d['field'],d['value']) if p=='STATE' else (p,inverse[d['x']],inverse[d['y']]))
    for prefix in LOC:
        m=re.search(re.escape(prefix)+r'([^.]*)\.',text)
        if m and m[1]!='none':closed.update(('location',inverse[x]) for x in m[1].split(', '))
    for prefix in STATE:
        m=re.search(re.escape(prefix)+r'([^.]*)\.',text)
        if m and m[1]!='none':
            for entry in m[1].split(', '):
                name,field=entry.split("'s ");closed.add(('state',inverse[name],field))
    patterns=[
      ('AT',r'Is (?P<x>\w+) (?P<neg>not )?located at (?P<y>\w+)\?',False),
      ('HOLDS',r'Is (?P<y>\w+) (?P<neg>not )?held by (?P<x>\w+)\?',False),
      ('STATE',r'Does (?P<x>\w+) (?P<neg>not )?have the state (?P<v>\w+)\?',False),
      ('AT',r'Is (?P<y>\w+) (?P<neg>not )?the location of (?P<x>\w+)\?',False),
      ('HOLDS',r'Is (?P<x>\w+) (?P<neg>not )?the holder of (?P<y>\w+)\?',False),
      ('STATE',r'Is (?P<x>\w+) currently (?P<neg>not )?(?P<v>\w+)\?',False),
      ('AT',r'Is it (?P<neg>incorrect|correct) that (?P<x>\w+) is at (?P<y>\w+)\?',True),
      ('HOLDS',r'Is it (?P<neg>incorrect|correct) that (?P<x>\w+) holds (?P<y>\w+)\?',True),
      ('STATE',r'Is it (?P<neg>incorrect|correct) that (?P<x>\w+) is (?P<v>\w+)\?',True)]
    for pred,pattern,assertion in patterns:
        m=re.fullmatch(pattern,rendered['question'])
        if m:
            d=m.groupdict();negative=d['neg']=='incorrect' if assertion else bool(d['neg'])
            q=(pred,inverse[d['x']],('activation' if d['v'] in ('active','inactive') else 'openness'),d['v']) if pred=='STATE' else (pred,inverse[d['x']],inverse[d['y']])
            return facts,closed,q,negative
    raise ValueError(rendered['question'])
