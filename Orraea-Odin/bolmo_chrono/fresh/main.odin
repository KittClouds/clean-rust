package main

import "core:time"
import "core:fmt"
import c "../../chrono_delta/a002/src"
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
    fixture(src,0)
    i,a:=cpu()
    time.sleep(time.Second)
    j,b:=cpu()
    assert(b>a)
    fmt.eprintfln("pre_bp=%d",10000-10000*(j-i)/(b-a))
    for rep in 0..<18 {
        for offset in 0..<len(Arms) {
            k:=(offset+rep)%len(Arms)
            start:=time.tick_now()
            team:Team
            dst:=make([]State,1 if Tasks[k]==FINAL else CAP)
            count:=CAP if scratch(k) else 0
            if k==13 {count=CAP>>1}
            tmp:=make([]State,count)
            if parallel(k){open_team(&team)}
            used:=run(&team,k,src,dst,tmp)
            ready:=time.duration_nanoseconds(time.tick_since(start))
            if parallel(k){close(&team)}
            delete(tmp)
            released:=time.duration_nanoseconds(time.tick_since(start))
            h:=digest(dst[:used])
            delete(dst)
            fmt.printfln("%d,%s,%d,%d,%d,%d",rep,Arms[k],used,ready,released,h)
        }
    }
    time.sleep(time.Second)
    l,d:=cpu()
    assert(d>b)
    fmt.eprintfln("post_bp=%d",10000-10000*(l-j)/(d-b))
    if (j-i)*100<(b-a)*85||(l-j)*100<(d-b)*85 {fmt.eprintln("QUIET_HOST_BLOCKED")}
}
