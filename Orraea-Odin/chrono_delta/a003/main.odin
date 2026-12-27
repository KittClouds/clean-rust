package main
import "core:time"
import "core:fmt"
import "core:os"
import c "../a002/src"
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


pool:Scan_Pool
team:Team
xs,buf,out,ref:[]Elem
sizes :: [?]int{1024,2048,3072,4096,5120,6144,7168,8192,9216,10240,11264,12288,12289,13312,14336,15360,16384,18432,20480,24576,32768,49152,65536,131072,262144,524288,CAP}
run :: proc(k,n:int)->Receipt{
    src,dst:=xs[:n],out[:n]
    switch k {
    case 0:return scan_sequential(src,dst,buf)
    case 1:return scan_reused(&pool,src,dst)
    case 2:return serial(src,dst,buf)
    case 3:return blocked(&team,src,dst,buf)
    }
    panic("arm")
}
initialize :: proc(){
    data,err:=os.read_entire_file("inputs.bin",context.allocator)
    assert(err==nil)
    defer delete(data)
    vals:=(cast([^]i32)raw_data(data))[7168:8704]
    seed:=u64(2026122631)
    for &v,i in xs {
        if i<512 {v={u8(vals[i*3]),i64(vals[i*3+1]),i64(vals[i*3+2])}}
        else {
            seed=seed*6364136223846793005+1442695040888963407
            v={u8(seed>>62),i64((seed>>16)&65535)-32768,i64((seed>>32)&65535)-32768}
        }
    }
}
verify :: proc(){
    acc:Elem
    hash:u64
    for v,i in xs {
        a,b:=acc.u_re,acc.u_im
        for _ in 0..<int(v.q_rot) {a,b= -b,a}
        acc={(acc.q_rot+v.q_rot)&3,a+v.u_re,b+v.u_im}
        ref[i]=acc
        hash=c.mix(c.mix(c.mix(hash,u64(acc.q_rot)),u64(acc.u_re)),u64(acc.u_im))
    }
    for n in sizes {
        for k in 0..<4 {
            for &v in out[:n] {v={7,0,0}}
            r:=run(k,n)
            assert(r.status_u8==0)
            for v,i in ref[:n] {assert(v==out[i])}
        }
    }
    old:=xs[511]
    xs[511].u_re=LIMIT+1
    for k in 2..<4 {
        out[0]={1,7,12}
        assert(run(k,2048).status_u8==8&&out[0]==Elem{1,7,12})
    }
    xs[511]=old
    fmt.eprintfln("verified=%d hash=%d",CAP,hash)
}
main :: proc(){
    xs=make([]Elem,CAP)
    out=make([]Elem,CAP)
    ref=make([]Elem,CAP)
    buf=make([]Elem,CAP)
    pool.data=buf
    defer delete(xs)
    defer delete(out)
    defer delete(ref)
    defer delete(buf)
    initialize()
    start:=time.tick_now()
    assert(open_scan(&pool))
    defer close_scan(&pool)
    assert(launch(&team))
    defer stop(&team)
    fmt.eprintfln("setup_ns=%d",time.duration_nanoseconds(time.tick_since(start)))
    verify()
    i,a:=cpu()
    time.sleep(time.Second)
    j,b:=cpu()
    assert(b>a)
    fmt.eprintfln("pre_bp=%d",10000-10000*(j-i)/(b-a))
    quiet:=(j-i)*100>=(b-a)*85
    if !quiet&&len(os.args)==1 {fmt.eprintln("QUIET_HOST_BLOCKED");return}
    sink:u64
    for n,idx in sizes {
        reps:=42 if n<=24576 else 18
        for rep in 0..<reps {
            samples:[4]i64
            for offset in 0..<4 {
                k:=(rep+offset+idx)&3
                clock:=time.tick_now()
                r:=run(k,n)
                samples[k]=time.duration_nanoseconds(time.tick_since(clock))
                assert(r.status_u8==0)
                sink+=r.origin_root
                for v,l in ref[:n] {assert(v==out[l])}
            }
            if rep>=2 {fmt.printfln("%d,%d,%d,%d,%d,%d",n,rep-2,samples[0],samples[1],samples[2],samples[3])}
        }
    }
    time.sleep(time.Second)
    l,d:=cpu()
    assert(d>b)
    fmt.eprintfln("post_bp=%d sink=%d",10000-10000*(l-j)/(d-b),sink)
    if !quiet||(l-j)*100<(d-b)*85 {fmt.eprintln("QUIET_HOST_BLOCKED")}
}


