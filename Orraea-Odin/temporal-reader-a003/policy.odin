package main
import f "../forage_law/v02/src"
import cr "../credit_law/src"

Mask :: u32
ALL :: Mask((1<<H)-1)
bit :: proc(i:int)->Mask{return 1<<uint(i)}
popcount :: proc(m:Mask)->int{return cr.pop(int(m))}
unique :: proc(m:Mask)->int{
    if m==0||m&(m-1)!=0 {return -1}
    for i in 0..<H {if m==bit(i){return i}}
    return -1
}
Ticket :: struct {key:int, observed:Answer, allowed:Mask, budget:int}
Pool :: [KEYS]f.Probe_Coord
Choices :: [4]int
tariffs :: proc(seed:int)->Pool{
    pool:Pool
    // Synthetic published price schedule, independent of the hidden fault.
    x:=u64(seed+90137)
    for &v,key in pool {
        x=x*6364136223846793005+1442695040888963407
        v={i32(key),0,0,i32(1<<uint(x>>62))}
    }
    return pool
}
initial :: proc(grid:^Predictions,t:Ticket)->Mask{
    mask:Mask
    for v,h in grid[t.key] {if same(t.observed,v){mask|=bit(h)}}
    return mask
}
refine :: proc(grid:^Predictions,mask:Mask,k,y:int)->Mask{
    keep:Mask
    for a,h in grid[k] {if a.value==y {keep|=bit(h)}}
    return mask&keep
}
permitted :: proc(pool:^Pool,t:Ticket,i:int)->bool{
    return i!=t.key&&t.allowed&bit(i)!=0&&pool[i].cost>0&&int(pool[i].cost)<=t.budget
}
choose :: proc(grid:^Predictions,pool:^Pool,mask:Mask,t:Ticket,frame:^f.Frame)->Choices{
    result:=Choices{-1,-1,-1,-1}
    if popcount(mask)<2{return result}
    losses:[H]int
    for &l,h in losses {l=int(mask&bit(h)==0)}
    frame.total,frame.best,frame.second=f.compute_hyp_weights_q16(losses[:],0,true,frame.ws[:])
    for row,i in grid^ {
        frame.quar[i]= !permitted(pool,t,i)
        for v,h in row {frame.pred[i][h]=v.value}
    }
    for j in 1..=2 {
        key,gain:=f.pick_probe_v3(frame,pool[:],H,{use_costs=j==1},false)
        if key>=0&&gain>0 {result[j]=key}
    }
    // Optimize the one-shot objective directly. Maximize singleton worlds
    // under equal priors, then minimize tariffs. Skip guaranteed non-resolution.
    best:=0
    for i in 0..<KEYS {
        if frame.quar[i] {continue}
        singles:=0
        for v,h in grid[i] {
            if mask&bit(h)!=0&&unique(refine(grid,mask,i,v.value))>=0 {singles+=1}
        }
        if singles>best||singles==best&&singles>0&&pool[i].cost<pool[result[3]].cost {
            best=singles
            result[3]=i
        }
    }
    return result
}

// Compile response equivalence sets once per stream. No actual probe data.
Classes :: [KEYS][H]Mask
classes :: proc(g:^Predictions)->Classes{
    c:Classes
    for row,i in g^ {
        for a,h in row {c[i][h]=refine(g,ALL,i,a.value)}
    }
    return c
}
compact :: proc(g:^Predictions,c:^Classes,pool:^Pool,mask:Mask,t:Ticket)->Choices{
    r:=Choices{-1,-1,-1,-1}
    live:=popcount(mask)
    if live<2 {return r}
    best_n,best_d,best_s: [2]int
    best_d={1,1}
    best:=0
    for row,i in c^ {
        if !permitted(pool,t,i) {continue}
        lo,hi,mx,singles:=256,-2,0,0
        for group,h in row {
            if mask&bit(h)==0 {continue}
            n:=popcount(group&mask)
            mx=max(mx,n)
            singles+=int(n==1)
            lo=min(lo,g[i][h].value)
            hi=max(hi,g[i][h].value)
        }
        gain:=live-mx
        if gain==0 {continue}
        for j in 0..<2 {
            cost:=int(pool[i].cost) if j==0 else 1
            a,b:=gain*best_d[j],best_n[j]*cost
            if a>b||a==b&&hi-lo>best_s[j] {
                best_n[j],best_d[j],best_s[j]=gain,cost,hi-lo
                r[j+1]=i
            }
        }
        if singles>best||singles==best&&singles>0&&pool[i].cost<pool[r[3]].cost {
            r[3]=i;best=singles
        }
    }
    return r
}

