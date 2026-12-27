package main


// The sensor alone holds the fault and the decoy. Only values cross this boundary.
Device :: struct {
    values:[KEYS]int,
    spoof:[KEYS]int,
    behavior:int,
    first:int,
    calls,cost,changed:int,
}
sample :: proc(d:^Device,p:^Pool,t:Ticket,i:int)->int{
    assert(permitted(p,t,i)&&d.calls<15)
    if d.calls==0 {d.first=i}
    v:=d.values[i]
    if d.behavior==1&&d.calls==0||d.behavior==2&&i==d.first||d.behavior==3 {
        v=d.spoof[i]
    }
    d.changed+=int(v!=d.values[i])
    d.cost+=int(p[i].cost)
    d.calls+=1
    return v
}
Verdict :: struct {mask:Mask, conflict:bool}
investigate :: proc(g:^Predictions,p:^Pool,t:Ticket,d:^Device,input:Mask,pin,arm:int,order:[KEYS]int,parts:^Classes)->Verdict{
    m:=input
    if m==0 {return {}}
    // The first address matches the baseline when it has a legal split.
    // A second partition of the original suspects can expose a stuck first key.
    if arm>=6 {
        next:=order
        if pin>=0 {
            ticket:=t
            ticket.allowed&=~bit(pin)
            second:=compact(g,parts,p,input,ticket)[1]
            n:=1
            next[0]=pin
            if second>=0 {next[1]=second;n+=1}
            for i in order {
                if i!=pin&&i!=second {next[n]=i;n+=1}
            }
            assert(n==KEYS)
        }
        tolerant:=m
        for i in next {
            if !permitted(p,t,i) {continue}
            v:=sample(d,p,t,i)
            live:=refine(g,input,i,v)
            tolerant=(tolerant&live)|m
            m&=live
            if m==0||arm==7&&d.calls==2||arm==9&&d.calls==3 {break}
        }
        if arm>=8&&m!=0 {return {tolerant,false}}
        return {m,false}
    }
    if arm>=4 {
        for j in 0..<KEYS {
            i:=order[j] if arm==5 else j
            if !permitted(p,t,i){continue}
            v:=sample(d,p,t,i)
            m=refine(g,m,i,v)
            if arm==5&&m==0 {break}
        }
        return {m,false}
    }
    if pin<0 {return {m,false}}
    a:=sample(d,p,t,pin)
    conflict:=false
    if arm>=2 {
        b:=sample(d,p,t,pin)
        if arm==2||a!=b {
            c:=sample(d,p,t,pin)
            conflict=a!=b||a!=c
            if a!=b&&a!=c {
                if b!=c {return {0,true}}
                a=b
            }
        }
    }
    return {refine(g,m,pin,a),conflict}
}

// Low tariff first, then more distinct expected outcomes.
audit_order :: proc(p:^Pool,c:^Classes)->[KEYS]int{
    rank,order:[KEYS]int
    for row,i in c^ {
        seen:Mask
        rank[i]=int(p[i].cost)<<4
        for x in row {
            if seen&x==0 {rank[i]-=1}
            seen|=x
        }
        j:=i
        for j>0&&rank[order[j-1]]>rank[i] {order[j]=order[j-1];j-=1}
        order[j]=i
    }
    return order
}
fault :: proc(g:^Predictions,kind,i,rare:int)->Answer{
    if kind<4 {return g[i][0]}
    v:=g[i][0]
    switch kind {
    case 4: if i&1==1 {return g[i][3]}
    case 5: if i==rare {v.value=(v.value+1)&255}
    case 6: return g[(i+1)&15][0]
    case 7: v.value=99
    case 8: if i&1==1 {return none}
    }
    return v
}
// Generate the initial observation and a separate, hidden response table.
scenario :: proc(g:^Predictions,key,kind,h,rare:int)->(Answer,Device){
    d:=Device{behavior=kind,first= -1}
    before:=g[key][h] if kind<4 else fault(g,kind,key,rare)
    m:=initial(g,Ticket{key=key,observed=before})
    decoy:=h
    for j in 0..<H {
        if m&bit(j)==0 {continue}
        for i in 0..<KEYS {
            if i!=key&&g[i][j].value!=g[i][h].value {decoy=j;break}
        }
        if decoy!=h {break}
    }
    for row,i in g^ {
        v:=row[h].value if kind<4 else fault(g,kind,i,rare).value
        d.values[i]=v
        d.spoof[i]=row[decoy].value
        if kind==1||kind==2 {
            for a,j in row {
                if m&bit(j)!=0&&a.value!=v {d.spoof[i]=a.value;break}
            }
        }
    }
    return before,d
}




