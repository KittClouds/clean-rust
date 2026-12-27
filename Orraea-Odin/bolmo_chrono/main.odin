package main
import "core:os"
import "core:time"
import "core:fmt"
import c "../chrono_delta/a002/src"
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



sizes :: [?]int{1024,8192,32768,131072,524288,CAP}
fixture :: proc(src:[]u8,f:int){
    text:=[]u8{65,66,89,83,83,32,194,183,32,230,188,162,229,173,151,32,240,159,166,138,10}
    seed:=u64(2026122631)
    j:=0
    for &v,i in src {
        seed=seed*6364136223846793005+1442695040888963407
        switch f {
        case 0:v=u8(i) if i<256 else u8(seed>>56)
        case 1:v=text[j];j+=1;if j==len(text){j=0}
        case 2:v=255 if i&1==1 else 0
        case 3:v=65
        }
    }
}
oracle :: proc(src:[]u8,all,ends:[]State)->int{
    a,b:i64
    p,last:=0,0
    q:u8
    for v,i in src {
        for _ in 0..<int(v>>6){a,b= -b,a}
        q=(q+(v>>6))&3
        a+=i64(v)-128
        b+=i64(v&15)-8
        all[i]={i32(a),i32(b),u32(q),u32(i+1)}
        if i+1==len(src)||i+1-last==16||(int(v)-128)*(int(src[i+1])-128)+4096<0 {
            ends[p]=all[i]
            p+=1
            last=i+1
        }
    }
    return p
}
digest :: proc(row:[]State)->u64{
    h:u64
    for v in row {h=c.mix(c.mix(c.mix(c.mix(h,u64(v.x)),u64(v.y)),u64(v.q)),u64(v.end))}
    return h
}
check :: proc(t:^Team,src:[]u8,dst,tmp,all,ends:[]State,f:int){
    n:=len(src)
    p:=oracle(src,all,ends)
    for k in 0..<len(Arms) {
        for &v in dst[:n] {v.q=7}
        used:=run(t,k,src,dst,tmp)
        expect:=all[:n]
        if Tasks[k]==ENDS {expect=ends[:p]}
        if Tasks[k]==FINAL {expect=all[n-1:n]}
        assert(used==len(expect))
        for v,i in expect {assert(v==dst[i])}
    }
    fmt.printfln("%d,%d,%d,%d,%d",f,n,p,digest(all[:n]),digest(ends[:p]))
}
main :: proc(){
    src:=make([]u8,CAP)
    defer delete(src)
    mem:=len(os.args)>1&&os.args[1]=="mem"
    arm:=0
    if mem {for x in transmute([]u8)os.args[2] {arm=arm*10+int(x-'0')}}
    dst:=make([]State,1 if mem&&Tasks[arm]==FINAL else CAP)
    temp_size:=CAP if !mem||scratch(arm) else 0
    if mem&&arm==13 {temp_size=CAP>>1}
    tmp:=make([]State,temp_size)
    defer delete(dst)
    defer delete(tmp)
    team:Team
    clock:=time.tick_now()
    if !mem||parallel(arm){open_team(&team)}
    defer close(&team)
    setup:=time.duration_nanoseconds(time.tick_since(clock))
    if mem {
        fixture(src,0)
        start:=time.tick_now()
        p:=run(&team,arm,src,dst,tmp)
        ns:=time.duration_nanoseconds(time.tick_since(start))
        assert(p>0)
        fmt.printfln("%s,%d,%d,%d,%d,%d,%d,%d",Arms[arm],len(src),len(dst)*16,len(tmp)*16,p*16,setup,ns,digest(dst[:p]))
        time.sleep(100*time.Millisecond)
        return
    }
    all:=make([]State,CAP)
    ends:=make([]State,CAP)
    defer delete(all)
    defer delete(ends)
    if len(os.args)==1 {
        for a in 0..<256 {for b in 0..<256 {
            x:=[2]i32{i32(a)-128,64}
            y:=[2]i32{i32(b)-128,64}
            assert(natural(u8(a),u8(b))==blm_boundary_fires_exact_nodiv(x[:],y[:],0))
        }}
        assert(run(&team,0,src[:0],dst,tmp)==0)
        assert(run(&team,5,src,dst,tmp[:1])==0)
        for f in 0..<4 {
            fixture(src,f)
            for n in ([]int{1,2,5,6,15,16,17,31,317,4093}) {check(&team,src[:n],dst,tmp,all,ends,f)}
            for n in sizes {check(&team,src[:n],dst,tmp,all,ends,f)}
        }
        return
    }
    i,a:=cpu()
    time.sleep(time.Second)
    j,b:=cpu()
    assert(b>a)
    fmt.eprintfln("pre_bp=%d setup_ns=%d",10000-10000*(j-i)/(b-a),setup)
    quiet:=(j-i)*100>=(b-a)*85
    if !quiet&&os.args[1]=="quiet"{fmt.eprintln("QUIET_HOST_BLOCKED");return}
    sink:u64
    for f in 0..<3 {
        fixture(src,f)
        for n,idx in sizes {
            p:=oracle(src[:n],all,ends)
            for rep in 0..<20 {
                for offset in 0..<len(Arms) {
                    k:=(offset+rep+idx+f)%len(Arms)
                    start:=time.tick_now()
                    used:=run(&team,k,src[:n],dst,tmp)
                    ns:=time.duration_nanoseconds(time.tick_since(start))
                    expect:=all[:n]
                    if Tasks[k]==ENDS {expect=ends[:p]}
                    if Tasks[k]==FINAL {expect=all[n-1:n]}
                    assert(used==len(expect))
                    for v,l in expect {assert(v==dst[l])}
                    sink+=u64(dst[used-1].x)
                    if rep>=2 {fmt.printfln("%d,%d,%d,%s,%d,%d",f,n,rep-2,Arms[k],used,ns)}
                }
            }
        }
    }
    time.sleep(time.Second)
    l,d:=cpu()
    assert(d>b)
    fmt.eprintfln("post_bp=%d sink=%d",10000-10000*(l-j)/(d-b),sink)
    if !quiet||(l-j)*100<(d-b)*85 {fmt.eprintln("QUIET_HOST_BLOCKED")}
}




