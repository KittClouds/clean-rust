"""Offline only. Re-derive all predicted responses and policy decisions."""
from pathlib import Path
import hashlib,csv,json,statistics as st
from collections import Counter,defaultdict
from fractions import Fraction
d=Path('C:/orraea-odin-target/temporal-reader-a004')
a=d.parent/'temporal-reader-a002'
MASK=(1<<64)-1
policies=['no_probe','cost_aware','cost_blind','singleton','repair_only']
def grid_for(log,prior,seed):
    slots={}
    writes=[]
    anchors=[0]
    for i in range(0,len(log),4):
        op,k,val,_=log[i:i+4]
        if op==87:
            anchor=anchors[-1]
            writes.append((anchor,k,(i,val)))
            j=(5*anchor+k)%16
            if j not in slots or slots[j][0]!=(anchor,k):slots[j]=((anchor,k),[])
            slots[j][1].append((i,val))
        elif op==43:anchors[-1]+=1
        elif op==45:anchors[-1]-=1
        elif op==91:anchors.append(1+i//4)
        elif op==93:anchors.pop()
        else:raise ValueError(op)
    shuffled=[x[0] for x in writes]
    state=0x17879+len(log)
    for i in reversed(range(1,len(writes))):
        state=(state*6364136223846793005+1)&MASK
        j=((state>>32)*(i+1))>>32
        shuffled[i],shuffled[j]=shuffled[j],shuffled[i]
    by=defaultdict(list)
    mis=defaultdict(list)
    flat=defaultdict(list)
    for (anchor,key,pair),other in zip(writes,shuffled):
        by[anchor,key].append(pair)
        mis[other,key].append(pair)
        flat[key].append(pair)
    def select(seq):
        if not seq:return (-1,-1)
        if not prior:return seq[0]
        return next((x for x in seq[1:] if x[1]!=seq[0][1]),(-1,-1))
    grid=[]
    costs=[]
    state=seed+90137
    for key in range(16):
        state=(state*6364136223846793005+1442695040888963407)&MASK
        costs.append(1<<(state>>62))
        def top(b,reverse=True):
            seq=[]
            for anchor in reversed(anchors):
                ls=b[anchor,key]
                seq.extend(ls[-4:][::-1] if reverse else ls[:4])
            return seq[:4]
        v=[]
        for anchor in reversed(anchors):
            tag,items=slots.get((5*anchor+key)%16,(None,[]))
            if tag==(anchor,key):
                v=items[::-1]
                break
        norm=top(by)
        grid.append([select(norm),select(flat[key][-4:][::-1]),select(v),select(top(mis)),select(top(by,False)),select(norm if key&1 else []),select(norm[:1])])
    return grid,costs
