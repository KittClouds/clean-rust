package chrono_fast
import "core:math/bits"

Write :: struct {id:int,key:Key,val:Value}
Rewind :: struct {before,after,request:u64, rank:int}
shape :: proc(s:^State)->bool{
    return s.dv>=1&&s.dv<=8&&s.shift_k>=0&&s.shift_k<=5
}
walsh_key :: proc(id,shift:int)->Key{
    k:Key
    if shift<0||shift>5||id<0||id>=1<<uint(shift){return k}
    for j in 0..<1<<uint(shift) {
        k[j]=1 if bits.count_ones(u32(id&j))&1==0 else -1
    }
    return k
}
key_dot :: proc(a,b:Key)->int{
    n:=0
    for v,i in a {n+=int(v)*int(b[i])}
    return n
}
bipolar :: proc(k:Key,n:int)->bool{
    for x,i in k {
        if i<n {if x!=1&&x!= -1 {return false}}
        else if x!=0 {return false}
    }
    return true
}
state_read_key :: proc(s:^State,k:Key)->(Value,bool){
    v:Value
    if !shape(s)||!bipolar(k,1<<uint(s.shift_k)){return v,false}
    return read_admitted(s,k)
}
read_admitted :: proc(s:^State,k:Key)->(Value,bool){
    v:Value
    for r in 0..<s.dv {
        sum:i128
        for j in 0..<1<<uint(s.shift_k) {
            x:=i128(s.S_re[r][j])
            sum+=x if k[j]>0 else -x
        }
        q:=sum>>uint(s.shift_k)
        if !fits(q){return {},false}
        v[r]=i64(q)
    }
    return v,true
}
matrix_hash :: proc(s:^State)->u64{
    h:=mix(u64(s.dv),u64(s.shift_k))
    for i in 0..<s.dv {
        for j in 0..<1<<uint(s.shift_k){
            h=mix(mix(h,u64(s.S_re[i][j])),u64(s.S_im[i][j]))
        }
    }
    return h
}
Batch :: [dynamic;32]int
admit :: proc(s:^State,writes:[]Write,ids:^Batch)->int{
    if !shape(s)||len(writes)==0||len(writes)>32 {return ST_REFUSED_INVALID}
    n:=1<<uint(s.shift_k)
    for w,i in writes {
        if w.id<0||w.id>=32||!bipolar(w.key,n){return ST_REFUSED_INVALID}
        for v,r in w.val {if r>=s.dv&&v!=0{return ST_REFUSED_INVALID}}
        duplicate:=false
        for j in ids^ {
            other:=writes[j]
            if other.id==w.id||other.key==w.key {
                if other!=w {return ST_MIMO_KEY_COLLISION}
                duplicate=true;break
            }
            if key_dot(other.key,w.key)!=0{return ST_NON_ORTHOGONAL_MIMO}
        }
        if !duplicate {append(ids,i)}
    }
    return 0
}
outer :: proc(s:^State,w:[]Write,ids:[]int,deltas:[]Value,undo:bool)->bool{
    for r in 0..<s.dv {
        for c in 0..<1<<uint(s.shift_k) {
            sum:=i128(s.S_re[r][c])
            if len(ids)==4 {
                #unroll for k in 0..<4 {
                    x:=i128(deltas[k][r])
                    sum+=x if (w[ids[k]].key[c]>0)!=undo else -x
                }
            } else {
            for j,k in ids {
                x:=i128(deltas[k][r])
                sum+=x if (w[j].key[c]>0)!=undo else -x
            }
            }
            if !fits(sum){return false}
            s.S_re[r][c]=i64(sum)
        }
    }
    return true
}
write_batch :: proc(s:^State,w:[]Write,ids:[]int,log:[]Value)->bool{
    for j,k in ids {
        v,ok:=read_admitted(s,w[j].key)
        if !ok{return false}
        for r in 0..<s.dv {
            d:=i128(w[j].val[r])-i128(v[r])
            if !fits(d){return false}
            log[k][r]=i64(d)
        }
    }
    return outer(s,w,ids,log,false)
}
mimo_delta_write_hardened :: proc(s:^State,writes:[]Write)->Receipt{
    ids:Batch
    st:=admit(s,writes,&ids)
    if st!=0{return seal(MIMO_DELTA,st)}
    for f in s.frozen {if f{return refuse(MIMO_DELTA)}}
    work:=s^
    log:[32]Value
    if !write_batch(&work,writes,ids[:],log[:]){return refuse(MIMO_DELTA)}
    s.S_re=work.S_re
    return seal(MIMO_DELTA,0,matrix_hash(s),u64(len(writes)-len(ids)),rank=len(ids),dim=1<<uint(s.shift_k))
}
rotate_matrix :: proc(s:^State,t:Token,back:bool)->bool{
    for r in 0..<s.dv {
        for c in 0..<1<<uint(s.shift_k){
            z,ok:=transform({s.S_re[r][c],s.S_im[r][c]},t,back)
            if !ok{return false}
            s.S_re[r][c],s.S_im[r][c]=z[0],z[1]
        }
    }
    return true
}
fingerprint :: proc(t:Token,w:[]Write)->u64{
    h:=mix(mix(u64(t.step.q_rot),u64(t.p)),u64(t.lift))
    h=mix(mix(h,u64(t.step.u_re)),u64(t.step.u_im))
    for x in w {
        h=mix(h,u64(x.id))
        for b in x.key {h=mix(h,u64(b))}
        for v in x.val {h=mix(h,u64(v))}
    }
    return h
}
complex_matrix_step_fwd :: proc(s:^State,t:Token,w:[]Write,log:[]i64,meta:^Rewind)->Receipt{
    ids:Batch
    st:=admit(s,w,&ids)
    if st!=0{return seal(COMPLEX_MATRIX,st)}
    if len(log)!=len(ids)*s.dv {return refuse(COMPLEX_MATRIX)}
    for f in s.frozen {if f{return refuse(COMPLEX_MATRIX)}}
    work:=s^
    ds:[32]Value
    if !rotate_matrix(&work,t,false)||!write_batch(&work,w,ids[:],ds[:]) {return refuse(COMPLEX_MATRIX)}
    for k in 0..<len(ids){copy(log[k*s.dv:][:s.dv],ds[k][:s.dv])}
    meta^={matrix_hash(s),matrix_hash(&work),fingerprint(t,w),len(ids)}
    s^=work
    return seal(COMPLEX_MATRIX,0,meta.after,u64(len(log)),rank=len(ids),dim=1<<uint(s.shift_k))
}
complex_matrix_step_inv :: proc(s:^State,t:Token,w:[]Write,log:[]i64,meta:Rewind)->Receipt{
    ids:Batch
    if admit(s,w,&ids)!=0||len(ids)!=meta.rank||len(log)!=len(ids)*s.dv||matrix_hash(s)!=meta.after||fingerprint(t,w)!=meta.request{return refuse(COMPLEX_MATRIX)}
    for f in s.frozen {if f{return refuse(COMPLEX_MATRIX)}}
    work:=s^
    ds:[32]Value
    for k in 0..<len(ids){copy(ds[k][:s.dv],log[k*s.dv:][:s.dv])}
    if !outer(&work,w,ids[:],ds[:],true)||!rotate_matrix(&work,t,true)||matrix_hash(&work)!=meta.before {return refuse(COMPLEX_MATRIX)}
    s^=work
    return seal(COMPLEX_MATRIX,0,meta.before,u64(len(log)),rank=len(ids),dim=1<<uint(s.shift_k))
}

