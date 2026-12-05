"""English projection of public observations, not a world generator."""
import random
from common import stable

NAMES = ('Mira Nolan Lena Owen Iris Theo Cora Ezra Ada Hugo Vera Leon Nora Eli '
         'Sana Ivan Rhea Arlo Maya Finn Lyra Jude Esme Milo Anya Seth Lila Zane '
         'Rina Luca Kira Omar Nia Evan Tess Noel Alma Remy Yara Dean Faye Joel '
         'Kaia Ross Wren Alec Cleo Nico Opal Reid Zara Asha IrisVale Felix '
         'Juno Kian Lara Pax Rosa Soren Talia Veda Wynn Xena').split()
NOVEL = ('Aster Briar Calyx Doria Elowen Faron Galen Halix Iskra Jorin Kelda '
         'Lumen Mavren Nerix Orien Pellar Quorin Rellix Sylven Torin Ulmar '
         'Vaela Wystan Xoria Ylva Zorven').split()

def keys(o):
    result={tuple([r['predicate'],*r['args']]) for r in o['observed_relations'] if r['polarity']}
    result.update(tuple(s['key']) for s in o['scheduled_observations']
                  if s['valid_from']<=o['tick'] and (s['valid_to'] is None or o['tick']<s['valid_to']))
    return result

def names_for(o, identity, renamed=False):
    entities=sorted(b['id'] for b in o['bindings'])
    pool=[f'{n}{i}' if i else n for i in range(3) for n in NOVEL] if renamed else list(NAMES)
    assert len(pool)>=len(entities)
    random.Random(stable(identity+':names')).shuffle(pool)
    return dict(zip(entities,pool))

def statement(k,n,style=0):
    pred,*a=k
    if pred=='AT':
        x,y=map(n.get,a)
        return f'{x} is at {y}.' if not style else f'{y} is where {x} is located.'
    if pred=='HOLDS':
        x,y=map(n.get,a)
        return f'{x} holds {y}.' if not style else f'{y} is in the possession of {x}.'
    if pred=='CONTAINS':
        x,y=map(n.get,a)
        return f'{y} is inside {x}.' if not style else f'{x} contains {y}.'
    if pred=='STATE':
        x,field,value=a
        return f'{n[x]} is {value}.' if not style else f'The {field} state of {n[x]} is {value}.'
    if pred=='CONNECTED':
        return f'A route leads from {n[a[0]]} to {n[a[1]]}.'
    return None

def question(key,negative,n,style=0):
    pred,*a=key
    if pred=='AT':
        core=f'{n[a[0]]} is at {n[a[1]]}'
        direct=f'Is {n[a[0]]} {"not " if negative else ""}at {n[a[1]]}?'
    elif pred=='HOLDS':
        core=f'{n[a[0]]} holds {n[a[1]]}'
        direct=f'Does {n[a[0]]} {"not " if negative else ""}hold {n[a[1]]}?'
    else:
        core=f'{n[a[0]]} is {a[2]}'
        direct=f'Is {n[a[0]]} {"not " if negative else ""}{a[2]}?'
    return direct if not style else f'Is the claim that {core} {"false" if negative else "true"}?'

def render(o,key,negative,identity,variant='base'):
    style=int(variant=='paraphrase');n=names_for(o,identity,variant=='renamed')
    statements=[statement(k,n,style) for k in sorted(keys(o)) if k[0] in ('AT','HOLDS','CONTAINS','STATE')]
    locations=sorted(n[s[1]] for s in o['complete_slots'] if s[0]=='location')
    state=sorted(f"{n[s[1]]}'s {s[2]}" for s in o['complete_slots'] if s[0]=='state')
    if not style:
        intro='These are the available reports. Activity reports use the labels active and inactive; openness reports use open and closed.'
        closure=['Location and possession records are complete for these items: '+(', '.join(locations) or 'none')+'.',
                 'State records are complete for: '+(', '.join(state) or 'none')+'.',
                 'For a complete item record, an unlisted location or holder is ruled out. For a complete state record, an unlisted state is ruled out. Other records are incomplete; an unreported claim about them remains unknown.']
    else:
        intro='The following observations are available. Activity reports may describe active or inactive states, and openness reports may describe open or closed states.'
        closure=['The complete location/holder inventories cover: '+(', '.join(locations) or 'none')+'.',
                 'The complete state inventories cover: '+(', '.join(state) or 'none')+'.',
                 'No unlisted location, holder, or state holds in its complete inventory. Inventories not listed as complete are partial: absence of a report there does not establish falsity.']
    if variant=='distractors':
        statements += [statement(k,n) for k in sorted(keys(o)) if k[0]=='CONNECTED'][:5]
        statements += ['The report was copied onto a gray clipboard.', 'A heading on the page reads: routine inventory.']
    random.Random(stable(identity+':order'+str(style))).shuffle(statements)
    q=question(key,negative,n,style)
    return {'observation_text':' '.join([intro,*statements,*closure]),'question':q,
            'text':'Observation: '+' '.join([intro,*statements,*closure])+'\nQuestion: '+q,
            'entity_names':n}
