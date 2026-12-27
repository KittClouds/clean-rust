package main
import c "../src"
import orig "../../src"
import "core:time"
import "core:os"
tokens:[1024][7]i64
Scenario :: struct {
    elems:[512]c.Elem,
    l,h,d,lam:[16]i64,
    paths:[200][17]i64,
    n,count:int,
}
cases:[7]Scenario
trials:[80][100]c.Value
storm:[2][200]c.Value

load :: proc(){
    raw,err:=os.read_entire_file("inputs.bin",context.allocator)
    assert(err==nil)
    defer delete(raw)
    x:=(cast([^]i32)raw_data(raw))[:len(raw)>>2]
    i:=0
    for &row in tokens {for &v in row {v=i64(x[i]);i+=1}}
    for &a,j in cases {
        a.n=512 if j==0 else 128
        a.count=200 if j==0 else 50
        for &el in a.elems[:a.n] {
            el={u8(x[i]),i64(x[i+1]),i64(x[i+2])}
            i+=3
        }
        for k in 0..<16 {
            a.l[k],a.h[k],a.d[k],a.lam[k]=i64(x[i]),i64(x[i+1]),i64(x[i+2]),i64(x[i+3])
            i+=4
        }
        for &path in a.paths[:a.count] {for &v in path {v=i64(x[i]);i+=1}}
    }
    for &seq in trials {for &row in seq {for &v in row[:4] {v=i64(x[i]);i+=1}}}
    for &seq in storm {for &row in seq {for &v in row[:4] {v=i64(x[i]);i+=1}}}
    assert(i==len(x))
}
import win "core:sys/windows"
foreign import kernel32 "system:Kernel32.lib"
@(default_calling_convention="system")
foreign kernel32 {
 GetSystemTimes :: proc(i,k,u:^win.FILETIME)->win.BOOL ---
}
cpu :: proc()->(u64,u64){
 i,k,u:win.FILETIME
 assert(GetSystemTimes(&i,&k,&u)!=false)
 ticks :: proc(t:win.FILETIME)->u64{return u64(t.dwHighDateTime)<<32|u64(t.dwLowDateTime)}
 return ticks(i),ticks(k)+ticks(u)
}

token :: proc(i:int)->c.Token {
    t:=tokens[i]
    return {{u8(t[3]),t[5],t[6]},int(t[4]),t[2]!=0}
}
trap :: proc()->c.Receipt{
    s:=c.Trap_State{h=5}
    decay,input,ds,us:i64
    h:u64
    for t in tokens {
        decay+=s.h*t[1]
        input+=(4-t[2])*s.u_prev+t[2]*t[0]
        r:=c.trap_ssm_step_checked(&s,t[0],t[1],t[2])
        assert(r.status_u8==0)
        ds+=r.metric_a_i64;us+=r.metric_b_i64
        h=c.mix(c.mix(h,r.result_u64),r.aux_u64)
    }
    a,b:=1024*ds-decay+s.r_dec,4*us-input+s.r_in
    assert(a==0&&b==0)
    return c.seal(0,0,h,1024,a,b)
}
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
freeze :: proc()->c.State{
    s:=c.State{dv=4,shift_k=4}
    for i in 0..<16 {assert(c.cryostasis_delta_step(&s,i,value(i)).status_u8==1)}
    return s
}

test :: proc(k,t:int)->(i64,u64){
    ice:=freeze()
    w:=batch(t)
    state:=c.State{dv=4,shift_k=4}
    z:=c.Pair{10000,-7000}
    sink:u64
    clock:=time.tick_now()
    switch k {
    case 0:sink+=trap().origin_root
    case 1:
        for u in 0..<1000 {sink+=c.rotate_lift_o6_fwd_checked(&z,int(tokens[u][4])).origin_root}
    case 2:
        for _ in 0..<32 {
            w[0].val[0]+=1
            sink+=c.mimo_delta_write_hardened(&state,w[:]).origin_root
        }
    case 3:sink+=matrices(false).origin_root
    case 4:
        for noise in storm[0] {sink+=c.cryostasis_delta_step(&ice,3,value(3)+noise).origin_root}
    }
    return time.duration_nanoseconds(time.tick_since(clock))>>uint(5 if k==2 else 0),sink
}

