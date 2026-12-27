package main
import c "../../chrono_delta/a002/src"

Names := [?]string{"A0","A1","A2","A3","A4","shuffle","postings","direct","packed","guarded"}
Entry :: struct {pos,anchor,prev:i32}
Patch :: struct {pos,anchor:i32,mask:u16,count:u16}
Answer :: struct {pos,value,seen,bytes:int}
none :: Answer{-1,-1,0,0}
History :: struct {last,prior:i32}
Reader :: struct {
    log:[]u8,
    entries:[]Entry,
    patches:[]Patch,
    packed:[]u64,
    active:[8]u16,
    heads:[16]i32,
    stack:[8]i32,
    rooms:bool,
    depth,count:int,
    state:c.Pair,
    bank:c.State,
    table:[8][16]History,
}
direct :: proc(src:[]u8,key:int,prior:bool)->Answer{
    h:[8]History
    rooms:=false
    depth:=0
    for i:=0;i<len(src);i+=4 {
        switch src[i] {
        case '+':rooms=true;depth+=1
        case '-':depth-=1
        case '[':depth+=1;h[depth]={}
        case ']':depth-=1
        case 'W':
            if int(src[i+1])==key {update(&h[depth],src,i)}
        }
    }
    if rooms&&h[depth].last==0 {return none}
    r:=lookup(src,h[:],depth,prior)
    r.bytes=len(src)
    return r
}
update :: proc(h:^History,src:[]u8,i:int){
    if h.last!=0&&src[h.last+1]!=src[i+2] {h.prior=h.last}
    h.last=i32(i+1)
}
lookup :: proc(src:[]u8,h:[]History,level:int,prior:bool)->Answer{
    for j:=level;j>=0;j-=1 {
        if h[j].last!=0 {
            pos:=int(h[j].prior if prior else h[j].last)-1
            if pos<0 {return none}
            return {pos,int(src[pos+2]),1,4}
        }
    }
    return none
}
slot :: proc(a:i32,k:int)->int{
    return (int(a)*5+k)&15
}
remember :: proc(r:^Reader,key,i:int){
    a:=i32(r.state[0])
    id:=slot(a,key)
    w:=c.walsh_key(id,4)
    old,ok:=c.state_read_key(&r.bank,w)
    assert(ok)
    tag:=i64(a)*16+i64(key)+1
    v:=c.Value{tag,i64(i+1),i64(r.log[i+2]),0,0,0,0,0}
    if old[0]==tag {
        if old[2]!=v[2] {v[3],v[4]=old[1],old[2]}
        else {v[3],v[4]=old[3],old[4]}
    }
    batch:=[1]c.Write{{id,w,v}}
    assert(c.mimo_delta_write_hardened(&r.bank,batch[:]).status_u8==0)
}
recall :: proc(r:^Reader,key:int,prior:bool,k:int,guarded:bool)->Answer{
    for j:=r.depth;j>=0;j-=1 {
        if guarded&&j!=wanted(r,key) {continue}
        a:=r.stack[j]
        v,ok:=c.state_read_key(&r.bank,c.walsh_key(slot(a,key),4))
        assert(ok)
        if v[0]!=i64(a)*16+i64(key)+1 {continue}
        if prior&&(k<2||v[3]==0) {return none}
        z:=3 if prior else 1
        return {int(v[z])-1,int(v[z+1]),2 if prior else 1,0}
    }
    return none
}
build :: proc(r:^Reader,src:[]u8,arm:int){
    r.log=src
    if arm==0 {return}
    if arm==2||arm==9 {r.bank.dv=5;r.bank.shift_k=4}
    bs:Blm_Boundary_Stream
    for i:=0;i<len(src);i+=4 {
        op:=src[i]
        if op!='W' {
            if arm==1 {continue}
            if arm==8&&bs.has_pending {bs={}}
            if arm==4&&bs.has_pending {_,_=blm_boundary_stream_flush(&bs,16);bs={}}
            if op=='+' {r.rooms=true}
            if arm==7 {
                if op=='+'||op=='[' {r.depth+=1}
                else {r.depth-=1}
                if op=='[' {r.table[r.depth]={}}
                continue
            }
            token:c.Token
            switch op {
            case '+':token.step.u_re=1
            case '-':token.step.u_re= -1
            case '[':
                token.step.u_re=i64((i>>2)+1)-r.state[0]
                r.depth+=1
                r.active[r.depth]=0
            case ']':
                r.depth-=1
                token.step.u_re=i64(r.stack[r.depth])-r.state[0]
            case:panic("op")
            }
            assert(c.token_dep_complex_step_fwd(&r.state,token).status_u8==0)
            r.stack[r.depth]=i32(r.state[0])
            continue
        }
        key:=int(src[i+1])
        if arm==8||arm==9 {
            level:=int(r.state[0]) if r.rooms else r.depth
            r.active[level]|=u16(1)<<uint(key)
        }
        switch arm {
        case 8:
            // Identical zero-threshold Bolmo cut for the two input components.
            v:=i32(key)-8
            if !bs.has_pending||bs.cur_patch_len==16 {
                r.packed[r.count]=u64(i>>2)|(u64(r.state[0])<<16)
                r.count+=1
                bs.cur_patch_len=0
                bs.has_pending=true
            }
            bs.pending_k[0]=v
            bs.cur_patch_len+=1
            r.packed[r.count-1]|=u64(1)<<uint(32+key)
            r.packed[r.count-1]+=u64(1)<<48
        case 7:update(&r.table[r.depth][key],src,i)
        case 2,9:remember(r,key,i)
        case 4:
            if !bs.has_pending||bs.cur_patch_len==16 {
                bs.has_pending=true
                bs.cur_patch_len=0
                r.patches[r.count]={i32(i),i32(r.state[0]),0,0}
                r.count+=1
            }
            bs.cur_patch_len+=1
            p:=&r.patches[r.count-1]
            p.count+=1
            p.mask|=u16(1)<<uint(key)
        case:
            r.entries[r.count]={i32(i),i32(r.state[0]),r.heads[key]}
            r.count+=1
            if arm==6 {r.heads[key]=i32(r.count)}
        }
    }
    if arm==4&&bs.has_pending {_,_=blm_boundary_stream_flush(&bs,16)}
    if arm==5 {
        seed:=u64(0x17879)+u64(len(src))
        for i:=r.count-1;i>0;i-=1 {
            seed=seed*6364136223846793005+1
            j:=int(((seed>>32)*u64(i+1))>>32)
            r.entries[i].anchor,r.entries[j].anchor=r.entries[j].anchor,r.entries[i].anchor
        }
    }
}
features :: proc(key:int)->[4]i32{
    v:[4]i32
    for &x,i in v {x=1 if key&(1<<uint(i))!=0 else -1}
    return v
}
Search :: struct {q:[4]i32, scores:[8]i64, ids:[8]int, best_depth,visited,bytes:int}
consider :: proc(s:^Search,r:^Reader,pos:int,a:i32,k:int){
    s.bytes+=1
    v:=features(int(r.log[pos+1]))
    weights:=[1]i32{1}
    score,_:=exact_multihead_key_score(s.q[:],weights[:],v[:],1,4)
    if score!=4 {return}
    for d:=r.depth;d>=0;d-=1 {
        if a!=r.stack[d] {continue}
        sc:=score*(i64(1)<<30)+i64(d)*(1<<20)+i64(pos)
        topk_insert(s.scores[:],s.ids[:],k,sc,pos)
        break
    }
}
query :: proc(r:^Reader,arm,key,k:int,prior:bool)->Answer{
    if arm==0 {return direct(r.log,key,prior)}
    if arm==2||arm==9 {return recall(r,key,prior,k,arm==9)}
    if arm==7 {
        h:[8]History
        for i in 0..=r.depth {h[i]=r.table[i][key]}
        if r.rooms&&h[r.depth].last==0 {return none}
        return lookup(r.log,h[:],r.depth,prior)
    }
    s:=Search{q=features(key)}
    for &x in s.ids {x= -1}
    if arm==8 {
        d:=wanted(r,key)
        if d<0 {return none}
        mask:=u64(1)<<uint(32+key)
        for j:=r.count-1;j>=0;j-=1 {
            code:=r.packed[j]
            if code&mask==0||i32((code>>16)&65535)!=r.stack[d] {continue}
            for z:=int(code>>48)-1;z>=0;z-=1 {
                consider(&s,r,(int(code&65535)+z)<<2,r.stack[d],k)
                if s.ids[k-1]>=0 {break}
            }
            if s.ids[k-1]>=0 {break}
        }
    } else if arm==4 {
        for j:=r.count-1;j>=0;j-=1 {
            p:=r.patches[j]
            if p.mask&(1<<uint(key))==0 {continue}
            for z:=int(p.count)-1;z>=0;z-=1 {consider(&s,r,int(p.pos)+4*z,p.anchor,k)}
            if s.ids[k-1]>=0&&s.scores[k-1]>=4*(i64(1)<<30)+i64(r.depth)*(1<<20){break}
        }
    } else if arm==6 {
        for link:=r.heads[key];link!=0; {
            e:=r.entries[link-1]
            consider(&s,r,int(e.pos),e.anchor,k)
            if s.ids[k-1]>=0&&s.scores[k-1]>=4*(i64(1)<<30)+i64(r.depth)*(1<<20){break}
            link=e.prev
        }
    } else {
        for e in r.entries[:r.count] {consider(&s,r,int(e.pos),e.anchor,k)}
    }
    first:= -1
    for pos,j in s.ids[:k] {
        if pos<0 {break}
        value:=int(r.log[pos+2])
        s.bytes+=1
        if !prior||j>0&&value!=first {return {pos,value,j+1,s.bytes}}
        first=value
    }
    return {-1,-1,0,s.bytes}
}



wanted :: proc(r:^Reader,key:int)->int{
    for j:=r.depth;j>=0;j-=1 {
        level:=int(r.state[0]) if r.rooms else j
        if r.active[level]&(u16(1)<<uint(key))!=0 {return j}
    }
    return -1
}

