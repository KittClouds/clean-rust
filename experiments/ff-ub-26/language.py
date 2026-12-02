"""Input-only finite renderers and independent direction/equivalence checks."""
import re

QUESTION='Which premise gives the immediate container of Entity0? The goal is Entity1.'
PATTERNS=(
    (re.compile(r'Entity(\d+) is immediately inside Entity(\d+)\.'),False),
    (re.compile(r'Entity(\d+) immediately contains Entity(\d+)\.'),True),
    (re.compile(r'Entity(\d+) is immediately contained by Entity(\d+)\.'),False))

def render(a,b,arm):
    if arm=='original': fact=f'Entity{a} is immediately inside Entity{b}.'
    elif arm=='contains': fact=f'Entity{b} immediately contains Entity{a}.'
    elif arm=='passive': fact=f'Entity{a} is immediately contained by Entity{b}.'
    else: raise ValueError(arm)
    return dict(text='Premise: '+fact+'\nQuestion: '+QUESTION,fact=fact,question=QUESTION)

def parse(fact):
    matches=[]
    for pattern,reverse in PATTERNS:
        m=pattern.fullmatch(fact)
        if m:
            a,b=map(int,m.groups()); matches.append((b,a) if reverse else (a,b))
    assert len(matches)==1,(fact,matches)
    return matches[0]

def test():
    for a in range(40):
        for b in range(40):
            if a==b: continue
            for arm in ('original','contains','passive'): assert parse(render(a,b,arm)['fact'])==(a,b)
    for bad in ('Entity1 contains Entity2.','Entity1 is inside Entity2.','Entity1 is not immediately inside Entity2.'):
        try: parse(bad)
        except AssertionError: pass
        else: raise AssertionError('ambiguous/out-of-contract input accepted')
    return dict(direction_roundtrips=40*39*3,rejected_ambiguous_or_negative_examples=3)
