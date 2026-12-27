"""Find a concrete observational alias, including all fifteen allowed reads."""
from verify import trials,grid_for,d,csv,json
with (d/'original.csv').open() as f:
    data=(d/'streams.bin').read_bytes()[:1024]
    g,p=grid_for(data[:-32],data[-32]==80,0)
    for r in csv.reader(f):
        stream,q,k,kind,h,arm,x,y,initial,first,n,cost,lies,m,alarm,xx,yy,prep=map(int,r)
        if stream!=0:break
        if kind!=3 or arm!=8 or lies==0 or m.bit_count()!=1:continue
        other=m.bit_length()-1
        before,s,true,fake,novel=next(v[2:] for v in trials(g,k,q*3%16) if v[:2]==(3,h))
        assert h!=other and before==g[k][other]==(x,y) and n==15
        rows=[]
        for i,row in enumerate(g):
            if i==k:continue
            assert fake[i]==row[other][1]
            rows.append([i,true[i],fake[i],row[other][1]])
        assert sum(a!=b for _,a,b,_ in rows)==lies
        witness=dict(stream=0,question=q,key=k,actual_profile=h,indistinguishable_profile=other,
            common_initial_witness=before,changed_reads=lies,columns=['key','honest','mimic','alternate_honest'],rows=rows)
        (d/'alias.json').write_text(json.dumps(witness,indent=2))
        print(h,other,lies,k,before)
        break
    else:raise AssertionError('missing data')
    assert 'witness' in locals()

