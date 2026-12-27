package main
import "core:time"

structural :: proc(p:^Probe,key,k:int,prior:bool,before:Answer,tmp:[]Patch)->Decision{
    if prior&&k==1&&before.pos<0 {
        // K=4 is a distinct evaluation. No additional read in this contract.
        return Decision{strict=before,expanded=before,code=Budget}
    }
    r:=p.observed
    candidates:[N]Answer
    eligible:[N]bool
    if r.bank.dv>0 {
        candidates[Eviction],eligible[Eviction]=recover_slot(p,key,prior,k)
    }
    if r.entries!=nil {
        index:=Context if p.misbound else Ranking
        candidates[index]=query(p.ordered,6,key,k,prior)
        eligible[index]=true
    }
    if r.patches!=nil {
        candidates[Coverage],eligible[Coverage]=repair_mask(p,key,k,prior,tmp)
    }
    mask:=0
    for item,i in candidates {
        if eligible[i]&&!same(item,before) {mask|=1<<uint(i)}
    }
    if mask==0 {return Decision{strict=before,expanded=before,code=Clean}}
    return attribute(before,candidates,mask)
}


oldest :: proc(r:^Reader,key,k:int,prior:bool)->Answer{
    s:=Search{q=features(key)}
    for &x in s.ids {x= -1}
    for e in r.entries[:r.count] {
        v:=features(int(r.log[e.pos+1]))
        weights:=[1]i32{1}
        sc,_:=exact_multihead_key_score(s.q[:],weights[:],v[:],1,4)
        if sc!=4 {continue}
        for d:=r.depth;d>=0;d-=1 {
            if r.stack[d]==e.anchor {
                topk_insert(s.scores[:],s.ids[:],k,(i64(d+1)<<20)-i64(e.pos),int(e.pos))
                break
            }
        }
    }
    for pos,j in s.ids[:k] {
        if pos<0 {break}
        if !prior||r.log[pos+2]!=r.log[s.ids[0]+2] {return {pos,int(r.log[pos+2]),j+1,0}}
    }
    return none
}



H :: 7
KEYS :: 16
Worlds :: [H]Reader
Predictions :: [KEYS][H]Answer
Profiles := [H]int{3,1,2,5,10,11,12}

construct :: proc(r:^Reader,src:[]u8,h:int){
    mode:=Profiles[h]
    arm:=mode
    if mode==10||mode==12 {arm=3}
    if mode==11 {arm=4}
    n:=len(src)>>2
    if arm==4 {r.patches=make([]Patch,n)}
    else if arm!=2 {r.entries=make([]Entry,n)}
    build(r,src,arm)
    if mode==11 {for &v in r.patches[:r.count] {v.mask&=0xaaaa}}
}
dispose :: proc(r:^Reader){
    if r.entries!=nil {delete(r.entries)}
    if r.patches!=nil {delete(r.patches)}
}
respond :: proc(r:^Reader,h,key:int,prior:bool)->Answer{
    mode:=Profiles[h]
    if mode==10 {return oldest(r,key,4,prior)}
    if mode==11 {return query(r,4,key,4,prior)}
    if mode==12 {return query(r,3,key,1,prior)}
    return query(r,mode,key,4,prior)
}

// Offline predictor. Build all key-conditioned rankings in a single traversal.
admit_hit :: proc(s:^Search,r:^Reader,pos:int,a:i32,reverse:bool){
    v:=features(int(r.log[pos+1]))
    weights:=[1]i32{1}
    sc,_:=exact_multihead_key_score(s.q[:],weights[:],v[:],1,4)
    if sc!=4 {return}
    for d:=r.depth;d>=0;d-=1 {
        if r.stack[d]!=a {continue}
        recency:= -pos if reverse else pos
        topk_insert(s.scores[:],s.ids[:],4,(i64(d+1)<<20)+i64(recency),pos)
        break
    }
}
compile_grid :: proc(w:^Worlds,prior:bool,grid:^Predictions){
    for &r,h in w^ {
        if h==2 {
            for key in 0..<KEYS {grid[key][h]=recall(&r,key,prior,4,false)}
            continue
        }
        searches:[KEYS]Search
        for &s,key in searches {
            s.q=features(key)
            for &id in s.ids {id= -1}
        }
        if h==5 {
            for p in r.patches[:r.count] {
                for z in 0..<int(p.count) {
                    pos:=int(p.pos)+4*z
                    key:=int(r.log[pos+1])
                    if p.mask&(1<<uint(key))!=0 {admit_hit(&searches[key],&r,pos,p.anchor,false)}
                }
            }
        } else {
            for e in r.entries[:r.count] {
                pos:=int(e.pos)
                admit_hit(&searches[int(r.log[pos+1])],&r,pos,e.anchor,h==4)
            }
        }
        for &s,key in searches {
            grid[key][h]=none
            for pos,j in s.ids[:4] {
                if pos<0||h==6&&j>0 {break}
                if !prior||r.log[s.ids[0]+2]!=r.log[pos+2] {
                    grid[key][h]={pos,int(r.log[pos+2]),j+1,0}
                    break
                }
            }
        }
    }
}
ns :: proc(start:time.Tick)->i64{return time.duration_nanoseconds(time.tick_since(start))}