cryostasis_delta_step :: proc(s:^State,id:int,v:Value,melt_bar:=4)->Receipt{
    if !shape(s)||id<0||id>=1<<uint(s.shift_k)||melt_bar<1||melt_bar>255{return refuse(CRYOSTASIS)}
    for a,r in v {if r>=s.dv&&a!=0{return refuse(CRYOSTASIS)}}
    key:=walsh_key(id,s.shift_k)
    old,ok:=read_admitted(s,key)
    if !ok{return refuse(CRYOSTASIS)}
    saved:=s.susp[id]
    pending:=s.pending_val[id]
    if s.frozen[id] {
        if int(saved)>=melt_bar {return refuse(CRYOSTASIS)}
        if v==old {s.susp[id]=0}
        else if s.susp[id]==0 {s.pending_val[id]=v;s.susp[id]=1}
        else if s.pending_val[id]==v {s.susp[id]+=1}
        else {s.susp[id]-=1}
        if int(s.susp[id])<melt_bar {return seal(CRYOSTASIS,2,u64(id),u64(s.susp[id]))}
    }
    work:=s^
    w:=[1]Write{{id,key,v}}
    ids:=[1]int{0}
    log:[1]Value
    if !write_batch(&work,w[:],ids[:],log[:]){s.susp[id]=saved;s.pending_val[id]=pending;return refuse(CRYOSTASIS)}
    s.S_re=work.S_re
    s.susp[id]=0;s.frozen[id]=true
    return seal(CRYOSTASIS,1,u64(id),0,rank=1,dim=1<<uint(s.shift_k))
}



