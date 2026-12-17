from optics import *
# Toy recipient treats case as significant, speaker folds it
def receive(x):
    if x=='US':return 'country'
    if x=='us':return 'pronoun'
    return 'unknown'
def emit(x,meaning,epoch,current,live,history):
    if epoch!=current or not live or not history:return 'ASK'
    if x.lower()!='us' or receive(x)!=meaning:return 'ASK'
    return x
count=Counter()
for x,meaning,current,live,history in it.product(['US','us'],['country','pronoun'],[1,2],[0,1],[0,1]):
    ans=emit(x,meaning,1,current,live,history)
    valid=current==1 and live and history and receive(x)==meaning
    assert (ans!='ASK')==valid
    count['released' if valid else 'withheld']+=1
    if current==1 and live and history and x.lower()=='us' and not valid:count['fold-only errors']+=1
print(count)
# Token checks miss cross-token composition, Unicode normalization
s=['A','\u030a'];T=lambda x:u.normalize('NFKC',x)
assert all(T(x)==x for x in s) and T(''.join(s))!=''.join(s)
print('split',ascii(s),'joined',ascii(T(''.join(s))))
# Labelled paired worlds, same text, opposing consequence. Withhold on expired provenance.
stats=Counter()
for world in range(2):
    for pair in range(32):
        expected=bool(world^(pair%2));parrot=bool(pair%2)
        stats['parrot errors']+=int(expected!=parrot)
        for live in (0,1):
            # external binary observation is stipulated to be correct here
            obs=expected if live else None
            draft='US' if obs else 'us'
            out=emit(draft,'country' if obs else 'pronoun',1,1,live,True)
            stats['refused' if out=='ASK' else 'right' if (out=='US')==expected else 'wrong']+=1
print(stats)
