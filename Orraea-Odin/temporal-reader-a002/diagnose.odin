package main
import cr "../credit_law/src"
import c "../chrono_delta/a002/src"

N :: 5
Context :: 0
Eviction :: 1
Budget :: 2
Coverage :: 3
Ranking :: 4
Clean :: 5
Unresolved :: 6
Contested :: 7

Decision :: struct {
    strict,expanded:Answer,
    code,mask:int,
    credit:[N]int,
    root:u64,
}
Probe :: struct {
    observed,ordered:^Reader,
    masks:[]u16,
    displaced,misbound:bool,
}
same :: proc(a,b:Answer)->bool{return a.pos==b.pos&&a.value==b.value}

// No historical arm label or injected fault label enters the selector.
inspect :: proc(r,ordered:^Reader,masks:[]u16)->Probe{
    p:=Probe{observed=r,ordered=ordered,masks=masks}
    if r.entries!=nil {
        assert(r.count==ordered.count)
        p.misbound=r.depth!=ordered.depth||r.stack!=ordered.stack
        for e,i in r.entries[:r.count] {
            assert(e.pos==ordered.entries[i].pos)
            p.displaced=p.displaced||e.anchor!=0
            p.misbound=p.misbound||e.anchor!=ordered.entries[i].anchor
        }
    }
    if r.patches!=nil {
        for part,i in r.patches[:r.count] {
            m:u16
            for j in 0..<int(part.count) {
                pos:=int(part.pos)+4*j
                assert(r.log[pos]=='W')
                m|=u16(1)<<uint(r.log[pos+1])
            }
            masks[i]=m
        }
    }
    return p
}

// Reread only the queried slot's live binding. Never write the shared matrix.
recover_slot :: proc(p:^Probe,key:int,prior:bool,k:int)->(Answer,bool){
    r:=p.observed
    for j:=r.depth;j>=0;j-=1 {
        a:=r.stack[j]
        for link:=p.ordered.heads[key];link!=0; {
            e:=p.ordered.entries[link-1]
            link=e.prev
            if e.anchor!=a {continue}
            id:=slot(a,key)
            old,ok:=c.state_read_key(&r.bank,c.walsh_key(id,4))
            assert(ok)
            if old[0]==0||old[0]==i64(a)*16+i64(key)+1 {return none,false}
            local:=Reader{log=r.log}
            local.bank.dv=5
            local.bank.shift_k=4
            local.state[0]=i64(a)
            local.stack[0]=a
            if prior {
                for earlier:=link;earlier!=0; {
                    z:=p.ordered.entries[earlier-1]
                    earlier=z.prev
                    if z.anchor==a&&r.log[z.pos+2]!=r.log[e.pos+2] {
                        remember(&local,key,int(z.pos))
                        break
                    }
                }
            }
            remember(&local,key,int(e.pos))
            return recall(&local,key,prior,k,false),true
        }
    }
    return none,false
}

// Recompute patch key masks. Test a private copy, preserving source descriptors.
repair_mask :: proc(p:^Probe,key,k:int,prior:bool,tmp:[]Patch)->(Answer,bool){
    r:=p.observed
    changed:=false
    bit:=u16(1)<<uint(key)
    for piece,i in r.patches[:r.count] {
        tmp[i]=piece
        if (piece.mask~p.masks[i])&bit!=0 {
            changed=true
            tmp[i].mask=(piece.mask&~bit)|(p.masks[i]&bit)
        }
    }
    if !changed {return none,false}
    candidate:=r^
    candidate.patches=tmp
    return query(&candidate,4,key,k,prior),true
}

attribute :: proc(before:Answer,candidates:[N]Answer,accepted:int)->Decision{
    result:=Decision{strict=before,expanded=before,code=Unresolved,mask=accepted}
    target:=[1]i32{1}
    rows:[N][1]i32
    preds:[N][]i32
    for i in 0..<N {
        rows[i][0]=i32((accepted>>uint(i))&1)
        preds[i]=rows[i][:]
    }
    rec:=cr.shapley_credit_exact_int(preds[:],target[:],result.credit[:])
    result.root=rec.origin_root
    if accepted==0 {return result}
    if accepted&(accepted-1)!=0 {result.code=Contested;return result}
    for x,i in result.credit {
        if x>0 {
            assert(x==120&&accepted==1<<uint(i))
            result.code=i
            result.expanded=candidates[i]
            if i!=Budget {result.strict=candidates[i]}
            return result
        }
    }
    panic("credit conservation")
}

// The independent runtime monitor is a visible-stream interpreter. Its
// response to a trial is a Boolean. A result may only come from a trial.
Monitor :: struct {table:^Reader,slow:bool}
passes :: proc(m:Monitor,key:int,prior:bool,proposal:Answer)->bool{
    if m.slow {return same(direct(m.table.log,key,prior),proposal)}
    return same(query(m.table,7,key,4,prior),proposal)
}
diagnose :: proc(p:^Probe,m:Monitor,key,k:int,prior:bool,before:Answer,tmp:[]Patch)->Decision{
    if passes(m,key,prior,before) {return Decision{strict=before,expanded=before,code=Clean}}
    r:=p.observed
    candidates:[N]Answer
    eligible:[N]bool
    if r.entries!=nil {
        if p.misbound {
            candidates[Context]=query(p.ordered,6,key,k,prior)
            eligible[Context]=true
        } else {
            candidates[Ranking]=query(r,3,key,k,prior)
            eligible[Ranking]=true
        }
    }
    if r.bank.dv>0 {
        candidates[Eviction],eligible[Eviction]=recover_slot(p,key,prior,k)
    }
    if prior&&k==1 {
        source:=2 if r.bank.dv>0 else (4 if r.patches!=nil else 3)
        candidates[Budget]=query(r,source,key,4,prior)
        eligible[Budget]=true
    }
    if r.patches!=nil {
        candidates[Coverage],eligible[Coverage]=repair_mask(p,key,k,prior,tmp)
    }
    accepted:=0
    for trial,i in candidates {
        if eligible[i]&&passes(m,key,prior,trial) {accepted|=1<<uint(i)}
    }
    return attribute(before,candidates,accepted)
}
