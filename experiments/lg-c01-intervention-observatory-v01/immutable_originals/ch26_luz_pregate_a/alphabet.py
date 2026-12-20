"""Build empirical witness sets for a finite bank. Python 3.12.16."""
import itertools as it, sys,unicodedata as ud
import numpy as np
names=sorted(s for s in dir(str) if s.startswith('is'))
ops=[getattr(str,s) for s in names]
def bits(s):return tuple(int(f(s)) for f in ops)
def panels():
    pool={}
    for n in range(sys.maxunicode+1):
        if 0xd800<=n<=0xdfff:continue
        s=chr(n)
        pool.setdefault(tuple(f(s) for f in ops),s)
    rank=lambda s:(not s.isprintable(),not s.isascii(),len(s),s)
    def expand(strings):
        r={}
        for s in strings:
            b=bits(s)
            if b not in r or rank(s)<rank(r[b]):r[b]=s
        return sorted(r.values(),key=rank)
    ab=list(map(chr,range(128)))
    ascii_set=['']+ab+[a+b for a in ab for b in ab]
    u=list(pool.values())
    return expand(ascii_set),expand(u+ascii_set),expand(u+[a+b for a in u for b in u]+ascii_set)
def search(words,verbose=False):
    out=list(zip(*map(bits,words)))
    H=set(out)
    print('response types',len(words),'distinct columns',len(H),'ties',[[s for s,row in zip(names,out) if row==h] for h in sorted(H) if out.count(h)>1])
    cuts=[sum((a!=b)<<j for j,(a,b) in enumerate(it.combinations(row,2))) for row in map(bits,words)]
    full=0
    for x in cuts:full|=x
    for d in range(1,13):
        for ch in it.combinations(range(len(words)),d):
            mask=0
            for i in ch:mask|=cuts[i]
            if mask==full:
                sub=[words[i] for i in ch]
                print('minimum panel',d,sub)
                if verbose:
                    for w in sub:print(ascii(w),bits(w))
                return sub
if __name__=='__main__':
    print(sys.version,ud.unidata_version,names)
    for panel in panels():search(panel,True)
