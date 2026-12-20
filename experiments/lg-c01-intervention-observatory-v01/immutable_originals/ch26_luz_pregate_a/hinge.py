"""Put the discovered patch, historical uncertainty, and recipient into one loop."""
from second import *
import json
from collections import Counter
def save(p):
    X,C=a.stream(0,0)
    (p/'replay').write_bytes(a.archive(X,C,'Inventor',0))
    # identical surviving bytes from two worlds. Replay deliberately expired.
    for i,x in enumerate((' 0','0 ')):
        (p/str(i)).write_bytes(json.dumps([1,x.strip(),a.signature(x),1,'expired']).encode())
    print('archive PID',a.os.getpid())
def repair(p):
    _,rows,raw=a.wake((p/'replay').read_bytes())
    y=a.goals(0)[0]
    samples=[(rows[j][0],ordered(x,rows[j][0]),y(x)) for j,x in raw.items()]
    h=a.synth(samples)
    # Generate a challenge from competing consistent programs by maximizing dissent.
    G=set().union(*(f for t,f,b in samples))
    V=[g for g in sorted(G,key=lambda g:(cost2(g),g)) if all((g in f)==b for t,f,b in samples)]
    def split(x):
        z=sum(g in ordered(x,x.strip()) for g in V)
        return min(z,len(V)-z)
    # Whole Latin-1 mutator, ordered by scalar. Reader queries are free in this pilot.
    q=max((chr(i)+'999' for i in range(256)),key=split)
    assert split(q)>0
    V=[g for g in V if (g in ordered(q,q.strip()))==y(q)]
    assert len(V)==1
    # Transmit both the old and new policy for paired evaluation only.
    (p/'policy').write_text(json.dumps([h[0],V[0],q,2]))
    (p/'replay').unlink()
    print('repair PID',a.os.getpid(),h,V,'question',ascii(q))
def speak(p):
    print('speaker PID',a.os.getpid())
    assert not (p/'replay').exists()
    old,new,q,epoch=json.loads((p/'policy').read_text())
    y=a.goals(0)[0]
    stats=Counter()
    for i in ('0','1'):
        ep,t,v,tag,state=json.loads((p/i).read_bytes())
        # Proof of ambiguity by synthesizing two compatible worlds.
        opts={y(x) for x in (' '+t,t+' ') if x.strip()==t and a.signature(x)==v and tag==1}
        assert len(opts)==2 and ep<epoch and state=='expired'
        stats['old historical ASK']+=1
    assert (p/'0').read_bytes()==(p/'1').read_bytes()
    for stem in ('507','609','718','831'):
        # unseen Unicode whitespaces including compound margins
        chars=['']+[chr(i) for i in range(0x110000) if chr(i).isspace()]
        for l,m in it.product(chars,repeat=2):
            x=l+m+stem;t=x.strip();f=ordered(x,t)
            if x==q:continue
            for name,g in [('initial',tuple(old)),('challenged',tuple(new))]:
                # live external decision commits literal prefix absent. Candidate fiber is untrusted.
                approved=g not in f
                stats[name+' wrong releases opposite commitment']+=int(not approved and not y(x))
                stats[name+' valid releases opposite commitment']+=int(not approved and y(x))
                stats[name+' valid releases']+=int(approved and not y(x))
                stats[name+' wrong releases']+=int(approved and y(x))
                stats[name+' needless blocks']+=int(not approved and not y(x))
                stats[name+' correct blocks']+=int(not approved and y(x))
    print(stats)
if __name__=='__main__':
    if len(sys.argv)>1:globals()[sys.argv[1]](Path(sys.argv[2]))
    else:
        with tempfile.TemporaryDirectory() as p:
            for m in ['save','repair','speak']:subprocess.run([sys.executable,__file__,m,p],check=True)