old_token :: proc(i:int)->orig.Token {
    t:=tokens[i]
    return {{u8(t[3]),t[5],t[6]},int(t[4]),t[2]!=0}
}
old_trap :: proc()->orig.Receipt{
    s:=orig.Trap_State{h=5}
    decay,input,ds,us:i64
    h:u64
    for t in tokens {
        decay+=s.h*t[1]
        input+=(4-t[2])*s.u_prev+t[2]*t[0]
        r:=orig.trap_ssm_step_checked(&s,t[0],t[1],t[2])
        assert(r.status_u8==0)
        ds+=r.metric_a_i64;us+=r.metric_b_i64
        h=orig.mix(orig.mix(h,r.result_u64),r.aux_u64)
    }
    a,b:=1024*ds-decay+s.r_dec,4*us-input+s.r_in
    assert(a==0&&b==0)
    return orig.seal(0,0,h,1024,a,b)
}
old_value :: proc(i:int)->orig.Value{
    k:=i64(i)
    return {10+k,20-k,3*k+1,-k-7,0,0,0,0}
}
old_batch :: proc(t:int)->[4]orig.Write{
    w:[4]orig.Write
    for &x,j in w {
        id:=(4*t+j)&15
        x={id,orig.walsh_key(id,4),old_value(id)}
        for &a in x.val[:4] {a+=7*i64(t)}
    }
    return w
}
old_get :: proc(s:^orig.State,id:int)->orig.Value{
    v,ok:=orig.state_read_key(s,orig.walsh_key(id,4))
    assert(ok)
    return v
}
old_matrices :: proc(check:bool)->orig.Receipt{
    s:=orig.State{dv=4,shift_k=4}
    init:=s
    meta:[128]orig.Rewind
    logs:[128][16]i64
    h:u64
    for t in 0..<128 {
        w:=old_batch(t)
        r:=orig.complex_matrix_step_fwd(&s,old_token(t),w[:],logs[t][:],&meta[t])
        assert(r.status_u8==0)
        h=orig.mix(h,r.result_u64)
        if check {for x in w {assert(old_get(&s,x.id)==x.val)}}
    }
    if check {
        saved:=s
        bad:=logs[127];bad[0]+=1
        w:=old_batch(127)
        assert(orig.complex_matrix_step_inv(&s,old_token(127),w[:],bad[:],meta[127]).status_u8==8&&saved==s)
        for t:=127;t>=0;t-=1 {
            ww:=old_batch(t)
            z:=orig.complex_matrix_step_inv(&s,old_token(t),ww[:],logs[t][:],meta[t])
            assert(z.status_u8==0)
        }
        assert(s==init)
    }
    return orig.seal(4,0,h,128,0,128,4,16)
}
old_freeze :: proc()->orig.State{
    s:=orig.State{dv=4,shift_k=4}
    for i in 0..<16 {assert(orig.cryostasis_delta_step(&s,i,old_value(i)).status_u8==1)}
    return s
}

old_test :: proc(k,t:int)->(i64,u64){
    ice:=old_freeze()
    w:=old_batch(t)
    state:=orig.State{dv=4,shift_k=4}
    z:=orig.Pair{10000,-7000}
    sink:u64
    clock:=time.tick_now()
    switch k {
    case 0:sink+=old_trap().origin_root
    case 1:
        for u in 0..<1000 {sink+=orig.rotate_lift_o6_fwd_checked(&z,int(tokens[u][4])).origin_root}
    case 2:
        for _ in 0..<32 {
            w[0].val[0]+=1
            sink+=orig.mimo_delta_write_hardened(&state,w[:]).origin_root
        }
    case 3:sink+=old_matrices(false).origin_root
    case 4:
        for noise in storm[0] {sink+=orig.cryostasis_delta_step(&ice,3,old_value(3)+noise).origin_root}
    }
    return time.duration_nanoseconds(time.tick_since(clock))>>uint(5 if k==2 else 0),sink
}

