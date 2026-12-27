package main
import c "../src"
import "core:mem"
import "core:fmt"

value :: proc(i:int)->c.Value{
    k:=i64(i)
    return {10+k,20-k,3*k+1,-k-7,0,0,0,0}
}
batch :: proc(t:int)->[4]c.Write{
    w:[4]c.Write
    for &x,j in w {
        id:=(4*t+j)&15
        x={id,c.walsh_key(id,4),value(id)}
        for &a in x.val[:4] {a+=7*i64(t)}
    }
    return w
}
get :: proc(s:^c.State,id:int)->c.Value{
    v,ok:=c.state_read_key(s,c.walsh_key(id,4))
    assert(ok)
    return v
}
recall :: proc(){
    s:=c.State{dv=4,shift_k=4}
    add:=s
    truth:[16]c.Value
    for t in 0..<6 {
        w:=batch(t)
        for x in w {
            truth[x.id]=x.val
            for r in 0..<4 {
                for j in 0..<16 {add.S_re[r][j]+=i64(x.key[j])*x.val[r]}
            }
        }
        z:=c.mimo_delta_write_hardened(&s,w[:])
        assert(z.status_u8==0&&z.rank_r_u8==4)
        record(z)
    }
    a,b:i64
    for v,i in truth {
        a+=i64(get(&add,i)==v)
        b+=i64(get(&s,i)==v)
    }
    assert(a==8&&b==16)
    record(c.seal(3,0,16,4,a,b))
    k:=c.walsh_key(0,4)
    k[0]= -1
    extra:=[1]c.Write{{16,k,{1000,1001,1002,1003,0,0,0,0}}}
    assert(c.mimo_delta_write_hardened(&s,extra[:]).status_u8==0)
    disturbed:=0
    for v,i in truth {disturbed+=int(get(&s,i)!=v)}
    assert(disturbed>0)
    record(c.seal(3,5,c.matrix_hash(&s),u64(disturbed)))
}
matrices :: proc(check:bool)->c.Receipt{
    s:=c.State{dv=4,shift_k=4}
    init:=s
    meta:[128]c.Rewind
    logs:[128][16]i64
    h:u64
    for t in 0..<128 {
        w:=batch(t)
        r:=c.complex_matrix_step_fwd(&s,token(t),w[:],logs[t][:],&meta[t])
        assert(r.status_u8==0)
        h=c.mix(h,r.result_u64)
        if check {for x in w {assert(get(&s,x.id)==x.val)}}
    }
    if check {
        saved:=s
        bad:=logs[127];bad[0]+=1
        w:=batch(127)
        assert(c.complex_matrix_step_inv(&s,token(127),w[:],bad[:],meta[127]).status_u8==8&&saved==s)
        for t:=127;t>=0;t-=1 {
            ww:=batch(t)
            z:=c.complex_matrix_step_inv(&s,token(t),ww[:],logs[t][:],meta[t])
            assert(z.status_u8==0)
        }
        assert(s==init)
    }
    return c.seal(4,0,h,128,0,128,4,16)
}
edited:=c.Value{150,-160,170,-180,0,0,0,0}
freeze :: proc()->c.State{
    s:=c.State{dv=4,shift_k=4}
    for i in 0..<16 {assert(c.cryostasis_delta_step(&s,i,value(i)).status_u8==1)}
    return s
}
cryo :: proc(s:^c.State,rows:[]c.Value,edit:bool)->c.Receipt{
    target:=edited if edit else value(3)
    melts:=0
    h:u64
    for noise in rows {
        r:=c.cryostasis_delta_step(s,3,target+noise)
        assert(r.status_u8==1||r.status_u8==2)
        melts+=int(r.status_u8==1)
        h=c.mix(c.mix(h,u64(r.status_u8)),u64(s.susp[3]))
        v:=get(s,3)
        for x in v[:4] {h=c.mix(h,u64(x))}
    }
    for i in 0..<16 {if i!=3 {assert(get(s,i)==value(i))}}
    return c.seal(5,0,h,u64(melts),i64(get(s,3)==target),i64(len(rows)))
}
memory :: proc(){
    recall()
    record(matrices(true))
    s:=freeze()
    raw:=c.State{dv=4,shift_k=4}
    raw.S_re=s.S_re
    corrupted:=0
    for noise in storm[0] {
        w:=[1]c.Write{{3,c.walsh_key(3,4),value(3)+noise}}
        assert(c.mimo_delta_write_hardened(&raw,w[:]).status_u8==0)
        corrupted+=int(get(&raw,3)!=value(3))
    }
    assert(corrupted==40)
    record(c.seal(5,0,u64(corrupted),200))
    for &seq,i in storm {
        s=freeze()
        z:=cryo(&s,seq[:],i==1)
        assert(z.aux_u64==u64(i)&&z.metric_a_i64==1)
        record(z)
    }
    for &seq in trials {
        s=freeze()
        z:=cryo(&s,seq[:],false)
        assert(z.aux_u64==0&&z.metric_a_i64==1)
        record(z)
    }
    for i in 0..<8 {
        s=freeze()
        seq:[26]c.Value
        copy(seq[:20],trials[10*i][:20])
        early:=cryo(&s,seq[:24],true)
        record(early)
        s=freeze()
        z:=cryo(&s,seq[:],true)
        assert(z.aux_u64==1&&z.metric_a_i64==1)
        record(z)
    }
    s=freeze()
    spoof:[4]c.Value
    record(cryo(&s,spoof[:],true))
}
sink:u64
warm :: proc(track,temp:^mem.Tracking_Allocator){
    s:=c.State{dv=4,shift_k=4}
    ice:=freeze()
    w:=batch(0)
    a:c.Trap_State
    z:=c.Pair{40,90}
    before:=track.total_allocation_count+temp.total_allocation_count
    for i in 0..<10000 {
        t:=tokens[i&1023]
        sink+=c.trap_ssm_step_checked(&a,t[0],t[1],t[2]).origin_root
        sink+=c.rotate_lift_o6_fwd_checked(&z,int(t[4])).origin_root
        w[0].val[0]=i64(i)
        sink+=c.mimo_delta_write_hardened(&s,w[:]).origin_root
        sink+=c.cryostasis_delta_step(&ice,3,value(3)+storm[0][i%200]).origin_root
        sink+=c.schur_complex_govern_q10(1500,i64(i)).origin_root
    }
    assert(before==track.total_allocation_count+temp.total_allocation_count)
    fmt.eprintfln("warm_per_path=10000 alloc=0 sink=%d",sink)
}

