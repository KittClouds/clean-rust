import numpy as np
from collections import Counter
D=1024
lut=np.exp(np.arange(16)*2j*np.pi/16).astype('complex64')
def pack(q):return (q[...,::2]<<4)|q[...,1::2]
def unpack(p):return np.stack((p>>4,p&15),axis=-1).reshape((*p.shape[:-1],D))
def bundle(z):return pack((np.rint(np.angle(z)*8/np.pi).astype('u1')%16))
def trial(seed):
    rng=np.random.default_rng(seed)
    P=pack(rng.integers(16,size=(35,D),dtype='u1'))
    R=lut[unpack(P[32:])];X=lut[unpack(P[:32])]
    ri=rng.choice([-1,1],(32,D))
    for _ in range(64):
        i,j,k=rng.choice(32,3,replace=False)
        A=[i,j,k];B=[k,j,i]
        assert np.array_equal(ri[A].sum(0),ri[B].sum(0))
        M=bundle((R*X[A]).sum(0));T=lut[unpack(M)]
        assert M.nbytes==512
        pred=np.argmax(((T*R.conj())@X.conj().T).real,axis=1)
        stats['full']+=int(np.array_equal(pred,A))
        stats['exact']+=int(list(bytes(A))==A)
        stats['swapped_same']+=int(np.array_equal(M,bundle((R*X[B]).sum(0))))
        stats['pair']+=1
    # Position permutation prevents commutative product swaps. Each row has 4 fields.
    def key(row):
        return np.prod([np.roll(X[x],83*l) for l,x in enumerate(row)],axis=0)
    for load in (4,16,32):
        for _ in range(8):
            rows=np.stack([rng.permutation(32)[:load] for _ in range(4)],axis=1)
            packed=bundle(sum(map(key,rows)));m=lut[unpack(packed)]
            corrupt=rng.choice(D,256,replace=False);m[corrupt]=rng.choice(lut,256)
            for absent in (False,True):
                target=list(rows[0,:3]);target[2]=rows[int(absent),2]
                scores=((m*key(target).conj())@np.roll(X,249,axis=1).conj().T).real/D
                j=int(scores.argmax());ok=scores[j]>=.12
                exact=[s[3] for s in rows if list(s[:3])==target]
                assert exact==([] if absent else [rows[0,3]])
                status='reject' if not ok else 'correct' if not absent and j==rows[0,3] else 'false'
                counts[load,absent,status]+=1
                checked=ok and j in exact
                hybrid[load,absent,'release' if checked else 'refuse']+=1
stats=Counter();counts=Counter();hybrid=Counter()
for seed in range(16):trial(seed)
print(stats,counts,hybrid,sep='\n')
