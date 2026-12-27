package main
import c "../src"
import "core:fmt"
import "core:os"
import "core:mem"

rs:[dynamic;1024]c.Receipt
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
record :: proc(r:c.Receipt){
    a:=r
    if len(rs)>0 {fmt.print(",")}
    a.state_epoch=u64(len(rs)+1)
    a.origin_root=c.chain(rs[len(rs)-1].origin_root if len(rs)>0 else 0,a)
    append(&rs,a)
    fmt.printf("[%d,%d,%d,%d,%d,%d]",a.organ,a.status_u8,a.result_u64,a.aux_u64,a.metric_a_i64,a.metric_b_i64)
}
token :: proc(i:int)->c.Token {
    t:=tokens[i]
    return {{u8(t[3]),t[5],t[6]},int(t[4]),t[2]!=0}
}
bombs :: proc(){
    s:=c.State{dv=4,shift_k=4}
    w:=[2]c.Write{}
    w[0]={0,c.walsh_key(0,4),{10,10,10,10,0,0,0,0}}
    w[1]=w[0]
    r:=c.mimo_delta_write_hardened(&s,w[:])
    v,ok:=c.state_read_key(&s,w[0].key)
    assert(ok&&v==w[0].val&&r.rank_r_u8==1)
    record(r)
    old:=s
    w[1].val[0]+=1
    r=c.mimo_delta_write_hardened(&s,w[:]);assert(r.status_u8==6&&s==old);record(r)
    w[1].id=1;w[1].key[0]= -1
    r=c.mimo_delta_write_hardened(&s,w[:]);assert(r.status_u8==7&&s==old);record(r)
    w[1].key[1]=0
    r=c.mimo_delta_write_hardened(&s,w[:]);assert(r.status_u8==8&&s==old);record(r)
    t:c.Trap_State
    record(c.trap_ssm_step_checked(&t,1,-512,0))
    record(c.trap_ssm_step_checked(&t,1,0,7))
    z:=c.Pair{4,8}
    record(c.rotate_lift_o6_fwd_checked(&z,0))
    assert(z[0]==4&&z[1]==8)
    a:=&cases[0]
    box:[16]c.Range
    record(c.interval_trap_trajectory_checked(50,10,a.l[:],a.h[:],a.d[:],a.lam[:],0,box[:]))
    assert(c.interval_trap_trajectory_checked(0,1,nil,nil,nil,nil,0,nil).status_u8==8)
    bad:=a.l;bad[15]=100
    assert(c.interval_trap_trajectory_checked(0,1,bad[:],a.h[:],a.d[:],a.lam[:],0,box[:]).status_u8==8)
    t.h=9223372036854775807
    assert(c.trap_ssm_step_checked(&t,1,0,4).status_u8==8&&t.h==9223372036854775807)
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
intervals :: proc(a:^Scenario){
    box:[16]c.Range
    clear:=c.interval_trap_trajectory_checked(-4,4,a.l[:],a.h[:],a.d[:],a.lam[:],10000,box[:])
    assert(clear.belnap_u8==1);record(clear)
    cliff:=c.interval_trap_trajectory_checked(-4,4,a.l[:],a.h[:],a.d[:],a.lam[:],0,box[:])
    assert(cliff.belnap_u8==3);record(cliff)
    h:u64
    for b in box {h=c.mix(c.mix(h,u64(b[0])),u64(b[1]))}
    for path in a.paths[:a.count] {
        s:=c.Trap_State{h=path[0]}
        for j in 0..<16 {
            r:=c.trap_ssm_step_checked(&s,path[j+1],a.d[j],a.lam[j])
            assert(r.status_u8==0&&s.h>=box[j][0]&&s.h<=box[j][1])
            h=c.mix(h,u64(s.h))
        }
    }
    record(c.seal(7,0,h,u64(a.count)))
}
lift :: proc()->c.Receipt {
    z:=c.Pair{10000,-7000}
    h:u64
    for i in 0..<1000 {
        r:=c.token_dep_complex_step_fwd(&z,token(i))
        assert(r.status_u8==0)
        h=c.mix(h,r.result_u64)
    }
    for i:=999;i>=0;i-=1 {assert(c.token_dep_complex_step_inv(&z,token(i)).status_u8==0)}
    assert(z[0]==10000&&z[1]== -7000)
    return c.seal(1,0,h,1000,z[0]-10000,z[1]+7000)
}
scan :: proc(a:^Scenario)->c.Receipt{
    data:[512]c.Elem
    r:=c.scan_parallel_blelloch(a.elems[:a.n],data[:a.n])
    assert(r.status_u8==0)
    h:u64
    for v in data[:a.n] {h=c.mix(c.mix(c.mix(h,u64(v.q_rot)),u64(v.u_re)),u64(v.u_im))}
    r.result_u64=h
    r.origin_root=c.chain(0,r)
    return r
}
compare :: proc(xs:[]c.Elem){
    left,right:[512]c.Elem
    assert(c.scan_sequential(xs,left[:len(xs)]).status_u8==0)
    assert(c.scan_parallel_blelloch(xs,right[:len(xs)]).status_u8==0)
    assert(left==right)
}
rotary :: proc(){
    record(lift())
    parity,mod4:=c.Pair{1,0},c.Pair{1,0}
    bits:[512]c.Elem
    sum:=0
    for row,i in tokens {
        bit:=int(row[3]&1)
        sum+=bit
        assert(c.complex_quarter_rot_fwd(&parity,u8(bit<<1)).status_u8==0)
        assert(parity[0]==1-2*i64(sum&1)&&parity[1]==0)
        if i<512 {
            bits[i].q_rot=u8(bit<<1)
            assert(c.complex_quarter_rot_fwd(&mod4,u8(bit)).status_u8==0)
            expected:=[4]c.Pair{{1,0},{0,1},{-1,0},{0,-1}}
            assert(mod4==expected[sum&3])
        }
    }
    compare(bits[:])
    compare(cases[0].elems[:317])
    record(c.seal(1,0,1024,512,512,0))
    for &a in cases {compare(a.elems[:a.n]);record(scan(&a));intervals(&a)}
}
schur :: proc(i:int)->c.Receipt{
    a:=i64(1024+(i&7)*97)
    b:=i64((i>>3)*151)
    if i&1!=0 {a= -a}
    if i&2!=0 {b= -b}
    r:=c.schur_complex_govern_q10(a,b)
    assert(r.status_u8==3)
    z:=c.simulate_complex_q10({8192,-6144},r.metric_a_i64,r.metric_b_i64,200)
    assert(z.status_u8==0&&z.result_u64==0)
    return r
}
gates :: proc(track,temp:^mem.Tracking_Allocator){
    load()
    fmt.print("[")
    bombs()
    record(trap())
    tiny:=c.Trap_State{h=5}
    naive:=i64(5)
    for _ in 0..<256 {
        naive-=(naive*64)>>10
        _=c.trap_ssm_step_checked(&tiny,0,64,4)
    }
    assert(naive==5&&tiny.h==0)
    record(c.seal(0,0,256,0,naive,tiny.h))
    rotary()
    memory()
    for i in 0..<64 {record(schur(i))}
    assert(c.rshift_sym(-1,10)==0&&c.rshift_sym(-1025,10)== -1)
    fmt.println("]")
    warm(track,temp)
}
